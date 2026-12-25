import SwiftUI

/// One dated thing to know about, from a purchase or a subscription.
struct Upcoming: Identifiable {
    enum Subject {
        case item(OwnedItem)
        case subscription(TrackedSubscription)
        case vehicle(Vehicle)
    }

    var id: String
    var subject: Subject
    var date: Date
    var title: String
    var detail: String
    var days: Int
    var soonWithin: Int
    /// A missed service still needs doing. A closed return window doesn't.
    var staysWhenLate = false

    var color: Color { days < 0 ? .urgent : Urgency.color(days, soonWithin: soonWithin) }

    static func all(items: [OwnedItem], subscriptions: [TrackedSubscription], vehicles: [Vehicle] = []) -> [Upcoming] {
        var found: [Upcoming] = []
        for item in items where item.retiredOn == nil {
            if let date = item.nextService {
                found.append(Upcoming(id: "\(item.id)v", subject: .item(item), date: date, title: item.name, detail: "Service due",
                                      days: DeadlineMath.daysLeft(until: date), soonWithin: 14, staysWhenLate: true))
            }
            if let date = item.returnBy {
                found.append(Upcoming(id: "\(item.id)r", subject: .item(item), date: date, title: item.name, detail: "Return window closes",
                                      days: DeadlineMath.daysLeft(until: date), soonWithin: Urgency.returnSoon))
            }
            if let date = item.warrantyEnds {
                found.append(Upcoming(id: "\(item.id)w", subject: .item(item), date: date, title: item.name, detail: "Warranty ends",
                                      days: DeadlineMath.daysLeft(until: date), soonWithin: Urgency.warrantySoon))
            }
        }
        for subscription in subscriptions {
            let date = subscription.endsOn ?? subscription.nextCharge
            let detail = subscription.isCancelled ? "Access ends"
                : subscription.isInTrial ? "Trial ends, then \(subscription.priceText)" : "Renews for \(subscription.priceText)"
            // An ordinary renewal is routine, so it only turns orange just before it happens.
            found.append(Upcoming(id: "\(subscription.id)s", subject: .subscription(subscription), date: date, title: subscription.name, detail: detail,
                                  days: DeadlineMath.daysLeft(until: date), soonWithin: 7))
        }
        for vehicle in vehicles {
            for entry in vehicle.dates {
                found.append(Upcoming(id: "\(vehicle.id)\(entry.label)", subject: .vehicle(vehicle), date: entry.date, title: vehicle.name, detail: entry.label,
                                      days: DeadlineMath.daysLeft(until: entry.date), soonWithin: 14, staysWhenLate: true))
            }
        }
        return found.filter { $0.days >= 0 || $0.staysWhenLate }.sorted { $0.date < $1.date }
    }
}

struct UpcomingRow: View {
    let entry: Upcoming

    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 0) {
                Text(entry.date, format: .dateTime.month(.abbreviated)).font(.caption.weight(.semibold))
                Text(entry.date, format: .dateTime.day()).font(.title3.weight(.bold)).monospacedDigit()
            }
            .frame(width: 46, height: 48)
            .foregroundStyle(entry.color)
            .background(entry.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title).font(.headline).lineLimit(1)
                Text(entry.detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(short).font(.footnote.weight(.medium)).foregroundStyle(entry.color).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private var short: String {
        switch entry.days {
        case ..<0: return "Overdue"
        case 0: return "Today"
        case 1: return "Tomorrow"
        case ..<90: return "\(entry.days) days"
        case ..<730: return "\(entry.days / 30) months"
        default: return "\(entry.days / 365) years"
        }
    }
}

/// Opens whichever screen the entry belongs to.
struct UpcomingLink: View {
    let entry: Upcoming

    var body: some View {
        switch entry.subject {
        case .item(let item): NavigationLink(value: item) { UpcomingRow(entry: entry) }
        case .vehicle(let vehicle): NavigationLink(value: vehicle) { UpcomingRow(entry: entry) }
        case .subscription(let subscription): NavigationLink(value: subscription) { UpcomingRow(entry: entry) }
        }
    }
}
