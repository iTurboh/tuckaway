import SwiftData
import SwiftUI

@main
struct TuckawayApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Space.businessOnKey) private var businessOn = false

    init() {
        UserDefaults.standard.register(defaults: ReminderService.defaults)
        #if DEBUG
        if ProcessInfo.processInfo.environment["TUCKAWAY_IN_MEMORY"] != nil {
            for key in [Space.businessOnKey, Space.currentKey, RecallStore.onKey, AppLock.onKey] { UserDefaults.standard.removeObject(forKey: key) }
        }
        #endif
        #if DEBUG
        DemoData.addIfAsked()
        #endif
        ProStore.shared.start()
        AppLock.shared.lockAtLaunch()
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                Tab("Home", systemImage: "house") { HomeView() }
                Tab("Items", systemImage: "archivebox") { LibraryView() }
                if businessOn {
                    Tab("Business", systemImage: "briefcase") { BusinessView() }
                }
                Tab("Subscriptions", systemImage: "arrow.trianglehead.2.clockwise") { SubscriptionsView() }
                Tab("Settings", systemImage: "gearshape") { SettingsView() }
            }
            .tint(.brand)
            .alert("That couldn't be saved", isPresented: Binding(get: { SaveProblem.shared.isShowing }, set: { SaveProblem.shared.isShowing = $0 })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your iPhone may be out of space. Free some up, then make the change again.")
            }
            .onOpenURL { IncomingFile.shared.open($0) }
            .sheet(item: Binding(get: { IncomingFile.shared.pages }, set: { IncomingFile.shared.pages = $0 })) { file in
                AddReceiptView(existing: itemCount, incoming: file.images)
            }
            .alert("That file couldn't be opened", isPresented: Binding(get: { IncomingFile.shared.failed }, set: { IncomingFile.shared.failed = $0 })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Tuckaway can open PDFs and pictures. A locked PDF needs its password removed first.")
            }
            .modelContainer(AppData.container)
        }
        .onChange(of: scenePhase) { _, phase in
            AppLock.shared.phaseChanged(phase)
            if phase == .active {
                ReminderService.sync()
                RecallStore.shared.updateIfNeeded()
            }
        }
    }

    private var itemCount: Int {
        (try? AppData.container.mainContext.fetchCount(FetchDescriptor<OwnedItem>())) ?? 0
    }
}
