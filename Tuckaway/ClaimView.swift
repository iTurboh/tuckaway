import SwiftUI

struct ClaimView: View {
    let item: OwnedItem
    @Environment(\.dismiss) private var dismiss
    @State private var kind: ClaimLetter.Kind
    @State private var request: ClaimLetter.Request
    @State private var problem = ""
    @State private var text = ""
    @State private var isEdited = false
    @State private var share: SharedClaim?
    @State private var showPro = false

    private struct SharedClaim: Identifiable {
        let id = UUID()
        let subject: String
        let text: String
        let pdf: URL?
    }

    init(item: OwnedItem) {
        self.item = item
        let canReturn = item.returnBy.map { DeadlineMath.daysLeft(until: $0) >= 0 } ?? false
        _kind = State(initialValue: canReturn ? .returning : .warranty)
        _request = State(initialValue: canReturn ? .refund : .repair)
    }

    private var deadline: Date? { kind == .returning ? item.returnBy : item.warrantyEnds }
    private var hasEnded: Bool { deadline.map { DeadlineMath.daysLeft(until: $0) < 0 } ?? false }

    private var letter: ClaimLetter {
        ClaimLetter(
            kind: kind, request: request, product: item.name, brand: item.brand, model: item.modelNumber, serial: item.serial, store: item.store,
            purchased: item.purchaseDate.formatted(date: .long, time: .omitted), price: item.priceText,
            deadline: hasEnded ? nil : deadline?.formatted(date: .long, time: .omitted), problem: problem, hasProof: ProStore.shared.isPro
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $kind) { ForEach(ClaimLetter.Kind.allCases) { Text($0.label).tag($0) } }
                        .pickerStyle(.segmented)
                    Picker("Ask for", selection: $request) { ForEach(ClaimLetter.Request.options(for: kind)) { Text($0.label).tag($0) } }
                    TextField(kind == .returning ? "Reason (optional)" : "What's wrong, and when it started", text: $problem, axis: .vertical).lineLimit(2...6)
                    if hasEnded {
                        Label(kind == .returning ? "The return window has ended, so the store may say no." : "The warranty has ended by your records. It can still be worth asking.", systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote).foregroundStyle(Color.soon)
                    } else if deadline == nil {
                        Label("No end date is saved, so the message doesn't mention one.", systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    TextField("Message", text: Binding(get: { text }, set: { text = $0; isEdited = true }), axis: .vertical)
                    if isEdited { Button("Start the message again") { rewrite(force: true) } }
                } header: {
                    Text("Message")
                } footer: {
                    Text(ProStore.shared.isPro ? "You can edit this. Your proof of purchase is attached when you share it, and you choose where it goes."
                        : "You can edit this. Pro attaches your proof of purchase as a PDF.")
                }
                if !ProStore.shared.isPro { Button("See Tuckaway Pro") { showPro = true } }
            }
            .navigationTitle("Make a claim")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Share") {
                        share = SharedClaim(subject: letter.subject, text: text, pdf: ProStore.shared.isPro ? try? ClaimPDF.make(for: item) : nil)
                    }
                }
            }
            .onAppear { rewrite(force: false) }
            .onChange(of: kind) {
                if !ClaimLetter.Request.options(for: kind).contains(request) { request = ClaimLetter.Request.options(for: kind)[0] }
                rewrite(force: false)
            }
            .onChange(of: request) { rewrite(force: false) }
            .onChange(of: problem) { rewrite(force: false) }
            .sheet(item: $share) { ClaimShareSheet(subject: $0.subject, text: $0.text, pdf: $0.pdf) }
            .sheet(isPresented: $showPro) { ProView() }
        }
    }

    /// Never writes over something the person typed, unless they ask.
    private func rewrite(force: Bool) {
        guard force || !isEdited else { return }
        text = letter.body
        isEdited = false
    }
}

private struct ClaimShareSheet: UIViewControllerRepresentable {
    let subject: String
    let text: String
    let pdf: URL?

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [MessageSource(subject: subject, text: text)] + (pdf.map { [$0 as Any] } ?? []), applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}

    /// Gives Mail a subject line as well as the text.
    private final class MessageSource: NSObject, UIActivityItemSource {
        let subject: String
        let text: String
        init(subject: String, text: String) {
            self.subject = subject
            self.text = text
        }

        func activityViewControllerPlaceholderItem(_ controller: UIActivityViewController) -> Any { text }
        func activityViewController(_ controller: UIActivityViewController, itemForActivityType type: UIActivity.ActivityType?) -> Any? { text }
        func activityViewController(_ controller: UIActivityViewController, subjectForActivityType type: UIActivity.ActivityType?) -> String { subject }
    }
}
