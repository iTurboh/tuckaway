import SwiftData
import SwiftUI

/// Check what was read, or edit an item later. Nothing is saved until Save is tapped.
struct ReviewView: View {
    @State var draft: ReceiptDraft
    var existing = 0
    var editing: OwnedItem?
    let done: () -> Void

    @Environment(\.modelContext) private var context
    @State private var showPro = false
    @State private var photo: PhotoChoice?
    @State private var looksSaved = false
    @AppStorage(Space.businessOnKey) private var businessOn = false

    private var others: Int { max(0, (editing?.receipt?.items.count ?? 1) - 1) }

    var body: some View {
        Form {
            if draft.scanned { scanSummary }
            if businessOn, editing == nil {
                Section {
                    Picker("Used for", selection: $draft.expense.isBusiness) {
                        Text("Personal").tag(false)
                        Text("Business").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: draft.expense.isBusiness) { _, business in draft.trackItems = !business || draft.hasTrackableItems }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            Section {
                TextField("Store", text: $draft.store)
                DatePicker("Purchased", selection: $draft.date, in: ...Date(), displayedComponents: .date)
                    .onChange(of: draft.date) { draft.dateNeedsCheck = false }
                if draft.dateNeedsCheck {
                    Label("Check this date. It was missing or could be read two ways.", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(Color.soon)
                }
                if looksSaved {
                    Label("You already saved a receipt with this store, date and total.", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(Color.soon)
                }
            } header: {
                Text("Purchase")
            } footer: {
                if others > 0 {
                    Text("The store and date are shared with \(others) other \(others == 1 ? "item" : "items") on this receipt.")
                }
            }
            if draft.expense.isBusiness {
                ExpenseFields(expense: $draft.expense, currency: draft.currency)
                Section {
                    Toggle("Track products too", isOn: $draft.trackItems)
                } footer: {
                    Text("Turn on for anything with a return window, a warranty or a serial number.")
                }
            }
            if draft.trackItems { products }
        }
        .onAppear(perform: checkSaved)
        .onChange(of: [draft.store, "\(draft.date)", "\(draft.expense.total ?? 0)"]) { checkSaved() }
        .navigationTitle(editing == nil ? (draft.scanned ? "Check details" : "New item") : "Edit item")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: done) }
            ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!draft.canSave) }
        }
        .sheet(isPresented: $showPro) { ProView() }
        .sheet(item: $photo) { PhotoViewer(images: $0.images) }
    }

    /// Saving a receipt twice would count the expense twice.
    private func checkSaved() {
        guard editing == nil, let total = draft.expense.total, !draft.store.isEmpty else { looksSaved = false; return }
        let saved = (try? context.fetch(FetchDescriptor<Receipt>())) ?? []
        looksSaved = saved.contains {
            $0.total == total && Calendar.current.isDate($0.purchaseDate, inSameDayAs: draft.date) && $0.store.caseInsensitiveCompare(draft.store) == .orderedSame
        }
    }

    @ViewBuilder
    private var products: some View {
            Section {
                TermPicker(title: "Return window", term: $draft.returnTerm, source: $draft.returnSource, start: draft.date,
                           presets: [.days(14), .days(30), .days(60), .days(90)])
            } footer: {
                if draft.noReturns { Text("This receipt appears to say that returns aren't accepted.") }
            }
            ForEach($draft.items) { $item in
                ItemFields(item: $item, start: draft.date, currency: draft.currency, showToggle: draft.items.count > 1,
                           showEquipment: draft.expense.isBusiness)
            }
            if editing == nil {
                Button("Add another product", systemImage: "plus") { draft.items.append(ItemDraft()) }
            }
    }

    @ViewBuilder
    private var scanSummary: some View {
        Section {
            HStack(spacing: 14) {
                if let data = draft.pages.first, let image = UIImage(data: data) {
                    Button { photo = PhotoChoice(images: draft.pages) } label: {
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: 64, height: 84)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("View receipt photo")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Compare with your receipt").font(.headline)
                    Text("Anything not printed is left blank for you to fill in.").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if draft.trackItems, draft.termsNeedCheck {
                Label("Check the return and warranty terms. The wording was unclear, or listed more than one length and the shortest was used.", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundStyle(Color.soon)
            }
            if draft.trackItems, draft.warrantyIsShared {
                Label("The printed warranty was added to every product. Clear it on any it doesn't cover.", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote).foregroundStyle(Color.soon)
            }
        }
    }

    private func save() {
        if let editing {
            draft.update(editing)
        } else {
            guard ProStore.shared.canAdd(draft.included.count, to: existing) else { showPro = true; return }
            draft.insert(into: context)
        }
        context.saveOrReport()
        Task {
            await ReminderService.askIfNeeded()
            ReminderService.sync()
        }
        done()
    }
}

private struct ItemFields: View {
    @Binding var item: ItemDraft
    let start: Date
    let currency: String
    let showToggle: Bool
    var showEquipment = false

    var body: some View {
        Section {
            if showToggle {
                Toggle(item.name.isEmpty ? "Keep this product" : "Keep \(item.name)", isOn: $item.include)
            }
            if item.include {
                TextField("Product name", text: $item.name)
                Picker("Category", selection: $item.category) {
                    ForEach(ItemCategory.allCases) { Label($0.label, systemImage: $0.icon).tag($0) }
                }
                TextField("Price", value: $item.price, format: .currency(code: currency)).keyboardType(.decimalPad)
                TermPicker(title: "Warranty", term: $item.warranty, source: $item.warrantySource, start: start,
                           presets: [.days(90), .months(12), .months(24), .months(36), .months(60)])
                if showEquipment { Toggle("Business equipment", isOn: $item.isEquipment) }
                DisclosureGroup("Brand, serial number and notes") {
                    TextField("Brand", text: $item.brand)
                    TextField("Model number", text: $item.modelNumber).autocorrectionDisabled()
                    TextField("Serial number", text: $item.serial).autocorrectionDisabled().textInputAutocapitalization(.characters)
                    TextField("Notes", text: $item.notes, axis: .vertical)
                }
            }
        }
    }
}

/// Pick a length or an exact last day, and see the resulting deadline straight away.
struct TermPicker: View {
    let title: String
    @Binding var term: CoverTerm
    @Binding var source: TermSource
    let start: Date
    let presets: [CoverTerm]

    private var exactDate: Binding<Date> {
        Binding(
            get: { term.deadline(from: start) ?? start },
            set: { term = .date($0); source = .you }
        )
    }

    private var isDate: Bool { if case .date = term { return true } else { return false } }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                Menu {
                    ForEach(presets, id: \.self) { preset in
                        Button(preset.label) { term = preset; source = .you }
                    }
                    Button("Choose the last day") { exactDate.wrappedValue = term.deadline(from: start) ?? start }
                    if term != .none {
                        Button("Clear", role: .destructive) { term = .none; source = .none }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(term.label)
                        Image(systemName: "chevron.up.chevron.down").font(.caption)
                    }
                }
                .accessibilityLabel("\(title), \(term.label)")
            }
            if isDate {
                DatePicker("Last day", selection: exactDate, displayedComponents: .date)
            }
            if let deadline = term.deadline(from: start) {
                Text(["Ends \(deadline.formatted(date: .long, time: .omitted))", source.label].compactMap { $0 }.joined(separator: ". "))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

struct PhotoChoice: Identifiable {
    let id = UUID()
    let images: [Data]
}

struct PhotoViewer: View {
    let images: [Data]
    @Environment(\.dismiss) private var dismiss
    @State private var zoomed = false

    var body: some View {
        NavigationStack {
            GeometryReader { space in
                ScrollView(zoomed ? [.horizontal, .vertical] : .vertical) {
                    VStack(spacing: 12) {
                        ForEach(images.indices, id: \.self) { index in
                            if let image = UIImage(data: images[index]) {
                                Image(uiImage: image).resizable().scaledToFit()
                                    .frame(width: space.size.width * (zoomed ? 2.2 : 1))
                                    .accessibilityLabel("Receipt page \(index + 1)")
                            }
                        }
                    }
                }
                .onTapGesture(count: 2) { withAnimation { zoomed.toggle() } }
            }
            .navigationTitle("Receipt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(zoomed ? "Zoom out" : "Zoom in", systemImage: zoomed ? "minus.magnifyingglass" : "plus.magnifyingglass") {
                        withAnimation { zoomed.toggle() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
