import AppIntents
import AppKit
import SwiftUI

@main
struct CodexResetRadarApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate

    // The menu bar item is an NSStatusItem (see MenuBarItem) and SettingsWindowController manages
    // the Settings window directly so it activates cleanly under LSUIElement.
    var body: some Scene {
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appSettings) {
                    Button("Settings…") { appDelegate.openSettings() }
                        .keyboardShortcut(",")
                }
            }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = RadarModel()
    private let updater = Updater()
    private lazy var settingsWindow = SettingsWindowController(model: model, updater: updater)
    private var menuBarItem: MenuBarItem?

    override init() {
        super.init()
        // The Shortcuts action reads the same model the panel shows (NextResetIntent).
        let model = self.model
        AppDependencyManager.shared.add(dependency: model)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBarItem = MenuBarItem(model: model) { [weak self] in
            self?.openSettings()
        }
    }

    func openSettings() {
        settingsWindow.open()
    }
}
