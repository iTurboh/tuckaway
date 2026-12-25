import SwiftData
import SwiftUI

struct ItemDetailView: View {
    @Bindable var item: OwnedItem

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var showPro = false
    @State private var photo: PhotoChoice?
    @State private var pdf: SharedFile?
    @State private var pdfProblem = false
    @State private var makingExpense = false
    @State private var claiming = false
    @State private var showBusiness = false
    @AppStorage(Space.businessOnKey) private var businessOn = false

    private struct SharedFile: Identifiable {
        let id = UUID()
        let url: URL
    }

    var body: some View {
        // The page is still sliding away when its item is deleted, and a deleted item can't be read.
        if item.isDeleted || item.modelContext == nil {
            Color(.systemGroupedBackground).ignoresSafeArea()
        } else {
            details
        }
    }

    private var details: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    CategoryIcon(category: item.category, size: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).font(.title2.weight(.bold))
                        if !item.brand.isEmpty { Text(item.brand).foregroundStyle(.secondary) }
                    }
                }
            }
            if RecallStore.shared.isOn, !RecallStore.shared.matches(for: [item]).isEmpty {
                NavigationLink { RecallsView() } label: {
                    Label("There's a recall notice to check", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.urgent)
                }
            }
            if item.isReturned {
                Section { Label("You returned this item", systemImage: "arrow.uturn.backward") }
            } else {
                Section("Deadlines") {
                    deadline("Return window", ends: item.returnBy, source: item.returnSource, soonWithin: Urgency.returnSoon)
                    deadline("Warranty", ends: item.warrantyEnds, source: item.warrantySource, soonWithin: Urgency.warrantySoon)
                }
            }
            Section("Purchase") {
                fact("Store", item.store)
                fact("Purchased", item.purchaseDate.formatted(date: .long, time: .omitted))
                fact("Price", item.priceText ?? "")
                fact("Model number", item.modelNumber)
                fact("Serial number", item.serial)
                if !item.notes.isEmpty { Text(item.notes) }
            }
            if businessOn, let receipt = item.receipt {
                Section("Business") {
                    if receipt.isBusiness {
                        NavigationLink(value: receipt) { LabeledContent("Expense", value: receipt.amountText) }
                    } else {
                        Button("Use as a business expense", systemImage: "briefcase") {
                            if ProStore.shared.isBusiness { makingExpense = true } else { showBusiness = true }
                        }
                    }
                }
                if receipt.isBusiness { EquipmentSection(item: item) }
            }
            if let pages = item.receipt?.orderedPages, !pages.isEmpty {
                Section("Receipt") {
                    ScrollView(.horizontal) {
                        HStack(spacing: 12) {
                            ForEach(pages) { page in
                                if let image = UIImage(data: page.image) {
                                    Button { photo = PhotoChoice(images: pages.map(\.image)) } label: {
                                        Image(uiImage: image).resizable().scaledToFill()
                                            .frame(width: 130, height: 180, alignment: .top)
                                            .clipShape(RoundedRectangle(cornerRadius: 10))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("View receipt photo")
                                }
                            }
                        }
                    }
                }
            }
            Section {
                if !item.isReturned {
                    Button("Make a claim or return", systemImage: "envelope") { claiming = true }
                        .sheet(isPresented: $claiming) { ClaimView(item: item) }
                }
                Button("Share proof of purchase", systemImage: "square.and.arrow.up", action: share)
                Button(item.isReturned ? "Mark as kept" : "Mark as returned", systemImage: "arrow.uturn.backward") {
                    item.isReturned.toggle()
                    context.saveOrReport()
                    ReminderService.sync()
                }
                Button("Delete item", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    .foregroundStyle(Color.urgent)
            } footer: {
                Text("Proof of purchase is a PDF with these details and the receipt photo.")
            }
        }
        .checksRecalls(for: [item])
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Edit") { editing = true } }
        .sheet(isPresented: $editing) {
            NavigationStack { ReviewView(draft: ReceiptDraft(editing: item), editing: item) { editing = false } }
        }
        .sheet(isPresented: $showPro) { ProView() }
        .sheet(isPresented: $showBusiness) { ProView(plan: .business) }
        .sheet(isPresented: $makingExpense) {
            if let receipt = item.receipt { ExpenseEditor(receipt: receipt, startAsBusiness: true) }
        }
        .sheet(item: $photo) { PhotoViewer(images: $0.images) }
        .sheet(item: $pdf) { ShareSheet(url: $0.url) }
        .alert("The PDF couldn't be made", isPresented: $pdfProblem) { Button("OK", role: .cancel) {} }
        .confirmationDialog("Delete this item?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive, action: delete)
        } message: {
            Text(item.isBusiness ? "The business expense and its receipt are kept. This can't be undone." : (item.receipt?.items.count ?? 1) > 1
                ? "Other items from this receipt keep its photos. This can't be undone."
                : "Its receipt photos are deleted too. This can't be undone.")
        }
    }

    @ViewBuilder
    private func deadline(_ title: String, ends: Date?, source: TermSource, soonWithin: Int) -> some View {
        if let ends {
            let days = DeadlineMath.daysLeft(until: ends)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.headline)
                    Spacer()
                    Text(DeadlineMath.countdown(days))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Urgency.color(days, soonWithin: soonWithin))
                }
                ProgressView(value: elapsed(until: ends))
                    .tint(Urgency.color(days, soonWithin: soonWithin))
                    .accessibilityHidden(true)
                Text(["\(days < 0 ? "Ended" : "Ends") \(ends.formatted(date: .long, time: .omitted))", source.label].compactMap { $0 }.joined(separator: ". "))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        } else {
            LabeledContent(title) { Button("Add") { editing = true } }
        }
    }

    private func elapsed(until end: Date) -> Double {
        let whole = end.timeIntervalSince(item.purchaseDate)
        guard whole > 0 else { return 1 }
        return min(max(Date().timeIntervalSince(item.purchaseDate) / whole, 0), 1)
    }

    @ViewBuilder
    private func fact(_ label: String, _ value: String) -> some View {
        if !value.isEmpty { LabeledContent(label, value: value).textSelection(.enabled) }
    }

    private func share() {
        guard ProStore.shared.isPro else { showPro = true; return }
        do { pdf = SharedFile(url: try ClaimPDF.make(for: item)) } catch { pdfProblem = true }
    }

    private func delete() {
        dismiss()
        if let receipt = item.receipt, receipt.items.count <= 1, !receipt.isBusiness { context.delete(receipt) } else { context.delete(item) }
        context.saveOrReport()
        ReminderService.sync()
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
