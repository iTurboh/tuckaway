import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SubscriptionDraft: Identifiable {
    var id = UUID()
    var include = true
    var name = ""
    var price: Decimal?
    var currency = Locale.current.currency?.identifier ?? "USD"
    var cycle = BillingCycle.monthly
    var date = Date()
    var isTrial = false
    var endsOn: Date?
    var category = SubscriptionCategory.other
    var website = ""
    var paidWith = ""
    var notes = ""
    var isBusiness = Space.current == .business
    /// Whether its details are showing on the import screen.
    var isOpen = false
    /// What to look at before saving, if anything was assumed.
    var check: String?

    init() {}

    init(_ found: ParsedSubscription, alreadyTracked: Bool) {
        name = found.name
        price = found.price
        cycle = found.cycle ?? .monthly
        date = found.next ?? Date()
        isTrial = found.isTrial
        endsOn = found.isEnding ? found.next : nil
        category = found.category
        include = !alreadyTracked
        var notes: [String] = []
        if alreadyTracked { notes.append("Already in your list.") }
        if found.price == nil { notes.append("No price found.") }
        if found.cycle == nil { notes.append("Assumed monthly.") }
        if found.next == nil { notes.append("No date found.") }
        isOpen = found.price == nil || found.next == nil
        check = notes.isEmpty ? nil : notes.joined(separator: " ")
    }

    init(editing entry: TrackedSubscription) {
        name = entry.name
        price = entry.price
        currency = entry.currency
        cycle = entry.cycle
        date = entry.nextCharge
        isTrial = entry.isInTrial
        endsOn = entry.endsOn
        category = entry.category
        website = entry.website
        paidWith = entry.paidWith
        notes = entry.notes
        isBusiness = entry.isBusiness
    }

    var summary: String {
        let cost = price.map { "\($0.formatted(.currency(code: currency))) \(cycle.suffix)" } ?? "Price needed"
        let day = (endsOn ?? date).formatted(.dateTime.month(.abbreviated).day())
        return cost + (endsOn != nil ? ", ends " : isTrial ? ", trial ends " : ", next ") + day
    }

    var isComplete: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && price != nil }

    func apply(to entry: TrackedSubscription) {
        entry.name = name.trimmingCharacters(in: .whitespaces)
        entry.price = price ?? 0
        entry.currency = currency
        entry.cycleRaw = cycle.rawValue
        // Editing shows the next charge. Keep the original date unless it was changed, so the 31st stays the 31st.
        if !Calendar.current.isDate(date, inSameDayAs: entry.nextCharge) || entry.modelContext == nil {
            entry.billingDate = Calendar.current.startOfDay(for: date)
        }
        entry.startedAsTrial = isTrial
        entry.endsOn = endsOn
        entry.categoryRaw = category.rawValue
        entry.website = website
        entry.paidWith = paidWith
        entry.notes = notes
        entry.isBusiness = isBusiness
    }
}

struct AddSubscriptionView: View {
    let existing: [TrackedSubscription]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var picked: [PhotosPickerItem] = []
    @State private var choosingFile = false
    @State private var byHand = false
    @State private var reading = false
    @State private var found: [SubscriptionDraft] = []
    @State private var problem: String?
    @State private var showPro = false

    private var isFull: Bool { !ProStore.shared.canAddSubscriptions(1, to: existing.count) }

    var body: some View {
        NavigationStack {
            if found.isEmpty { sources } else { review }
        }
        .interactiveDismissDisabled(reading || !found.isEmpty)
        .sheet(isPresented: $showPro) { ProView() }
    }

    private var sources: some View {
        List {
            if isFull {
                Section {
                    Text("The free version tracks \(ProStore.freeSubscriptionLimit) subscriptions, and yours is full. Upgrade for more, or delete one you no longer need.")
                    Button("See Tuckaway Pro") { showPro = true }
                }
            }
            Section {
                PhotosPicker(selection: $picked, maxSelectionCount: 6, matching: .images) {
                    Label("Choose screenshots", systemImage: "photo.on.rectangle")
                }
                Button { choosingFile = true } label: { Label("Choose a bank statement PDF", systemImage: "doc") }
                Button { byHand = true } label: { Label("Enter by hand", systemImage: "square.and.pencil") }
                #if DEBUG
                if ProcessInfo.processInfo.environment["TUCKAWAY_SAMPLE"] != nil {
                    Button("Use sample screenshot") { read([SampleReceipt.subscriptions()]) }
                }
                #endif
            } footer: {
                Text("Nothing to sign in to. Everything is read on this iPhone, and screenshots and statements aren't kept.")
            }
            .disabled(isFull || reading)
            Section("Find them all in a minute") {
                tip("1", "Open iPhone Settings, tap your name, then Subscriptions. Take a screenshot.")
                tip("2", "For the ones you pay directly, screenshot the confirmation email or your card's recent charges.")
                tip("3", "Choose those screenshots above.")
            }
        }
        .navigationTitle("Add subscriptions")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(reading) } }
        .overlay {
            if reading {
                ProgressView("Looking for subscriptions")
                    .controlSize(.large)
                    .padding(32)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
            }
        }
        .sheet(isPresented: $byHand) {
            SubscriptionEditor(draft: SubscriptionDraft(), title: "New subscription") { draft in
                save([draft])
            }
        }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.pdf]) { result in
            guard case .success(let url) = result else { return }
            let images = ReceiptReader.pages(ofPDF: url)
            if images.isEmpty { problem = "That PDF couldn't be opened. It may be locked." } else { read(images) }
        }
        .onChange(of: picked) { _, chosen in
            guard !chosen.isEmpty else { return }
            picked = []
            reading = true
            Task {
                var images: [UIImage] = []
                for item in chosen {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { images.append(image) }
                }
                if images.isEmpty {
                    reading = false
                    problem = "Those pictures couldn't be opened."
                } else {
                    read(images)
                }
            }
        }
        .alert("No subscriptions added", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    private var review: some View {
        Form {
            Section {
                Text("Compare these with your screenshot or statement, and switch off any you don't want.")
            }
            ForEach($found) { $draft in
                Section {
                    Toggle(isOn: $draft.include) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(draft.name.isEmpty ? "Subscription" : draft.name).font(.headline)
                            Text(draft.summary).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    if draft.include {
                        DisclosureGroup("Change details", isExpanded: $draft.isOpen) { SubscriptionFields(draft: $draft, compact: true) }
                    }
                } footer: {
                    if let check = draft.check { Text(check).foregroundStyle(Color.soon) }
                }
            }
        }
        .navigationTitle("Found \(found.count)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save(found.filter(\.include)) }
                    .disabled(!found.contains(where: \.include) || !found.filter(\.include).allSatisfy(\.isComplete))
            }
        }
    }

    private func tip(_ number: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(number).font(.headline).foregroundStyle(Color.brand)
            Text(text).font(.subheadline)
        }
        .accessibilityElement(children: .combine)
    }

    private func read(_ images: [UIImage]) {
        reading = true
        Task {
            defer { reading = false }
            do {
                let names = Set(existing.filter { !$0.isCancelled }.map { $0.name.lowercased() })
                let results = try await ReceiptReader.subscriptions(in: images)
                if results.isEmpty {
                    problem = "Couldn't find a subscription there. Check that the name and price are both visible, or enter it by hand."
                }
                found = results.map { SubscriptionDraft($0, alreadyTracked: names.contains($0.name.lowercased())) }
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    private func save(_ drafts: [SubscriptionDraft]) {
        guard ProStore.shared.canAddSubscriptions(drafts.count, to: existing.count) else { showPro = true; return }
        for draft in drafts {
            let entry = TrackedSubscription()
            draft.apply(to: entry)
            context.insert(entry)
        }
        context.saveOrReport()
        Task {
            await ReminderService.askIfNeeded()
            ReminderService.sync()
        }
        dismiss()
    }
}

struct SubscriptionEditor: View {
    @State var draft: SubscriptionDraft
    let title: String
    let save: (SubscriptionDraft) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form { SubscriptionFields(draft: $draft, compact: false) }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            dismiss()
                            save(draft)
                        }
                        .disabled(!draft.isComplete)
                    }
                }
        }
    }
}

struct SubscriptionFields: View {
    @Binding var draft: SubscriptionDraft
    let compact: Bool
    @AppStorage(Space.businessOnKey) private var businessOn = false

    init(draft: Binding<SubscriptionDraft>, compact: Bool) {
        _draft = draft
        self.compact = compact
    }

    private var suggestions: [KnownService] {
        let typed = draft.name.trimmingCharacters(in: .whitespaces)
        guard typed.count >= 2 else { return [] }
        return Array(KnownService.all.filter { $0.name.localizedCaseInsensitiveContains(typed) && $0.name != typed }.prefix(3))
    }

    var body: some View {
        if compact { main } else {
            Section { main }
            Section("Optional") {
                TextField("Website", text: $draft.website).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("Paid with, such as Visa or Apple", text: $draft.paidWith)
                TextField("Notes", text: $draft.notes, axis: .vertical)
            }
        }
    }

    @ViewBuilder
    private var main: some View {
        TextField("Service name", text: $draft.name).autocorrectionDisabled()
        if !compact {
            ForEach(suggestions, id: \.name) { service in
                Button(service.name, systemImage: "text.badge.plus") {
                    draft.name = service.name
                    draft.category = service.category
                }
            }
        }
        TextField("Price", value: $draft.price, format: .currency(code: draft.currency)).keyboardType(.decimalPad)
        Picker("Charges", selection: $draft.cycle) {
            ForEach(BillingCycle.allCases) { Text($0.label).tag($0) }
        }
        if draft.endsOn == nil {
            Toggle("Free trial", isOn: $draft.isTrial)
            DatePicker(draft.isTrial ? "Trial ends" : "Next charge", selection: $draft.date, displayedComponents: .date)
        } else {
            DatePicker("Usable until", selection: Binding(get: { draft.endsOn ?? Date() }, set: { draft.endsOn = $0 }), displayedComponents: .date)
        }
        if businessOn { Toggle("Business", isOn: $draft.isBusiness) }
        Picker("Category", selection: $draft.category) {
            ForEach(SubscriptionCategory.allCases) { Text($0.label).tag($0) }
        }
    }
}
