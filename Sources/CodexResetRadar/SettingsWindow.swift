import AppKit
import RadarCore
import ServiceManagement
import SwiftUI

enum SettingsPane: String, CaseIterable, Identifiable {
    case general
    case notifications
    case updates
    case about

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .general: "General"
        case .notifications: "Notifications"
        case .updates: "Updates"
        case .about: "About"
        }
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape.fill"
        case .notifications: "bell.badge.fill"
        case .updates: "arrow.triangle.2.circlepath"
        case .about: "info.circle.fill"
        }
    }

    var badgeColor: Color {
        switch self {
        case .general: .gray
        case .notifications: .orange
        case .updates: .blue
        case .about: .gray
        }
    }
}

/// Owns and presents the Settings window. Because the app runs as `LSUIElement` (no Dock icon),
/// opening Settings closes the menu bar panel first and explicitly activates the application so
/// the window always comes to the front on the active space.
@MainActor
final class SettingsWindowController: NSObject {
    private let model: RadarModel
    private let updater: Updater
    private var window: NSWindow?

    init(model: RadarModel, updater: Updater) {
        self.model = model
        self.updater = updater
    }

    func open() {
        let window = window ?? makeWindow()
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate()
    }

    private func makeWindow() -> NSWindow {
        let rootView = SettingsView()
            .environmentObject(model)
            .environmentObject(updater)
        let hostingController = NSHostingController(rootView: rootView)
        let window = NSWindow(contentViewController: hostingController)
        window.title = String(localized: "Settings")
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace]
        window.setContentSize(NSSize(width: 640, height: 460))
        window.center()
        window.setFrameAutosaveName("CodexResetRadarSettingsWindow")
        return window
    }
}

struct SettingsView: View {
    @State private var selection: SettingsPane = .general

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section {
                    sidebarRow(.general)
                    sidebarRow(.notifications)
                    sidebarRow(.updates)
                }
                Section {
                    sidebarRow(.about)
                } header: {
                    Text(verbatim: "Codex Reset Radar")
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 190, ideal: 200, max: 210)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    SettingsBadge(symbolName: selection.symbolName, color: selection.badgeColor, size: 24)
                    Text(selection.title)
                        .font(.title3.weight(.semibold))
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 2)

                Group {
                    switch selection {
                    case .general:
                        GeneralSettingsPane()
                    case .notifications:
                        NotificationsSettingsPane()
                    case .updates:
                        UpdatesSettingsPane()
                    case .about:
                        AboutSettingsPane()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: 640, height: 460)
        .tint(.signalBlue)
    }

    private func sidebarRow(_ pane: SettingsPane) -> some View {
        HStack(spacing: 8) {
            SettingsBadge(symbolName: pane.symbolName, color: pane.badgeColor, size: 22)
            Text(pane.title)
        }
        .tag(pane)
    }
}

private struct SettingsBadge: View {
    let symbolName: String
    let color: Color
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                .fill(color.gradient)
            Image(systemName: symbolName)
                .font(.system(size: size * 0.54, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - General

private struct GeneralSettingsPane: View {
    private let languageStore = UserDefaultsAppLanguageStore()
    private let isTranslocated = Translocation.isTranslocated(bundleURL: Bundle.main.bundleURL)

    @State private var launchLanguage: AppLanguage
    @State private var selectedLanguage: AppLanguage
    @State private var loginState = Self.currentLoginState()
    @State private var loginFailure: String?

    init() {
        let initial = UserDefaultsAppLanguageStore().load()
        _launchLanguage = State(initialValue: initial)
        _selectedLanguage = State(initialValue: initial)
    }

    var body: some View {
        Form {
            if isTranslocated {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Running from a temporary location", systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.orange)
                        Text(
                            """
                            Quit, move Codex Reset Radar to Applications and open it from there. \
                            Launch at login is disabled until then, because it would point at a path that disappears.
                            """
                        )
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 2)
                }
            }

            Section {
                Toggle(
                    "Launch at login",
                    isOn: Binding(get: { loginState.isOn }, set: { setLaunchAtLogin($0) })
                )
                .disabled(isTranslocated)

                if let hint = loginState.approvalHint {
                    LabeledContent {
                        Button("Open Login Items") {
                            SMAppService.openSystemSettingsLoginItems()
                        }
                    } label: {
                        Text(hint)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }

                if let loginFailure {
                    Text(loginFailure)
                        .font(.callout)
                        .foregroundStyle(.red)
                }

                Picker("Language", selection: languageBinding) {
                    Text("System Language").tag(AppLanguage.system)
                    Divider()
                    ForEach(AppLanguage.bundled, id: \.self) { language in
                        Text(verbatim: language.nativeName ?? language.rawValue).tag(language)
                    }
                }

                if selectedLanguage != launchLanguage {
                    LabeledContent {
                        if Bundle.main.bundleURL.pathExtension == "app" {
                            Button("Relaunch Now", action: relaunchApp)
                        }
                    } label: {
                        Text("Restart required to apply the new language.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
        .onAppear(perform: refreshLoginState)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            refreshLoginState()
        }
    }

    private var languageBinding: Binding<AppLanguage> {
        Binding(
            get: { selectedLanguage },
            set: { chosen in
                selectedLanguage = chosen
                languageStore.save(chosen)
            }
        )
    }

    private static func currentLoginState() -> LoginItemToggleState {
        LoginItemToggleState(status: LoginItemStatus(SMAppService.mainApp.status))
    }

    private func refreshLoginState() {
        loginState = Self.currentLoginState()
        loginFailure = nil
    }

    private func setLaunchAtLogin(_ wanted: Bool) {
        do {
            if wanted {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginFailure = nil
        } catch {
            let reason = error.localizedDescription
            loginFailure =
                wanted
                ? String(localized: "Couldn't enable launch at login: \(reason)")
                : String(localized: "Couldn't disable launch at login: \(reason)")
        }
        loginState = Self.currentLoginState()
    }

    private func relaunchApp() {
        let bundleURL = Bundle.main.bundleURL
        guard bundleURL.pathExtension == "app" else { return }
        let pid = ProcessInfo.processInfo.processIdentifier
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c",
            "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; open \"$2\"",
            "--",
            String(pid),
            bundleURL.path,
        ]
        try? process.run()
        NSApplication.shared.terminate(nil)
    }
}

extension LoginItemStatus {
    init(_ status: SMAppService.Status) {
        switch status {
        case .enabled: self = .enabled
        case .requiresApproval: self = .requiresApproval
        case .notFound: self = .notFound
        case .notRegistered: self = .notRegistered
        @unknown default: self = .notRegistered
        }
    }
}

// MARK: - Notifications

private struct NotificationsSettingsPane: View {
    @EnvironmentObject private var model: RadarModel

    var body: some View {
        Form {
            if model.notificationAccess.isOff {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Notifications are off", systemImage: "bell.slash.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.orange)
                        Text("You won't hear when a reset is announced or lands.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Open Notification Settings") {
                            model.notificationAccess.openSettings()
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            Section("Notify me about") {
                Toggle("Announced", isOn: preferenceBinding(\.announced))
                Toggle("Reminder", isOn: preferenceBinding(\.reminder))
                Picker("Reminder lead time", selection: leadTimeBinding) {
                    ForEach(ReminderLeadTime.allCases, id: \.self) { lead in
                        Text("\(lead.rawValue) min").tag(lead)
                    }
                }
                .disabled(!model.notificationPreferences.reminder)
                Toggle("Landed", isOn: preferenceBinding(\.landed))
            }

            if !model.notificationAccess.isOff {
                Section {
                    LabeledContent("Sound and alert style") {
                        Button("Open Notification Settings") {
                            model.notificationAccess.openSettings()
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
        .onAppear { model.notificationAccess.check(reason: "notifications settings") }
    }

    private var leadTimeBinding: Binding<ReminderLeadTime> {
        Binding(
            get: { model.notificationPreferences.reminderLeadTime },
            set: { lead in
                var preferences = model.notificationPreferences
                preferences.reminderLeadTime = lead
                model.setNotificationPreferences(preferences)
            }
        )
    }

    private func preferenceBinding(_ kind: WritableKeyPath<NotificationPreferences, Bool>) -> Binding<Bool> {
        Binding(
            get: { model.notificationPreferences[keyPath: kind] },
            set: { wanted in
                var preferences = model.notificationPreferences
                preferences[keyPath: kind] = wanted
                model.setNotificationPreferences(preferences)
            }
        )
    }
}

// MARK: - Updates

private struct UpdatesSettingsPane: View {
    @EnvironmentObject private var updater: Updater

    var body: some View {
        Form {
            Section {
                Toggle(
                    "Check for updates automatically",
                    isOn: Binding(
                        get: { updater.automaticallyChecksForUpdates },
                        set: { updater.setAutomaticallyChecksForUpdates($0) }
                    )
                )
                .disabled(!updater.isAvailable)

                Toggle(
                    "Download and install updates automatically",
                    isOn: Binding(
                        get: { updater.automaticallyDownloadsUpdates },
                        set: { updater.setAutomaticallyDownloadsUpdates($0) }
                    )
                )
                .disabled(!updater.isAvailable || !updater.allowsAutomaticUpdates)
            }

            Section {
                HStack(spacing: 12) {
                    statusView
                    Spacer()
                    Button("Check for Updates…") {
                        updater.checkForUpdates()
                    }
                    .disabled(!updater.canCheckForUpdates || updater.checkState == .checking)
                }
            }
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
        .onAppear { updater.probeIfNeeded() }
    }

    @ViewBuilder
    private var statusView: some View {
        if !updater.isAvailable {
            Label("Updates are only available in the packaged app.", systemImage: "info.circle")
                .foregroundStyle(.secondary)
        } else {
            switch updater.checkState {
            case .idle, .checking:
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Checking for updates…")
                        .foregroundStyle(.secondary)
                }
            case .upToDate:
                Label("No updates available.", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            case .available(let version):
                Label("Version \(version) is available.", systemImage: "arrow.down.circle.fill")
                    .foregroundStyle(.tint)
            case .failed:
                Label("Couldn't check for updates.", systemImage: "exclamationmark.circle")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - About

private struct AboutSettingsPane: View {
    private var versionString: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "—"
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(nsImage: NSApplication.shared.applicationIconImage)
                        .resizable()
                        .frame(width: 48, height: 48)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: "Codex Reset Radar")
                            .font(.headline)
                        Text("Version \(versionString)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 4)
            }

            Section {
                LabeledContent("Developer") {
                    Text(verbatim: "Matteo Pelliccione")
                }
                LabeledContent("Contact") {
                    Link(destination: URL(string: "mailto:contact@mpellicc.dev")!) {
                        Text(verbatim: "contact@mpellicc.dev")
                    }
                }
                LabeledContent {
                    ExternalLink(destination: URL(string: "https://github.com/mpellicc/codex-reset-radar")!) {
                        Text("Repository")
                    }
                } label: {
                    Text(verbatim: "GitHub")
                }
                LabeledContent("Issues") {
                    ExternalLink(destination: URL(string: "https://github.com/mpellicc/codex-reset-radar/issues")!) {
                        Text("Report an Issue")
                    }
                }
            }

            Section {
                LabeledContent("Credits") {
                    ExternalLink(destination: URL(string: "https://codex-resets.com")!) {
                        Text("Data from codex-resets.com")
                    }
                }
                LabeledContent("License") {
                    ExternalLink(
                        destination: URL(string: "https://github.com/mpellicc/codex-reset-radar/blob/main/LICENSE")!
                    ) {
                        Text(verbatim: "MIT")
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// A web link with a trailing `↗` indicator so browser links stand apart from plain values and mailto links.
private struct ExternalLink<Label: View>: View {
    let destination: URL
    @ViewBuilder let label: () -> Label

    var body: some View {
        Link(destination: destination) {
            HStack(spacing: 3) {
                label()
                Image(systemName: "arrow.up.right")
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }
        }
    }
}
