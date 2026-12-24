import SwiftData
import SwiftUI

@main
struct TuckawayApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        UserDefaults.standard.register(defaults: ReminderService.defaults)
        ProStore.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                Tab("Home", systemImage: "house") { HomeView() }
                Tab("Items", systemImage: "archivebox") { LibraryView() }
                Tab("Subscriptions", systemImage: "arrow.trianglehead.2.clockwise") { SubscriptionsView() }
                Tab("Settings", systemImage: "gearshape") { SettingsView() }
            }
            .tint(.brand)
        }
        .modelContainer(AppData.container)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { ReminderService.sync() }
        }
    }
}
