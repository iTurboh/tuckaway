import SwiftUI

struct SettingsView: View {
    @AppStorage(ReminderService.returnLeadKey) private var returnLead = 3
    @AppStorage(ReminderService.warrantyLeadKey) private var warrantyLead = 30
    @AppStorage(ReminderService.renewalLeadKey) private var renewalLead = 2
    @AppStorage(ReminderService.hourKey) private var hour = 9
    @AppStorage(SmartReader.lastScanKey) private var lastScan = ""
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var blocked = false
    @State private var showPro = false
    @State private var showBusiness = false
    @AppStorage(Space.businessOnKey) private var businessOn = false
    @AppStorage(AppLock.onKey) private var lockOn = false
    @State private var noPasscode = false
    @State private var reader = SmartReader.status

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Use for business", isOn: Binding(
                        get: { businessOn },
                        set: { on in
                            if on, !ProStore.shared.isBusiness { showBusiness = true } else { businessOn = on }
                        }
                    ))
                } footer: {
                    Text("Adds a Business tab for expenses, jobs, equipment and accountant exports. Turning it off hides the tab and keeps your records.")
                }
                Section {
                    if blocked {
                        Text("Notifications are off, so reminders can't reach you.")
                        Button("Open iPhone Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                    }
                    Picker("Before a return window closes", selection: $returnLead) {
                        ForEach([1, 3, 5, 7], id: \.self) { Text($0 == 1 ? "1 day" : "\($0) days").tag($0) }
                    }
                    Picker("Before a warranty ends", selection: $warrantyLead) {
                        ForEach([14, 30, 60, 90], id: \.self) { Text("\($0) days").tag($0) }
                    }
                    Picker("Before a subscription renews", selection: $renewalLead) {
                        ForEach([1, 2, 3, 7], id: \.self) { Text($0 == 1 ? "1 day" : "\($0) days").tag($0) }
                    }
                    Picker("Time of day", selection: $hour) {
                        ForEach(6...21, id: \.self) { Text(label(forHour: $0)).tag($0) }
                    }
                } header: {
                    Text("Reminders")
                } footer: {
                    Text("You also get one on the last day to return, and a week before a warranty ends, and in the 2 days before a free trial ends. Weekly subscriptions don't send reminders.")
                }
                Section {
                    LabeledContent("Apple Intelligence", value: readerLabel)
                    if !lastScan.isEmpty { LabeledContent("On the last scan", value: lastScanLabel) }
                } header: {
                    Text("Receipt reading")
                } footer: {
                    Text(reader == .ready
                        ? "It helps name products and choose categories. Everything stays on this iPhone."
                        : "Scanning still works. Product names and categories may need more correcting.")
                }
                Section {
                    Toggle("Lock with \(AppLock.name)", isOn: Binding(get: { lockOn }, set: { on in
                        Task { noPasscode = await !AppLock.shared.set(on) }
                    }))
                    .alert("Set a passcode first", isPresented: $noPasscode) {
                        Button("OK", role: .cancel) {}
                    } message: {
                        Text("Add a passcode in your iPhone's Settings, then turn on the lock.")
                    }
                } footer: {
                    Text("Asks each time you come back to the app. Your iPhone's passcode always works too.")
                }
                BackupSection()
                Section {
                    Button(ProStore.shared.isBusiness ? "Tuckaway Business is active" : ProStore.shared.isPro ? "Tuckaway Pro is active" : "Get Tuckaway Pro") { showPro = true }
                    NavigationLink("Privacy") { PrivacyView() }
                }
            }
            .navigationTitle("Settings")
            .sheet(isPresented: $showPro) { ProView() }
            .sheet(isPresented: $showBusiness) { ProView(plan: .business) }
            .onChange(of: [returnLead, warrantyLead, renewalLead, hour]) { ReminderService.sync() }
            .task(id: scenePhase) {
                blocked = await ReminderService.isBlocked()
                reader = SmartReader.status
            }
        }
    }

    /// The technical reason helps while testing, so only the copy installed from GitHub shows it.
    private var lastScanLabel: String {
        lastScan.hasPrefix("Failed") && !ProStore.isSideloadBuild ? "Couldn't help" : lastScan
    }

    private var readerLabel: String {
        switch reader {
        case .ready: return "Ready"
        case .turnedOff: return "Turned off"
        case .downloading: return "Downloading"
        case .unsupported: return "Not available"
        }
    }

    private func label(forHour hour: Int) -> String {
        (Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()).formatted(date: .omitted, time: .shortened)
    }
}
