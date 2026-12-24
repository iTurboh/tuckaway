import SwiftData
import SwiftUI

/// The business part of the review and edit screens.
struct ExpenseFields: View {
    @Binding var expense: ExpenseDraft
    let currency: String
    @Query(sort: \Job.createdAt, order: .reverse) private var jobs: [Job]
    @Environment(\.modelContext) private var context
    @State private var naming = false
    @State private var newName = ""
    @State private var newClient = ""

    init(expense: Binding<ExpenseDraft>, currency: String) {
        _expense = expense
        self.currency = currency
    }

    var body: some View {
        Section {
            LabeledContent("Receipt total") { amount("Needed", $expense.total) }
            LabeledContent("Tax included") { amount("Not set", $expense.tax) }
            Toggle("Only part is for business", isOn: $expense.isPartial)
            if expense.isPartial {
                LabeledContent("Business part") { amount("Needed", $expense.part) }
                if let part = expense.part, let total = expense.total, part > total {
                    Text("This is more than the receipt total.").font(.footnote).foregroundStyle(Color.urgent)
                }
            }
            Picker("Category", selection: $expense.category) {
                Text("Choose").tag(ExpenseCategory?.none)
                ForEach(ExpenseCategory.allCases) { Text($0.label).tag(Optional($0)) }
            }
            TextField("What it was for", text: $expense.purpose, axis: .vertical)
            TextField("Paid with", text: $expense.paidWith)
        } header: {
            Text("Expense")
        } footer: {
            if expense.category == .meals {
                Text("For meals, note who you met and why. Tuckaway records the full amount. Your accountant works out what's deductible.")
            } else {
                Text("A short note of what it was for makes your records stronger.")
            }
        }
        Section {
            Picker("Job", selection: $expense.job) {
                Text("None").tag(Job?.none)
                ForEach(jobs.filter { !$0.isClosed || $0 == expense.job }) { Text($0.name).tag(Optional($0)) }
            }
            if expense.job != nil { Toggle("Charge to client", isOn: $expense.isBillable) }
            Button("New job", systemImage: "plus") {
                newName = ""
                newClient = ""
                naming = true
            }
        }
        .alert("New job", isPresented: $naming) {
            TextField("Job name", text: $newName)
            TextField("Client (optional)", text: $newClient)
            Button("Cancel", role: .cancel) {}
            Button("Add") {
                let name = newName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { return }
                let job = Job(name: name, client: newClient.trimmingCharacters(in: .whitespaces))
                context.insert(job)
                expense.job = job
            }
        }
    }

    private func amount(_ prompt: String, _ value: Binding<Decimal?>) -> some View {
        TextField(prompt, value: value, format: .currency(code: currency))
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
    }
}

/// Edits the expense side of a saved receipt.
struct ExpenseEditor: View {
    let receipt: Receipt
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var store: String
    @State private var date: Date
    @State private var expense: ExpenseDraft

    init(receipt: Receipt, startAsBusiness: Bool = false) {
        self.receipt = receipt
        _store = State(initialValue: receipt.store)
        _date = State(initialValue: receipt.purchaseDate)
        var draft = ExpenseDraft(receipt)
        if startAsBusiness, !draft.isBusiness {
            draft.isBusiness = true
            draft.category = ExpenseCategory.guess(store: receipt.store, items: receipt.items.map { ($0.category, $0.price) })
            // Receipts saved before the business side existed have their text, but not these.
            let parsed = ReceiptParser().parse(receipt.text.components(separatedBy: "\n"))
            if draft.tax == nil { draft.tax = parsed.tax }
            if draft.paidWith.isEmpty { draft.paidWith = parsed.paidWith }
        }
        _expense = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Store", text: $store)
                    DatePicker("Purchased", selection: $date, in: ...Date(), displayedComponents: .date)
                    // A receipt with no products lives only on the business side, so it can't move.
                    if !receipt.items.isEmpty { Toggle("Business expense", isOn: $expense.isBusiness) }
                } footer: {
                    if !receipt.items.isEmpty { Text("This covers the whole receipt: \(receipt.items.map(\.name).sorted().joined(separator: ", ")).") }
                }
                if expense.isBusiness { ExpenseFields(expense: $expense, currency: receipt.currency) }
            }
            .navigationTitle("Edit expense")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        receipt.store = store.trimmingCharacters(in: .whitespaces)
                        receipt.purchaseDate = Calendar.current.startOfDay(for: date)
                        expense.apply(to: receipt)
                        context.saveOrReport()
                        ReminderService.sync()
                        dismiss()
                    }
                    .disabled(!expense.isComplete)
                }
            }
        }
    }
}

struct ExpenseDetailView: View {
    let receipt: Receipt
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var photo: PhotoChoice?

    var body: some View {
        // The page is still sliding away when it is deleted, and a deleted receipt can't be read.
        if receipt.isDeleted || receipt.modelContext == nil {
            Color(.systemGroupedBackground).ignoresSafeArea()
        } else {
            details
        }
    }

    private var details: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(receipt.amountText).font(.largeTitle.weight(.bold)).monospacedDigit()
                    Text(receipt.store.isEmpty ? "Unnamed store" : receipt.store).font(.headline)
                    Text(receipt.purchaseDate.formatted(date: .long, time: .omitted)).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                if !receipt.missing.isEmpty {
                    Button("Add " + receipt.missing.joined(separator: ", "), systemImage: "exclamationmark.triangle.fill") { editing = true }
                        .foregroundStyle(Color.soon)
                }
                if receipt.items.contains(where: \.isReturned) {
                    Label("Something here was returned. If you were refunded, edit the amount.", systemImage: "arrow.uturn.backward")
                        .font(.footnote).foregroundStyle(Color.soon)
                }
            }
            Section("Expense") {
                fact("Category", receipt.expenseCategory?.label ?? "")
                fact("What it was for", receipt.purpose)
                if receipt.businessPart != nil { fact("Receipt total", receipt.total?.formatted(.currency(code: receipt.currency)) ?? "") }
                fact("Tax on receipt", receipt.tax?.formatted(.currency(code: receipt.currency)) ?? "")
                fact("Paid with", receipt.paidWith)
                if let job = receipt.job {
                    NavigationLink(value: job) { LabeledContent("Job", value: job.name) }
                    fact("Charge to client", receipt.isBillable ? "Yes" : "No")
                }
            }
            if !receipt.items.isEmpty {
                Section("Products") {
                    ForEach(receipt.items.sorted { $0.name < $1.name }) { item in NavigationLink(value: item) { ItemRow(item: item) } }
                }
            }
            let pages = receipt.orderedPages
            if let first = pages.first, let image = UIImage(data: first.image) {
                Section("Receipt") {
                    Button { photo = PhotoChoice(images: pages.map(\.image)) } label: {
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: 130, height: 180, alignment: .top)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("View receipt photo")
                }
            }
            Section {
                Button("Delete receipt", systemImage: "trash", role: .destructive) { confirmDelete = true }.foregroundStyle(Color.urgent)
            }
        }
        .navigationTitle("Expense")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Edit") { editing = true } }
        .sheet(isPresented: $editing) { ExpenseEditor(receipt: receipt) }
        .sheet(item: $photo) { PhotoViewer(images: $0.images) }
        .confirmationDialog("Delete this receipt?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                dismiss()
                context.delete(receipt)
                context.saveOrReport()
                ReminderService.sync()
            }
        } message: {
            Text(receipt.items.isEmpty ? "Its photos are deleted too. This can't be undone."
                : "Its photos and \(receipt.items.count) \(receipt.items.count == 1 ? "product" : "products") are deleted too. This can't be undone.")
        }
    }

    @ViewBuilder
    private func fact(_ label: String, _ value: String) -> some View {
        if !value.isEmpty { LabeledContent(label, value: value).textSelection(.enabled) }
    }
}
