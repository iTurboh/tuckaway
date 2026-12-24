import SwiftData
import SwiftUI

struct EquipmentView: View {
    @Query(sort: \OwnedItem.createdAt, order: .reverse) private var all: [OwnedItem]
    @Environment(\.modelContext) private var context

    var body: some View {
        let business = all.filter { $0.isBusiness && !$0.isReturned }
        let equipment = business.filter(\.isEquipment)
        let using = equipment.filter { $0.retiredOn == nil }
        let others = business.filter { !$0.isEquipment }
        List {
            let due = using.filter { item in item.nextService.map { DeadlineMath.daysLeft(until: $0) <= 14 } ?? false }
            section("Service due", due)
            section("In use", using.filter { !due.contains($0) })
            section("Retired", equipment.filter { $0.retiredOn != nil })
            if !others.isEmpty {
                Section {
                    ForEach(others) { item in
                        HStack {
                            Text(item.name)
                            Spacer()
                            Button("Add") {
                                item.isEquipment = true
                                context.saveOrReport()
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("Add \(item.name) to equipment")
                        }
                    }
                } header: {
                    Text("Other business products")
                } footer: {
                    Text("Add the ones you want on your equipment list.")
                }
            }
        }
        .overlay {
            if business.isEmpty {
                ContentUnavailableView("No equipment yet", systemImage: "wrench.adjustable", description: Text("Save a business receipt and track its products. They show up here to add."))
            }
        }
        .navigationTitle("Equipment list")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [OwnedItem]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { item in
                    NavigationLink(value: item) {
                        HStack(spacing: 12) {
                            CategoryIcon(category: item.category)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name).font(.headline).lineLimit(2)
                                let detail = [item.keptAt, item.serial.isEmpty ? "" : "Serial \(item.serial)"].filter { !$0.isEmpty }.joined(separator: ", ")
                                if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                                if let date = item.nextService {
                                    let days = DeadlineMath.daysLeft(until: date)
                                    Text(days < 0 ? "Service overdue" : "Service \(date.formatted(date: .abbreviated, time: .omitted))")
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(days < 0 ? Color.urgent : Urgency.color(days, soonWithin: 14))
                                }
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}

/// Shown on the page of any product bought for the business.
struct EquipmentSection: View {
    @Bindable var item: OwnedItem
    @Environment(\.modelContext) private var context
    @State private var logging = false

    var body: some View {
        Section {
            // Attached to single rows: on a whole section, these would be repeated for every row.
            Toggle("On equipment list", isOn: $item.isEquipment)
                .onChange(of: item.isEquipment) { saved() }
                .onChange(of: item.serviceMonths) { saved() }
                .onChange(of: item.retiredOn) { saved() }
            if item.isEquipment {
                TextField("Kept at or used by", text: $item.keptAt)
                Picker("Service", selection: $item.serviceMonths) {
                    Text("No reminders").tag(0)
                    ForEach([1, 3, 6, 12, 24], id: \.self) { months in
                        Text("Every \(months == 1 ? "month" : months == 12 ? "year" : CoverTerm.months(months).label)").tag(months)
                    }
                }
                if let date = item.nextService { LabeledContent("Next service", value: date.formatted(date: .long, time: .omitted)) }
                Button("Log a service", systemImage: "checkmark.circle") { logging = true }
                    .sheet(isPresented: $logging) { ServiceLogger(save: log) }
                ForEach(item.services.sorted { $0.date > $1.date }) { record in
                    LabeledContent(record.date.formatted(date: .abbreviated, time: .omitted), value: record.note.isEmpty ? "Serviced" : record.note)
                }
                Toggle("Sold or no longer used", isOn: Binding(
                    get: { item.retiredOn != nil },
                    set: { item.retiredOn = $0 ? Calendar.current.startOfDay(for: Date()) : nil }
                ))
                if item.retiredOn != nil {
                    DatePicker("Since", selection: Binding(get: { item.retiredOn ?? Date() }, set: { item.retiredOn = $0 }), in: ...Date(), displayedComponents: .date)
                }
            }
        }
    }

    private func log(_ date: Date, _ note: String) {
        let record = ServiceRecord(date: date, note: note)
        context.insert(record)
        record.item = item
        item.lastService = max(item.lastService ?? .distantPast, date)
        saved()
    }

    private func saved() {
        context.saveOrReport()
        ReminderService.sync()
    }
}

private struct ServiceLogger: View {
    let save: (Date, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Serviced on", selection: $date, in: ...Date(), displayedComponents: .date)
                TextField("What was done", text: $note, axis: .vertical)
            }
            .navigationTitle("Log a service")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        dismiss()
                        save(Calendar.current.startOfDay(for: date), note.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
