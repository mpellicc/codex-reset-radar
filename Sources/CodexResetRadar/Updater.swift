import Combine
import Foundation
import Sparkle

enum UpdateCheckState: Equatable {
    case idle
    case checking
    case upToDate
    case available(String)
    case failed
}

/// Sparkle's updater: checks the appcast once a day in the background, probes silently for the
/// Settings status line, and opens Sparkle's standard window when an update is actually available.
@MainActor
final class Updater: NSObject, ObservableObject, SPUUpdaterDelegate {
    @Published private(set) var canCheckForUpdates = false
    @Published private(set) var automaticallyChecksForUpdates = true
    @Published private(set) var automaticallyDownloadsUpdates = false
    @Published private(set) var allowsAutomaticUpdates = false
    @Published private(set) var checkState: UpdateCheckState = .idle

    private var controller: SPUStandardUpdaterController?
    private var cancellables: Set<AnyCancellable> = []
    private var presentWhenFound = false
    private var foundVersion: String?

    var isAvailable: Bool { controller != nil }

    override init() {
        super.init()
        // `swift run` has no Info.plist, so there is no feed or key and Sparkle would only show a startup error.
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
        let controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
        self.controller = controller

        let updater = controller.updater
        updater.publisher(for: \.canCheckForUpdates)
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.canCheckForUpdates = $0 }
            .store(in: &cancellables)
        updater.publisher(for: \.automaticallyChecksForUpdates)
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.automaticallyChecksForUpdates = $0 }
            .store(in: &cancellables)
        updater.publisher(for: \.automaticallyDownloadsUpdates)
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.automaticallyDownloadsUpdates = $0 }
            .store(in: &cancellables)
        updater.publisher(for: \.allowsAutomaticUpdates)
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.allowsAutomaticUpdates = $0 }
            .store(in: &cancellables)
    }

    func setAutomaticallyChecksForUpdates(_ enabled: Bool) {
        guard let updater = controller?.updater, updater.automaticallyChecksForUpdates != enabled else { return }
        updater.automaticallyChecksForUpdates = enabled
        if !enabled && updater.automaticallyDownloadsUpdates {
            updater.automaticallyDownloadsUpdates = false
        }
    }

    func setAutomaticallyDownloadsUpdates(_ enabled: Bool) {
        guard let updater = controller?.updater, updater.automaticallyDownloadsUpdates != enabled else { return }
        updater.automaticallyDownloadsUpdates = enabled
    }

    /// Probes the feed once without opening a modal alert, so the Settings pane can show status inline.
    func probeIfNeeded() {
        guard checkState == .idle,
            let updater = controller?.updater,
            !updater.sessionInProgress
        else { return }
        presentWhenFound = false
        foundVersion = nil
        checkState = .checking
        updater.checkForUpdateInformation()
    }

    /// Checks for updates: shows inline status when already up to date, or opens Sparkle's update
    /// window when a newer version is available.
    func checkForUpdates() {
        guard let controller else { return }
        if case .available = checkState {
            controller.checkForUpdates(nil)
            return
        }
        if controller.updater.sessionInProgress {
            controller.checkForUpdates(nil)
            return
        }
        presentWhenFound = true
        foundVersion = nil
        checkState = .checking
        controller.updater.checkForUpdateInformation()
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        foundVersion = item.displayVersionString
        checkState = .available(item.displayVersionString)
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) {
        foundVersion = nil
        checkState = .upToDate
    }

    func updater(
        _ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?
    ) {
        let shouldPresent = presentWhenFound
        presentWhenFound = false
        if let error {
            let nsError = error as NSError
            if nsError.domain == SUSparkleErrorDomain,
                nsError.code == Int(SUError.noUpdateError.rawValue)
            {
                checkState = .upToDate
            } else if nsError.domain == SUSparkleErrorDomain,
                nsError.code == Int(SUError.installationCanceledError.rawValue)
            {
                // Keep the current availability state when the user dismisses the install window.
            } else {
                checkState = .failed
            }
            return
        }
        if updateCheck == .updateInformation, shouldPresent, foundVersion != nil {
            DispatchQueue.main.async { [weak self] in
                self?.controller?.checkForUpdates(nil)
            }
        }
    }
}
