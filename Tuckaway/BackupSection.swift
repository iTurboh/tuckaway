import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Tells the person when something couldn't be saved, instead of failing quietly.
@MainActor
@Observable
final class SaveProblem {
    static let shared = SaveProblem()
    var isShowing = false
    private init() {}
}

extension ModelContext {
    @MainActor
    func saveOrReport() {
        do { try save() } catch { SaveProblem.shared.isShowing = true }
    }
}

struct BackupSection: View {
    private struct SharedFile: Identifiable {
        let id = UUID()
        let url: URL
    }

    @AppStorage(Backup.lastKey) private var last = 0.0
    @State private var working = false
    @State private var file: SharedFile?
    @State private var choosing = false
    @State private var message: String?

    var body: some View {
        Section {
            Button { save() } label: {
                HStack {
                    Label("Back up now", systemImage: "externaldrive.badge.plus")
                    Spacer()
                    if working { ProgressView() }
                }
            }
            .sheet(item: $file) { file in
                BackupShareSheet(url: file.url) { done in
                    if done { last = Date().timeIntervalSinceReferenceDate }
                }
            }
            Button("Restore a backup", systemImage: "arrow.counterclockwise") { choosing = true }
            .fileImporter(isPresented: $choosing, allowedContentTypes: [.data]) { result in
                if case .success(let url) = result { restore(url) }
            }
            LabeledContent("Last backup", value: last == 0 ? "Never" : Date(timeIntervalSinceReferenceDate: last).formatted(date: .abbreviated, time: .shortened))
            .alert("Backup", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
        } header: {
            Text("Backup")
        } footer: {
            Text("Makes one file with everything you've saved. Keep it somewhere other than this iPhone, such as iCloud Drive. It isn't locked with a password, so store it somewhere private. Restoring adds what's missing and never deletes anything.")
        }
        .disabled(working)
    }

    private func save() {
        working = true
        Task {
            // Anything typed a moment ago has to be stored before another context can read it.
            AppData.container.mainContext.saveOrReport()
            let url = await Task.detached(priority: .userInitiated) { try? Backup.make(context: ModelContext(AppData.container)) }.value
            working = false
            if let url { file = SharedFile(url: url) } else { message = "The backup couldn't be made. Check that your iPhone has free space, then try again." }
        }
    }

    private func restore(_ url: URL) {
        working = true
        Task {
            let text = await Task.detached(priority: .userInitiated) { () -> String in
                let allowed = url.startAccessingSecurityScopedResource()
                defer { if allowed { url.stopAccessingSecurityScopedResource() } }
                do {
                    let result = try Backup.restore(from: url, into: ModelContext(AppData.container))
                    let added = result.receipts + result.subscriptions + result.jobs + result.vehicles + result.trips
                    guard added > 0 else { return "Everything in that backup is already here." }
                    let parts = [(result.receipts, "receipt"), (result.subscriptions, "subscription"), (result.jobs, "job"), (result.vehicles, "vehicle"), (result.trips, "trip")]
                        .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)\($0.0 == 1 ? "" : "s")" }
                    return "Added \(parts.formatted(.list(type: .and)))." + (result.skipped > 0 ? " The rest was already here." : "")
                } catch {
                    return error.localizedDescription
                }
            }.value
            working = false
            message = text
            ReminderService.sync()
        }
    }
}

/// Reports whether the file was really sent or saved, so "Last backup" is honest.
private struct BackupShareSheet: UIViewControllerRepresentable {
    let url: URL
    let finished: (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, done, _, _ in finished(done) }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
