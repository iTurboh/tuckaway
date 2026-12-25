import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

/// Choose a photo source, wait for the reading, then review.
struct AddReceiptView: View {
    let existing: Int
    var forBusiness = Space.current == .business
    /// Pages opened from another app, read straight away.
    var incoming: [UIImage] = []

    @Environment(\.dismiss) private var dismiss
    @State private var draft: ReceiptDraft?
    @State private var reading = false
    @State private var scanning = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var problem: String?
    @State private var showPro = false
    @State private var choosingFile = false

    private var isFull: Bool { !ProStore.shared.canAdd(1, to: existing) }

    var body: some View {
        NavigationStack {
            if let draft {
                ReviewView(draft: draft, existing: existing) { dismiss() }
            } else {
                sources
            }
        }
        .interactiveDismissDisabled(draft != nil || reading)
        .onAppear { if !incoming.isEmpty, draft == nil, !reading, !isFull { read(incoming) } }
    }

    private var sources: some View {
        List {
            if isFull {
                Section {
                    Text("The free version holds \(ProStore.freeItemLimit) items, and yours is full. Upgrade for unlimited items, or delete one you no longer need.")
                    Button("See Tuckaway Pro") { showPro = true }
                }
            }
            Section {
                if VNDocumentCameraViewController.isSupported {
                    Button { scanning = true } label: { Label("Scan with the camera", systemImage: "doc.viewfinder") }
                }
                PhotosPicker(selection: $picked, maxSelectionCount: 6, matching: .images) {
                    Label("Choose from Photos", systemImage: "photo.on.rectangle")
                }
                Button { choosingFile = true } label: { Label("Choose a PDF", systemImage: "doc") }
                Button { draft = started(ReceiptDraft()) } label: { Label("Enter by hand", systemImage: "square.and.pencil") }
                #if DEBUG
                if ProcessInfo.processInfo.environment["TUCKAWAY_SAMPLE"] != nil {
                    Button("Use sample receipt") { read([SampleReceipt.image()]) }
                    Button("Use dark sample") { read([SampleReceipt.image(dark: true)]) }
                }
                #endif
            } footer: {
                Text("One receipt at a time. For a long receipt, scan it in parts. Photos are read on this iPhone and never uploaded.")
            }
            .disabled(isFull || reading)
        }
        .navigationTitle("Add receipt")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        }
        .overlay {
            if reading {
                ProgressView("Reading your receipt")
                    .controlSize(.large)
                    .padding(32)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
            }
        }
        .fullScreenCover(isPresented: $scanning) {
            DocumentCamera { images in
                scanning = false
                if !images.isEmpty { read(images) }
            } failed: { message in
                scanning = false
                problem = message
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showPro) { ProView() }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.pdf]) { result in
            guard case .success(let url) = result else { return }
            let images = ReceiptReader.pages(ofPDF: url, limit: 6)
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
                    problem = "Those photos could not be opened."
                } else {
                    read(images)
                }
            }
        }
        .alert("Couldn't read the receipt", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    private func started(_ draft: ReceiptDraft) -> ReceiptDraft {
        guard forBusiness, ProStore.shared.isBusiness else { return draft }
        var draft = draft
        draft.expense.isBusiness = true
        draft.trackItems = draft.hasTrackableItems
        return draft
    }

    private func read(_ images: [UIImage]) {
        reading = true
        Task {
            defer { reading = false }
            do { draft = started(try await ReceiptReader.read(images)) } catch { problem = error.localizedDescription }
        }
    }
}

struct DocumentCamera: UIViewControllerRepresentable {
    let finished: ([UIImage]) -> Void
    let failed: (String) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let camera = VNDocumentCameraViewController()
        camera.delegate = context.coordinator
        return camera
    }

    func updateUIViewController(_ camera: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        private let parent: DocumentCamera
        init(_ parent: DocumentCamera) { self.parent = parent }

        func documentCameraViewController(_ camera: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            parent.finished((0..<scan.pageCount).map(scan.imageOfPage))
        }

        func documentCameraViewControllerDidCancel(_ camera: VNDocumentCameraViewController) {
            parent.finished([])
        }

        func documentCameraViewController(_ camera: VNDocumentCameraViewController, didFailWithError error: Error) {
            parent.failed("The camera could not be used. Check Settings > Tuckaway > Camera.")
        }
    }
}

#if DEBUG
/// A made-up receipt, drawn as a picture so tests go through the real text recognition.
enum SampleReceipt {
    static func image(dark: Bool = false) -> UIImage {
        let bought = Calendar.current.date(byAdding: .day, value: -4, to: Date()) ?? Date()
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: bought)
        let date = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        let rows: [(String, String)] = [
            ("NORTHSIDE ELECTRONICS", ""), ("1200 Market Street", ""), ("Date: \(date) 15:42", ""), ("", ""),
            ("WIRELESS HEADPHONES", "249.99"), ("USB CABLE", "14.50"), ("", ""),
            ("SUBTOTAL", "264.49"), ("SALES TAX", "21.16"), ("TOTAL", "285.65"), ("", ""),
            ("Returns accepted within 30 days", ""), ("with receipt.", ""), ("1 year manufacturer warranty.", ""),
        ]
        return draw(rows, paper: dark ? UIColor(white: 0.2, alpha: 1) : .white, ink: dark ? UIColor(white: 0.07, alpha: 1) : .black)
    }

    /// Laid out like the iPhone's own Subscriptions page, with made-up services.
    static func subscriptions() -> UIImage {
        func soon(_ days: Int) -> String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "MMMM d"
            return formatter.string(from: Calendar.current.date(byAdding: .day, value: days, to: Date()) ?? Date())
        }
        return draw([
            ("Subscriptions", ""), ("Active", ""), ("", ""),
            ("Sketch Daily", ""), ("Pro (Monthly)", ""), ("Renews \(soon(5))", "$12.99"), ("", ""),
            ("Weather Pal", ""), ("Premium (1 Year)", ""), ("Renews \(soon(40))", "$24.00"), ("", ""),
            ("Focus Timer", ""), ("Free trial (Monthly)", ""), ("Trial ends \(soon(3))", "$4.99"),
        ], paper: .white, ink: .black)
    }

    private static func draw(_ rows: [(String, String)], paper: UIColor, ink: UIColor) -> UIImage {
        let size = CGSize(width: 900, height: 1100)
        return UIGraphicsImageRenderer(size: size).image { context in
            paper.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let style: [NSAttributedString.Key: Any] = [.font: UIFont.monospacedSystemFont(ofSize: 36, weight: .medium), .foregroundColor: ink]
            for (index, row) in rows.enumerated() {
                let y = 60 + CGFloat(index) * 70
                row.0.draw(at: CGPoint(x: 50, y: y), withAttributes: style)
                row.1.draw(at: CGPoint(x: 700, y: y), withAttributes: style)
            }
        }
    }
}
#endif
