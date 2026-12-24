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
            for key in [Space.businessOnKey, Space.currentKey] { UserDefaults.standard.removeObject(forKey: key) }
        }
        #endif
        ProStore.shared.start()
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
        }
        .modelContainer(AppData.container)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { ReminderService.sync() }
        }
    }
}
