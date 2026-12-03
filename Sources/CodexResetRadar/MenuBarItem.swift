import AppKit
import Combine
import RadarCore
import SwiftUI

/// The menu bar item and the panel it opens.
///
/// Renders strictly through `NSStatusBarButton`'s native template `image` and `title` (never a hosted
/// subview), so macOS dims the item on unfocused displays and keeps crisp stroke weight across all
/// monitors, while stepping template frames during event animations (ADR 0004, #106).
@MainActor
final class MenuBarItem: NSObject {
    private enum TransientAnimation {
        case sweep(startedAt: TimeInterval)
        case bounce(startedAt: TimeInterval)
    }

    private let model: RadarModel
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let panel: MenuBarPanel
    private var cancellable: AnyCancellable?
    private var accessibilityObserver: NSObjectProtocol?
    private var updateScheduled = false

    private var wasRefreshing = false
    private var lastSeenLatestID: String?
    private var transient: TransientAnimation?
    private var transientTimer: Timer?

    private var imminentStep = 0
    private var imminentTimer: Timer?

    private var hourglassCycleStart: TimeInterval?
    private var hourglassTimer: Timer?
    private var hourglassAngle: Double = 0

    init(model: RadarModel, openSettings: @escaping @MainActor () -> Void) {
        self.model = model
        var closePanel: (() -> Void)?
        panel = MenuBarPanel(
            content: RadarPanel(openSettings: {
                closePanel?()
                openSettings()
            })
            .environmentObject(model))
        closePanel = { [weak panel] in panel?.close() }
        super.init()

        guard let button = item.button else { return }
        let fontSize = NSFont.menuBarFont(ofSize: 0).pointSize
        button.font = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .regular)
        button.imageHugsTitle = true
        button.target = self
        button.action = #selector(toggle)
        // Open on press, as menus do, not on release.
        button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        panel.onClose = { [weak self] in self?.item.button?.highlight(false) }

        cancellable = model.objectWillChange.sink { [weak self] _ in
            self?.scheduleUpdate()
        }
        accessibilityObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.update() }
        }

        lastSeenLatestID = model.status?.latestReset?.id
        wasRefreshing = model.isRefreshing
        update()
    }

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func scheduleUpdate() {
        guard !updateScheduled else { return }
        updateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            updateScheduled = false
            update()
        }
    }

    private func update() {
        let currentLatestID = model.status?.latestReset?.id
        let landed = MenuBarAnimation.didLand(previousID: lastSeenLatestID, currentID: currentLatestID)
        if currentLatestID != nil {
            lastSeenLatestID = currentLatestID
        }

        let startedRefresh = model.isRefreshing && !wasRefreshing
        wasRefreshing = model.isRefreshing

        if reduceMotion || model.isOffline {
            stopTransient()
        } else if landed {
            startTransient(.bounce(startedAt: ProcessInfo.processInfo.systemUptime))
        } else if startedRefresh, transient == nil {
            startTransient(.sweep(startedAt: ProcessInfo.processInfo.systemUptime))
        }

        let phase = MenuBarPhase(
            pending: model.pending, now: model.now, leadTime: model.notificationPreferences.reminderLeadTime)
        syncContinuousTimers(for: phase)
        render(phase: phase)
    }

    // MARK: - Animations

    private func startTransient(_ animation: TransientAnimation) {
        transient = animation
        guard transientTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.stepTransient() }
        }
        transientTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stopTransient() {
        transientTimer?.invalidate()
        transientTimer = nil
        transient = nil
    }

    private func stepTransient() {
        guard let transient else {
            stopTransient()
            return
        }
        if reduceMotion || model.isOffline {
            stopTransient()
            update()
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        switch transient {
        case .sweep(let startedAt) where now - startedAt >= MenuBarAnimation.sweepDuration:
            stopTransient()
        case .bounce(let startedAt) where now - startedAt >= MenuBarAnimation.bounceDuration:
            stopTransient()
        default:
            break
        }
        let phase = MenuBarPhase(
            pending: model.pending, now: model.now, leadTime: model.notificationPreferences.reminderLeadTime)
        render(phase: phase)
    }

    private func syncContinuousTimers(for phase: MenuBarPhase) {
        let shouldPulseImminent = phase == .imminent && !model.isOffline && !reduceMotion
        if shouldPulseImminent {
            if imminentTimer == nil {
                imminentStep = 0
                let timer = Timer(timeInterval: MenuBarAnimation.imminentStepDuration, repeats: true) {
                    [weak self] _ in
                    Task { @MainActor in self?.stepImminent() }
                }
                imminentTimer = timer
                RunLoop.main.add(timer, forMode: .common)
            }
        } else if imminentTimer != nil {
            imminentTimer?.invalidate()
            imminentTimer = nil
            imminentStep = 0
        }

        let shouldTurnHourglass = phase == .pastDue && !reduceMotion
        if shouldTurnHourglass {
            if hourglassCycleStart == nil {
                hourglassCycleStart = ProcessInfo.processInfo.systemUptime
                hourglassAngle = 0
                scheduleHourglassTick()
            }
        } else if hourglassCycleStart != nil {
            hourglassTimer?.invalidate()
            hourglassTimer = nil
            hourglassCycleStart = nil
            hourglassAngle = 0
        }
    }

    private func stepImminent() {
        imminentStep = (imminentStep + 1) % 4
        guard transient == nil else { return }
        let phase = MenuBarPhase(
            pending: model.pending, now: model.now, leadTime: model.notificationPreferences.reminderLeadTime)
        render(phase: phase)
    }

    private func scheduleHourglassTick() {
        hourglassTimer?.invalidate()
        guard let start = hourglassCycleStart else { return }
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        let cycle = MenuBarAnimation.hourglassRestDuration + MenuBarAnimation.hourglassTurnDuration
        let local = elapsed.truncatingRemainder(dividingBy: cycle)
        // Sleep through the rest phase and only tick at 30 fps during the 0.5 s turn.
        let delay =
            local < MenuBarAnimation.hourglassRestDuration
            ? (MenuBarAnimation.hourglassRestDuration - local)
            : (1.0 / 30.0)
        let timer = Timer(timeInterval: max(delay, 1.0 / 60.0), repeats: false) { [weak self] _ in
            Task { @MainActor in self?.stepHourglass() }
        }
        hourglassTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func stepHourglass() {
        guard let start = hourglassCycleStart, !reduceMotion else {
            hourglassTimer?.invalidate()
            hourglassTimer = nil
            hourglassCycleStart = nil
            hourglassAngle = 0
            return
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        hourglassAngle = MenuBarAnimation.hourglassAngle(elapsed: elapsed)
        let phase = MenuBarPhase(
            pending: model.pending, now: model.now, leadTime: model.notificationPreferences.reminderLeadTime)
        render(phase: phase)
        if phase == .pastDue && !reduceMotion {
            scheduleHourglassTick()
        }
    }

    // MARK: - Rendering

    private func render(phase: MenuBarPhase) {
        guard let button = item.button else { return }

        let leading = currentLeadingIcon(for: phase)
        switch phase {
        case .quiet:
            button.title = ""
            button.imagePosition = .imageOnly
            button.image = leading
        case .counting, .imminent:
            if let when = model.pending?.scheduledFor {
                button.title = Format.countdown(to: when, from: model.now)
                button.imagePosition = .imageLeading
                button.image = leading
            } else {
                button.title = ""
                button.imagePosition = .imageOnly
                button.image = leading
            }
        case .pastDue:
            if reduceMotion {
                button.title = String(localized: "Now")
                button.imagePosition = .imageLeading
                button.image = leading
            } else {
                button.title = ""
                button.imagePosition = .imageOnly
                button.image = MenuBarIcons.combinedWithHourglass(leading: leading, hourglassAngle: hourglassAngle)
            }
        }

        button.setAccessibilityLabel(
            VoiceOverLabel.menuBar(
                loaded: model.status != nil, pending: model.pending, isOffline: model.isOffline, now: model.now))
    }

    private func currentLeadingIcon(for phase: MenuBarPhase) -> NSImage {
        if model.isOffline {
            return MenuBarIcons.offline
        }
        if let transient {
            let now = ProcessInfo.processInfo.systemUptime
            switch transient {
            case .sweep(let startedAt):
                let progress = (now - startedAt) / MenuBarAnimation.sweepDuration
                return MenuBarIcons.radar(sweepAngle: MenuBarAnimation.sweepAngle(progress: progress))
            case .bounce(let startedAt):
                let progress = (now - startedAt) / MenuBarAnimation.bounceDuration
                return MenuBarIcons.radar(scale: MenuBarAnimation.bounceScale(progress: progress))
            }
        }
        if phase == .imminent && !reduceMotion {
            return MenuBarIcons.radar(opacities: MenuBarAnimation.imminentOpacities(step: imminentStep))
        }
        return MenuBarIcons.staticRadar
    }

    // MARK: - Panel

    @objc private func toggle() {
        if panel.isVisible {
            panel.close()
            return
        }
        guard let anchor = clickedItemFrame() else { return }
        item.button?.highlight(true)
        panel.show(below: anchor)
    }

    /// The button's frame on screen. With more than one display, each menu bar shows its own copy of
    /// the item in its own window, so the panel opens under the copy under the mouse.
    private func clickedItemFrame() -> NSRect? {
        guard let button = item.button, let window = button.window else { return nil }
        let mouse = NSEvent.mouseLocation
        let clicked = NSApp.windows.first { $0.className == "NSStatusBarWindow" && $0.frame.contains(mouse) }
        return button.convert(button.bounds, to: nil)
            .offsetBy(dx: (clicked ?? window).frame.minX, dy: (clicked ?? window).frame.minY)
    }
}

/// Shared radar symbol for SwiftUI views inside the panel header.
enum MenuBarLabel {
    // The custom symbol is compiled into the built .app only; `swift run` falls back to an SF Symbol.
    static let radar: Image =
        NSImage(symbolName: "RadarMenuBar", bundle: .main, variableValue: 1) != nil
        ? Image("RadarMenuBar") : Image(systemName: "dot.radiowaves.left.and.right")
}

/// Resolution-independent template `NSImage`s for `NSStatusBarButton`.
///
/// Every returned image has `isTemplate = true` and draws pure black-with-alpha masks, so AppKit
/// applies active/inactive menu bar vibrancy and dimming per display on multi-monitor setups.
@MainActor
private enum MenuBarIcons {
    private static let canvasSize = NSSize(width: 18, height: 19)
    private static let symbolConfig = NSImage.SymbolConfiguration(
        pointSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)

    static let staticRadar: NSImage = radar()

    static let offline: NSImage = {
        let image =
            NSImage(
                systemSymbolName: "antenna.radiowaves.left.and.right.slash",
                accessibilityDescription: nil)?.withSymbolConfiguration(symbolConfig)
            ?? radar()
        image.isTemplate = true
        return image
    }()

    private static let hourglass: NSImage = {
        let image =
            NSImage(systemSymbolName: "hourglass", accessibilityDescription: nil)?
            .withSymbolConfiguration(symbolConfig)
            ?? NSImage(size: NSSize(width: 13, height: 16))
        image.isTemplate = true
        return image
    }()

    /// Draws the radar matching the geometry of `scripts/menu-bar-symbol.py` (Regular weight).
    static func radar(
        sweepAngle: Double = 0,
        scale: Double = 1,
        opacities: MenuBarAnimation.RingOpacities = .full
    ) -> NSImage {
        let image = NSImage(size: canvasSize, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let u: CGFloat = 14.2 / 31.0
            let halfGap: CGFloat = acos((256.0 + 196.0 - 37.21) / (2.0 * 16.0 * 14.0))
            let theta = CGFloat((.pi / 4.0) - sweepAngle)

            ctx.saveGState()
            ctx.translateBy(x: 9.0, y: 9.5)
            ctx.scaleBy(x: CGFloat(scale), y: CGFloat(scale))

            ctx.setFillColor(NSColor.black.withAlphaComponent(opacities.dot).cgColor)
            ctx.fillEllipse(in: CGRect(x: -3.5 * u, y: -3.5 * u, width: 7.0 * u, height: 7.0 * u))

            ctx.setStrokeColor(NSColor.black.withAlphaComponent(opacities.inner).cgColor)
            ctx.setLineWidth(3.0 * u)
            ctx.strokeEllipse(in: CGRect(x: -8.0 * u, y: -8.0 * u, width: 16.0 * u, height: 16.0 * u))

            ctx.setStrokeColor(NSColor.black.withAlphaComponent(opacities.outer).cgColor)
            ctx.setLineWidth(3.0 * u)
            ctx.setLineCap(.butt)
            ctx.addArc(
                center: .zero, radius: 14.0 * u,
                startAngle: theta + halfGap, endAngle: theta - halfGap + 2.0 * .pi,
                clockwise: false)
            ctx.strokePath()

            ctx.saveGState()
            ctx.rotate(by: theta)
            ctx.setFillColor(NSColor.black.withAlphaComponent(opacities.needle).cgColor)
            let needle = CGMutablePath()
            needle.addRect(CGRect(x: 0, y: -1.1 * u, width: 16.0 * u, height: 2.2 * u))
            needle.addEllipse(in: CGRect(x: 16.0 * u - 3.5 * u, y: -3.5 * u, width: 7.0 * u, height: 7.0 * u))
            ctx.addPath(needle)
            ctx.fillPath(using: .winding)
            ctx.restoreGState()

            ctx.restoreGState()
            return true
        }
        image.isTemplate = true
        return image
    }

    static func combinedWithHourglass(leading: NSImage, hourglassAngle: Double) -> NSImage {
        let gap: CGFloat = 3
        let hgSize = hourglass.size
        let total = NSSize(
            width: leading.size.width + gap + hgSize.width,
            height: max(leading.size.height, hgSize.height))
        let image = NSImage(size: total, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            leading.draw(
                in: NSRect(
                    x: 0, y: (total.height - leading.size.height) / 2,
                    width: leading.size.width, height: leading.size.height))

            ctx.saveGState()
            ctx.translateBy(x: leading.size.width + gap + hgSize.width / 2, y: total.height / 2)
            ctx.rotate(by: CGFloat(-hourglassAngle))
            hourglass.draw(
                in: NSRect(x: -hgSize.width / 2, y: -hgSize.height / 2, width: hgSize.width, height: hgSize.height))
            ctx.restoreGState()
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// The panel under the menu bar item. It floats without activating the app, so the app the user is
/// working in keeps its focus, and closes on Escape or a click anywhere else.
@MainActor
final class MenuBarPanel: NSPanel {
    var onClose: (() -> Void)?
    private var outsideClicks: Any?
    private var anchor: NSRect = .zero

    init(content: some View) {
        super.init(
            contentRect: .zero, styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered, defer: true)
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            standardWindowButton(kind)?.isHidden = true
        }
        isMovable = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .statusBar
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
        animationBehavior = .utilityWindow

        let background = NSVisualEffectView()
        background.material = .menu
        background.blendingMode = .behindWindow
        background.state = .active
        let host = NSHostingView(rootView: content)
        // The title bar is hidden, so its safe area must not add a blank strip above the content.
        host.safeAreaRegions = []
        // The window takes the content's exact size, and follows it when the content grows or shrinks.
        host.sizingOptions = [.minSize, .intrinsicContentSize, .maxSize]
        host.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            host.topAnchor.constraint(equalTo: background.topAnchor),
            host.bottomAnchor.constraint(equalTo: background.bottomAnchor),
        ])
        contentView = background

        // Keep the top edge under the menu bar item when the content changes height.
        NotificationCenter.default.addObserver(
            self, selector: #selector(keepAnchored), name: NSWindow.didResizeNotification, object: self)
    }

    override var canBecomeKey: Bool { true }

    func show(below anchor: NSRect) {
        self.anchor = anchor
        keepAnchored()
        makeKeyAndOrderFront(nil)
        // Opening should not highlight the first link or restore a previously focused control.
        // Tab navigation can still move focus into the controls deliberately.
        makeFirstResponder(nil)
        outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self] _ in
            Task { @MainActor in self?.close() }
        }
    }

    override func close() {
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
        super.close()
        onClose?()
    }

    override func resignKey() {
        super.resignKey()
        if isVisible { close() }
    }

    override func cancelOperation(_ sender: Any?) {
        close()
    }

    /// Puts the panel's top-left corner just under the menu bar, below the item, kept inside the screen.
    @objc private func keepAnchored() {
        guard anchor != .zero else { return }
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
        var origin = NSPoint(x: anchor.minX, y: anchor.minY - frame.height - Self.gap)
        if let visible = screen?.visibleFrame {
            origin.x = min(max(origin.x, visible.minX + Self.gap), visible.maxX - frame.width - Self.gap)
            origin.y = min(anchor.minY, visible.maxY) - frame.height - Self.gap
        }
        if frame.origin != origin { setFrameOrigin(origin) }
    }

    private static let gap: CGFloat = 4
}
