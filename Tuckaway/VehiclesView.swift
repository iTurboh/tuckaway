import SwiftData
import SwiftUI

struct VehiclesView: View {
    @Query(sort: \Vehicle.createdAt) private var vehicles: [Vehicle]
    @State private var adding = false
    @State private var showPro = false

    var body: some View {
        List {
            ForEach(vehicles.filter { !$0.isSold }) { row($0) }
            let sold = vehicles.filter(\.isSold)
            if !sold.isEmpty { Section("Sold") { ForEach(sold) { row($0) } } }
        }
        .overlay {
            if vehicles.isEmpty {
                ContentUnavailableView {
                    Label("No vehicles yet", systemImage: "car")
                } description: {
                    Text("Keep each car's service history, costs and due dates in one place.")
                } actions: {
                    Button("Add a vehicle", action: add).buttonStyle(.borderedProminent).foregroundStyle(Color.onBrand)
                }
            }
        }
        .navigationTitle("Vehicles")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("New vehicle", systemImage: "plus", action: add) }
        .sheet(isPresented: $adding) { VehicleEditor(vehicle: nil) }
        .sheet(isPresented: $showPro) { ProView() }
    }

    private func add() {
        if vehicles.isEmpty || ProStore.shared.isPro { adding = true } else { showPro = true }
    }

    private func row(_ vehicle: Vehicle) -> some View {
        NavigationLink(value: vehicle) {
            HStack(spacing: 12) {
                CategoryIcon(category: .vehicle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(vehicle.name).font(.headline)
                    if let next = vehicle.dates.min(by: { $0.date < $1.date }) {
                        let days = DeadlineMath.daysLeft(until: next.date)
                        Text(days < 0 ? "\(next.label), overdue" : "\(next.label) \(next.date.formatted(date: .abbreviated, time: .omitted))")
                            .font(.subheadline).foregroundStyle(days < 0 ? Color.urgent : days <= 14 ? .soon : .secondary)
                    } else if let odometer = vehicle.odometer {
                        Text(vehicle.unit.text(Decimal(odometer))).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if vehicle.isServiceDueByDistance {
                        Text("Service due by distance").font(.footnote.weight(.semibold)).foregroundStyle(Color.urgent)
                    }
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

struct VehicleDetailView: View {
    let vehicle: Vehicle
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var logging = false
    @State private var confirmDelete = false

    var body: some View {
        if vehicle.isDeleted || vehicle.modelContext == nil {
            Color(.systemGroupedBackground).ignoresSafeArea()
        } else {
            details
        }
    }

    private var details: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    CategoryIcon(category: .vehicle, size: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(vehicle.name).font(.title2.weight(.bold))
                        if !vehicle.plate.isEmpty { Text(vehicle.plate).foregroundStyle(.secondary) }
                    }
                }
                if let odometer = vehicle.odometer { LabeledContent("Odometer", value: vehicle.unit.text(Decimal(odometer))) }
                if !vehicle.vin.isEmpty { LabeledContent("VIN", value: vehicle.vin).textSelection(.enabled) }
                Button("Add to history", systemImage: "plus") { logging = true }
                    .sheet(isPresented: $logging) { VehicleRecordEditor(vehicle: vehicle) }
            }
            if !vehicle.dates.isEmpty || vehicle.nextServiceOdometer != nil {
                Section("Coming up") {
                    ForEach(vehicle.dates.sorted { $0.date < $1.date }, id: \.label) { entry in
                        let days = DeadlineMath.daysLeft(until: entry.date)
                        LabeledContent(entry.label) {
                            Text(entry.date.formatted(date: .abbreviated, time: .omitted))
                                .foregroundStyle(days < 0 ? Color.urgent : days <= 14 ? .soon : .secondary)
                        }
                    }
                    if let due = vehicle.nextServiceOdometer {
                        LabeledContent("Service due at") {
                            Text(vehicle.unit.text(Decimal(due))).foregroundStyle(vehicle.isServiceDueByDistance ? Color.urgent : .secondary)
                        }
                    }
                }
            }
            Section {
                let year = ExpensePeriod(.year, containing: Date())
                LabeledContent("This year", value: money(vehicle.cost(since: year.start)))
                LabeledContent("All time", value: money(vehicle.cost()))
            } header: {
                Text("Costs")
            } footer: {
                Text("From the history below. For business spending, save the receipt as an expense too.")
            }
            Section("History") {
                if vehicle.records.isEmpty { Text("Services, repairs, fuel and odometer readings you add show up here.").foregroundStyle(.secondary) }
                ForEach(vehicle.history) { record in
                    HStack(spacing: 12) {
                        Image(systemName: record.kind.icon).foregroundStyle(Color.brand).frame(width: 26).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.kind.label).font(.headline)
                            Text([record.date.formatted(date: .abbreviated, time: .omitted), record.odometer.map { vehicle.unit.text(Decimal($0)) }].compactMap { $0 }.joined(separator: ", "))
                                .font(.subheadline).foregroundStyle(.secondary)
                            if !record.note.isEmpty { Text(record.note).font(.subheadline) }
                        }
                        Spacer(minLength: 4)
                        if let cost = record.cost { Text(money(cost)).monospacedDigit() }
                    }
                    .accessibilityElement(children: .combine)
                }
                .onDelete { offsets in
                    let history = vehicle.history
                    for index in offsets { context.delete(history[index]) }
                    context.saveOrReport()
                    ReminderService.sync()
                }
            }
            Section {
                Button("Delete vehicle", systemImage: "trash", role: .destructive) { confirmDelete = true }.foregroundStyle(Color.urgent)
            }
        }
        .navigationTitle("Vehicle")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Edit") { editing = true } }
        .sheet(isPresented: $editing) { VehicleEditor(vehicle: vehicle) }
        .confirmationDialog("Delete \(vehicle.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                dismiss()
                context.delete(vehicle)
                context.saveOrReport()
                ReminderService.sync()
            }
        } message: {
            Text("Its history is deleted too. Mileage log trips are kept. This can't be undone.")
        }
    }

    private func money(_ amount: Decimal) -> String { amount.formatted(.currency(code: vehicle.currency)) }
}

struct VehicleEditor: View {
    let vehicle: Vehicle?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var plate: String
    @State private var vin: String
    @State private var unit: DistanceUnit
    @State private var odometer: Int?
    @State private var months: Int
    @State private var distance: Int
    @State private var registration: Date?
    @State private var inspection: Date?
    @State private var insurance: Date?
    @State private var isSold: Bool

    init(vehicle: Vehicle?) {
        self.vehicle = vehicle
        _name = State(initialValue: vehicle?.name ?? "")
        _plate = State(initialValue: vehicle?.plate ?? "")
        _vin = State(initialValue: vehicle?.vin ?? "")
        _unit = State(initialValue: vehicle?.unit ?? .local)
        _odometer = State(initialValue: vehicle?.startOdometer)
        _months = State(initialValue: vehicle?.serviceMonths ?? 0)
        _distance = State(initialValue: vehicle?.serviceDistance ?? 0)
        _registration = State(initialValue: vehicle?.registrationDue)
        _inspection = State(initialValue: vehicle?.inspectionDue)
        _insurance = State(initialValue: vehicle?.insuranceDue)
        _isSold = State(initialValue: vehicle?.isSold ?? false)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, such as Blue Civic", text: $name)
                    TextField("License plate", text: $plate).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    TextField("VIN", text: $vin).textInputAutocapitalization(.characters).autocorrectionDisabled()
                }
                Section {
                    Picker("Distance in", selection: $unit) { ForEach(DistanceUnit.allCases) { Text($0.rawValue.capitalized).tag($0) } }
                    LabeledContent(vehicle == nil ? "Odometer now" : "Odometer when added") {
                        TextField("Not set", value: $odometer, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                }
                Section {
                    Picker("Service every", selection: $months) {
                        Text("No date").tag(0)
                        ForEach([3, 6, 12, 24], id: \.self) { Text(CoverTerm.months($0).label).tag($0) }
                    }
                    Picker("Or every", selection: $distance) {
                        Text("No distance").tag(0)
                        ForEach([3000, 5000, 7500, 10000, 15000, 20000], id: \.self) { Text(unit.text(Decimal($0))).tag($0) }
                    }
                } footer: {
                    Text("Your owner's manual has the right numbers. Distance uses the odometer readings you add.")
                }
                Section("Due dates") {
                    due("Registration", $registration)
                    due("Inspection", $inspection)
                    due("Insurance", $insurance)
                }
                if vehicle != nil { Toggle("Sold", isOn: $isSold) }
            }
            .navigationTitle(vehicle == nil ? "New vehicle" : "Edit vehicle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    @ViewBuilder
    private func due(_ title: String, _ date: Binding<Date?>) -> some View {
        Toggle(title, isOn: Binding(get: { date.wrappedValue != nil }, set: { date.wrappedValue = $0 ? Calendar.current.startOfDay(for: Date()) : nil }))
        if date.wrappedValue != nil {
            DatePicker("\(title) due", selection: Binding(get: { date.wrappedValue ?? Date() }, set: { date.wrappedValue = $0 }), displayedComponents: .date)
        }
    }

    private func save() {
        let entry = vehicle ?? Vehicle()
        if vehicle == nil {
            context.insert(entry)
            entry.currency = Locale.current.currency?.identifier ?? "USD"
        }
        entry.name = name.trimmingCharacters(in: .whitespaces)
        entry.plate = plate.trimmingCharacters(in: .whitespaces)
        entry.vin = vin.trimmingCharacters(in: .whitespaces)
        entry.unitRaw = unit.rawValue
        entry.startOdometer = odometer
        entry.serviceMonths = months
        entry.serviceDistance = distance
        entry.registrationDue = registration
        entry.inspectionDue = inspection
        entry.insuranceDue = insurance
        entry.isSold = isSold
        context.saveOrReport()
        Task {
            await ReminderService.askIfNeeded()
            ReminderService.sync()
        }
        dismiss()
    }
}

private struct VehicleRecordEditor: View {
    let vehicle: Vehicle
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var kind = VehicleRecordKind.service
    @State private var date = Date()
    @State private var odometer: Int?
    @State private var cost: Decimal?
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $kind) { ForEach(VehicleRecordKind.allCases) { Text($0.label).tag($0) } }
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                    LabeledContent("Odometer") {
                        TextField("Not set", value: $odometer, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                    if kind != .odometer {
                        LabeledContent("Cost") {
                            TextField("Not set", value: $cost, format: .currency(code: vehicle.currency)).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        }
                    }
                    TextField("Notes", text: $note, axis: .vertical)
                } footer: {
                    if let odometer, let last = vehicle.odometer, odometer < last {
                        Text("That's lower than the last reading, \(vehicle.unit.text(Decimal(last))).").foregroundStyle(Color.soon)
                    }
                }
            }
            .navigationTitle("Add to history")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let record = VehicleRecord()
                        context.insert(record)
                        record.vehicle = vehicle
                        record.kindRaw = kind.rawValue
                        record.date = Calendar.current.startOfDay(for: date)
                        record.odometer = odometer
                        record.cost = kind == .odometer ? nil : cost
                        record.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
                        context.saveOrReport()
                        ReminderService.sync()
                        dismiss()
                    }
                    .disabled(kind == .odometer && odometer == nil)
                }
            }
        }
    }
}
