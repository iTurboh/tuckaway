import SwiftData
import SwiftUI

struct MileageView: View {
    @Query(sort: \Trip.date, order: .reverse) private var trips: [Trip]
    @Environment(\.modelContext) private var context
    @State private var year = Calendar.current.component(.year, from: Date())
    @State private var adding = false
    @State private var editing: Trip?
    @State private var repeating: Trip?
    @State private var settingRate = false
    @State private var showBusiness = false
    @State private var rateChanges = 0

    var body: some View {
        let shown = trips.filter { Calendar.current.component(.year, from: $0.date) == year }
        List {
            Section { summary(shown) }
            Section {
                if shown.isEmpty { Text("Add each business drive with where you went and why.").foregroundStyle(.secondary) }
                ForEach(shown) { trip in
                    Button { editing = trip } label: { TripRow(trip: trip) }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .leading) {
                            Button("Repeat", systemImage: "arrow.trianglehead.2.clockwise") { repeating = trip }.tint(.brand)
                        }
                }
                .onDelete { offsets in
                    for index in offsets { context.delete(shown[index]) }
                    context.saveOrReport()
                }
            } header: {
                Text("Trips")
            } footer: {
                if !shown.isEmpty { Text("Swipe right on a trip to repeat it today, or left to delete it.") }
            }
        }
        .navigationTitle("Mileage")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("New trip", systemImage: "plus") { if ProStore.shared.isBusiness { adding = true } else { showBusiness = true } }
        }
        .sheet(isPresented: $adding) { TripEditor(trip: nil) }
        .sheet(item: $editing) { TripEditor(trip: $0) }
        .sheet(item: $repeating) { TripEditor(trip: nil, copying: $0) }
        .sheet(isPresented: $showBusiness) { ProView(plan: .business) }
        .sheet(isPresented: $settingRate) { RateEditor(year: year) { rateChanges += 1 } }
    }

    @ViewBuilder
    private func summary(_ shown: [Trip]) -> some View {
        let current = Calendar.current.component(.year, from: Date())
        let years = Set(trips.map { Calendar.current.component(.year, from: $0.date) } + [current]).sorted(by: >)
        let amounts = shown.compactMap(\.amount)
        Picker("Year", selection: $year) { ForEach(years, id: \.self) { Text(String($0)).tag($0) } }
        LabeledContent("Business distance", value: Trip.distanceText(shown))
        Button { settingRate = true } label: {
            LabeledContent("At your rate") {
                Text(amounts.isEmpty ? "Set a rate" : amounts.reduce(0, +).formatted(.currency(code: Locale.current.currency?.identifier ?? "USD")))
            }
        }
        .id(rateChanges)
        if !amounts.isEmpty, amounts.count < shown.count {
            Text("Some trips have no rate, so this total is incomplete.").font(.footnote).foregroundStyle(Color.soon)
        }
    }
}

struct TripRow: View {
    let trip: Trip

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(trip.destination).font(.headline)
                Text(trip.purpose).font(.subheadline)
                Text([trip.date.formatted(date: .abbreviated, time: .omitted), trip.isRoundTrip ? "round trip" : nil, trip.job?.name].compactMap { $0 }.joined(separator: ", "))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(trip.unit.text(trip.total)).font(.subheadline.weight(.semibold)).monospacedDigit()
                if let amount = trip.amount {
                    Text(amount.formatted(.currency(code: Locale.current.currency?.identifier ?? "USD"))).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct TripEditor: View {
    private let trip: Trip?
    @Query(sort: \Job.createdAt, order: .reverse) private var jobs: [Job]
    @Query(sort: \Vehicle.createdAt) private var vehicles: [Vehicle]
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    @State private var start: String
    @State private var destination: String
    @State private var purpose: String
    @State private var distance: Decimal?
    @State private var isRoundTrip: Bool
    @State private var unit: DistanceUnit
    @State private var job: Job?
    @State private var vehicle: Vehicle?

    /// Copying fills in a past trip with today's date.
    init(trip: Trip?, copying: Trip? = nil) {
        self.trip = trip
        let source = trip ?? copying
        _date = State(initialValue: trip?.date ?? Date())
        _start = State(initialValue: source?.start ?? "")
        _destination = State(initialValue: source?.destination ?? "")
        _purpose = State(initialValue: source?.purpose ?? "")
        _distance = State(initialValue: source?.distance)
        _isRoundTrip = State(initialValue: source?.isRoundTrip ?? false)
        _unit = State(initialValue: source?.unit ?? .local)
        _job = State(initialValue: source?.job)
        _vehicle = State(initialValue: source?.vehicle)
    }

    private var isComplete: Bool {
        (distance ?? 0) > 0 && ![destination, purpose].contains { $0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                    TextField("From", text: $start)
                    TextField("To", text: $destination)
                    TextField("Purpose, such as client meeting", text: $purpose, axis: .vertical)
                } footer: {
                    Text("Destination and purpose are needed for a useful tax record. Regular commuting usually doesn't count as business.")
                }
                Section {
                    LabeledContent("Distance one way") {
                        HStack {
                            TextField("0", value: $distance, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                            Text(unit.short).foregroundStyle(.secondary)
                        }
                    }
                    Toggle("Round trip", isOn: $isRoundTrip)
                    Picker("Distance in", selection: $unit) { ForEach(DistanceUnit.allCases) { Text($0.rawValue.capitalized).tag($0) } }
                }
                if !jobs.isEmpty || !vehicles.isEmpty {
                    Section {
                        if !jobs.isEmpty {
                            Picker("Job", selection: $job) {
                                Text("None").tag(Job?.none)
                                ForEach(jobs.filter { !$0.isClosed || $0 == job }) { Text($0.name).tag(Optional($0)) }
                            }
                        }
                        if !vehicles.isEmpty {
                            Picker("Vehicle", selection: $vehicle) {
                                Text("None").tag(Vehicle?.none)
                                ForEach(vehicles.filter { !$0.isSold || $0 == vehicle }) { Text($0.name).tag(Optional($0)) }
                            }
                        }
                    }
                }
            }
            .navigationTitle(trip == nil ? "New trip" : "Edit trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let entry = trip ?? Trip()
                        if trip == nil { context.insert(entry) }
                        entry.date = Calendar.current.startOfDay(for: date)
                        entry.start = start.trimmingCharacters(in: .whitespaces)
                        entry.destination = destination.trimmingCharacters(in: .whitespaces)
                        entry.purpose = purpose.trimmingCharacters(in: .whitespacesAndNewlines)
                        entry.distance = distance ?? 0
                        entry.isRoundTrip = isRoundTrip
                        entry.unitRaw = unit.rawValue
                        entry.job = job
                        entry.vehicle = vehicle
                        context.saveOrReport()
                        dismiss()
                    }
                    .disabled(!isComplete)
                }
            }
        }
    }
}

private struct RateEditor: View {
    let year: Int
    let changed: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var rate: Decimal?

    init(year: Int, changed: @escaping () -> Void) {
        self.year = year
        self.changed = changed
        let saved = UserDefaults.standard.string(forKey: MileageRate.key(year: year))
        _rate = State(initialValue: saved.flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Your rate for \(String(year))") {
                        TextField("Standard", value: $rate, format: .number.precision(.fractionLength(0...4))).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                } footer: {
                    Text(note)
                }
            }
            .navigationTitle("Mileage rate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let rate, rate > 0 {
                            UserDefaults.standard.set("\(rate)", forKey: MileageRate.key(year: year))
                        } else {
                            UserDefaults.standard.removeObject(forKey: MileageRate.key(year: year))
                        }
                        changed()
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var note: String {
        switch year {
        case 2026: return "Leave blank for the US standard business rate: 72.5 cents a mile through June 30, 2026, then 76 cents. Your accountant can tell you whether to use a rate or your car's real costs."
        case 2025: return "Leave blank for the US standard business rate, 70 cents a mile. Your accountant can tell you whether to use a rate or your car's real costs."
        default: return "Tuckaway doesn't know the standard rate for \(String(year)). Enter it as an amount for each mile or kilometer, such as 0.76. US rates are published at irs.gov."
        }
    }
}
