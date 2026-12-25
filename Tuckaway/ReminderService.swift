import Foundation
import SwiftData
import UserNotifications

/// Schedules local notifications. iPhone keeps at most 64 per app, so the nearest ones are scheduled
/// and the rest are added when the app is next opened.
@MainActor
enum ReminderService {
    static let returnLeadKey = "returnLead"
    static let warrantyLeadKey = "warrantyLead"
    static let renewalLeadKey = "renewalLead"
    static let hourKey = "reminderHour"
    static let defaults: [String: Any] = [returnLeadKey: 3, warrantyLeadKey: 30, renewalLeadKey: 2, hourKey: 9]
    private static var running: Task<Void, Never>?

    static func askIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        if await center.notificationSettings().authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        }
    }

    static func isBlocked() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    /// Rebuilds every reminder from what is saved. Calls run one after another so they can't overlap.
    static func sync() {
        let previous = running
        running = Task {
            await previous?.value
            await rebuild()
        }
    }

    private struct Planned {
        var id: String
        var date: Date
        var title: String
        var body: String
    }

    private static func rebuild() async {
        let center = UNUserNotificationCenter.current()
        let items = (try? AppData.container.mainContext.fetch(FetchDescriptor<OwnedItem>())) ?? []
        let subscriptions = (try? AppData.container.mainContext.fetch(FetchDescriptor<TrackedSubscription>())) ?? []
        let vehicles = (try? AppData.container.mainContext.fetch(FetchDescriptor<Vehicle>())) ?? []
        let planned = (items.flatMap(plan) + subscriptions.flatMap(plan) + vehicles.flatMap(plan)).filter { $0.date > Date() }.sorted { $0.date < $1.date }.prefix(60)
        center.removeAllPendingNotificationRequests()
        for entry in planned {
            let content = UNMutableNotificationContent()
            content.title = entry.title
            content.body = entry.body
            content.sound = .default
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: entry.date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: entry.id, content: content, trigger: trigger))
        }
    }

    private static func plan(for vehicle: Vehicle) -> [Planned] {
        let calendar = Calendar.current
        return vehicle.dates.flatMap { entry in
            [14, 1].compactMap { days in
                guard let day = calendar.date(byAdding: .day, value: -days, to: entry.date),
                      let time = calendar.date(bySettingHour: UserDefaults.standard.integer(forKey: hourKey), minute: 0, second: 0, of: day) else { return nil }
                return Planned(id: "\(vehicle.id)-\(entry.label)-\(days)", date: time, title: entry.label,
                               body: "\(vehicle.name): \(entry.date.formatted(date: .abbreviated, time: .omitted))")
            }
        }
    }

    private static func plan(for subscription: TrackedSubscription) -> [Planned] {
        let calendar = Calendar.current
        let settings = UserDefaults.standard
        let lead = settings.integer(forKey: renewalLeadKey)
        func entry(_ kind: String, _ date: Date, daysBefore: Int, title: String, body: String) -> Planned? {
            guard let day = calendar.date(byAdding: .day, value: -daysBefore, to: date),
                  let time = calendar.date(bySettingHour: settings.integer(forKey: hourKey), minute: 0, second: 0, of: day) else { return nil }
            return Planned(id: "\(subscription.id)-\(kind)-\(daysBefore)", date: time, title: title, body: body)
        }
        func text(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }

        if let end = subscription.endsOn {
            return [entry("end", end, daysBefore: 1, title: "Subscription ending", body: "\(subscription.name) ends \(text(end)).")].compactMap { $0 }
        }
        // Two days gives time to act, because many services want notice before a trial ends.
        let trial = !subscription.isInTrial ? [] : [2, 1].compactMap {
            entry("trial", subscription.billingDate, daysBefore: $0, title: "Free trial ending",
                  body: "\(subscription.name) charges \(subscription.priceText) on \(text(subscription.billingDate)). Cancel first if you don't want it.")
        }
        let charges = subscription.cycle.upcoming(3, from: subscription.billingDate)
            .filter { !(subscription.isInTrial && calendar.isDate($0, inSameDayAs: subscription.billingDate)) }
        // Weekly charges would be noise.
        let renewals = subscription.cycle == .weekly ? [] : charges.enumerated().compactMap { index, date in
            entry("renewal\(index)", date, daysBefore: lead, title: "Renewing soon", body: "\(subscription.name) renews \(text(date)) for \(subscription.priceText).")
        }
        return trial + renewals
    }

    private static func plan(for item: OwnedItem) -> [Planned] {
        let settings = UserDefaults.standard
        var planned: [Planned] = []
        func add(_ kind: String, _ deadline: Date, daysBefore: Int, title: String, body: String) {
            let calendar = Calendar.current
            guard let day = calendar.date(byAdding: .day, value: -daysBefore, to: deadline),
                  let date = calendar.date(bySettingHour: settings.integer(forKey: hourKey), minute: 0, second: 0, of: day) else { return }
            planned.append(Planned(id: "\(item.id)-\(kind)-\(daysBefore)", date: date, title: title, body: body))
        }
        guard item.retiredOn == nil else { return [] }
        if let due = item.nextService {
            add("service", due, daysBefore: 7, title: "Service coming up", body: "\(item.name) is due for service on \(due.formatted(date: .abbreviated, time: .omitted)).")
            add("service", due, daysBefore: 0, title: "Service due", body: "\(item.name) is due for service today.")
        }
        let place = item.store.isEmpty ? "" : " to \(item.store)"
        if let deadline = item.returnBy {
            let lead = settings.integer(forKey: returnLeadKey)
            let when = deadline.formatted(date: .abbreviated, time: .omitted)
            add("return", deadline, daysBefore: 0, title: "Last day to return", body: "\(item.name)\(place)")
            if lead > 0 { add("return", deadline, daysBefore: lead, title: "Return window closing", body: "Return \(item.name)\(place) by \(when)") }
        }
        if let deadline = item.warrantyEnds {
            let when = deadline.formatted(date: .abbreviated, time: .omitted)
            let lead = settings.integer(forKey: warrantyLeadKey)
            for days in Set([lead, 7]) {
                add("warranty", deadline, daysBefore: days, title: "Warranty ending", body: "\(item.name) is covered until \(when). Any faults to report?")
            }
        }
        return planned
    }
}
