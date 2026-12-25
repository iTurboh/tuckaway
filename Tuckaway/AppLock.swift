import LocalAuthentication
import SwiftUI

/// Hides the app behind Face ID, Touch ID or the iPhone's passcode. The cover is its own window,
/// so it also hides any page that is open on top.
@MainActor
@Observable
final class AppLock {
    static let shared = AppLock()
    static let onKey = "appLock"

    private(set) var isLocked = false
    private(set) var isAsking = false
    private var window: UIWindow?

    private init() {}

    var isOn: Bool { UserDefaults.standard.bool(forKey: Self.onKey) }

    static var name: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "passcode"
        }
    }

    func lockAtLaunch() { if isOn { isLocked = true } }

    func phaseChanged(_ phase: ScenePhase) {
        guard isOn else { hide(); return }
        switch phase {
        case .background:
            isLocked = true
            show()
        case .inactive:
            // Covers the picture iPhone keeps for the app switcher.
            show()
        case .active:
            if isLocked {
                show()
                Task { await unlock() }
            } else {
                hide()
            }
        @unknown default: break
        }
    }

    func unlock() async {
        guard isLocked, !isAsking else { return }
        isAsking = true
        defer { isAsking = false }
        if await Self.confirm("Unlock Tuckaway") {
            isLocked = false
            hide()
        }
    }

    /// Turning the lock on or off needs the same check as opening the app.
    func set(_ on: Bool) async -> Bool {
        guard LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return false }
        guard await Self.confirm(on ? "Turn on the lock" : "Turn off the lock") else { return true }
        UserDefaults.standard.set(on, forKey: Self.onKey)
        return true
    }

    private static func confirm(_ reason: String) async -> Bool {
        let context = LAContext()
        // If the iPhone's passcode was removed there is nothing to check, and nobody should lose their records.
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return true }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    private func show() {
        guard window == nil, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let cover = UIWindow(windowScene: scene)
        cover.windowLevel = .alert + 1
        cover.rootViewController = UIHostingController(rootView: LockCover())
        cover.isHidden = false
        window = cover
    }

    private func hide() {
        window?.isHidden = true
        window = nil
    }
}

private struct LockCover: View {
    private let lock = AppLock.shared

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.fill").font(.system(size: 44)).foregroundStyle(Color.brand).accessibilityHidden(true)
            Text("Tuckaway").font(.title.weight(.bold))
            if lock.isLocked, !lock.isAsking {
                Button("Unlock") { Task { await lock.unlock() } }
                    .buttonStyle(.borderedProminent).tint(.brand).foregroundStyle(Color.onBrand).controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
        .ignoresSafeArea()
    }
}

/// A PDF or picture opened from Mail, Files or another app's share menu.
@MainActor
@Observable
final class IncomingFile {
    static let shared = IncomingFile()

    struct Pages: Identifiable {
        let id = UUID()
        let images: [UIImage]
    }

    var pages: Pages?
    var failed = false
    private init() {}

    func open(_ url: URL) {
        guard url.isFileURL else { return }
        let allowed = url.startAccessingSecurityScopedResource()
        var images = ReceiptReader.pages(ofPDF: url, limit: 6)
        if images.isEmpty, let data = try? Data(contentsOf: url), let image = UIImage(data: data) { images = [image] }
        if allowed { url.stopAccessingSecurityScopedResource() }
        // iPhone leaves a copy in the app's Inbox. It isn't needed once it has been read.
        if url.path.contains("/Inbox/") { try? FileManager.default.removeItem(at: url) }
        if images.isEmpty { failed = true } else { pages = Pages(images: images) }
    }
}
