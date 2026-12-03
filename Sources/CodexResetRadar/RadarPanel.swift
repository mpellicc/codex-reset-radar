import RadarCore
import SwiftUI

struct RadarPanel: View {
    @EnvironmentObject private var model: RadarModel
    let openSettings: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sweeps = 0
    @State private var codexWord = SecretWord("codex")
    @State private var keyMonitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Divider()
            NotificationsOffWarning(access: model.notificationAccess)
            announcement
            if let watch = model.forecast {
                WatchForecast(watch: watch)
            }
            Divider()
            history
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 320)
        // Report the content's exact height, so the panel window fits it instead of leaving blank strips.
        .fixedSize(horizontal: false, vertical: true)
        .tint(.signalBlue)
        // Once a button holds keyboard focus in the panel, AppKit controls take key presses
        // before `onKeyPress` would see them, so the panel's key events are watched directly.
        .onAppear(perform: watchForSecretWord)
        // The panel is hidden and shown again rather than rebuilt, so a half-typed word is
        // dropped when its window closes.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in
            codexWord.reset()
        }
    }

    /// Only the letters of the word are taken, so every other key reaches the focused control.
    private func watchForSecretWord() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window is MenuBarPanel,
                event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
                let letter = event.charactersIgnoringModifiers?.first, codexWord.isPart(of: letter)
            else { return event }
            if codexWord.type(letter) {
                ping()
            }
            return nil
        }
    }

    /// Easter egg: typing "codex" sweeps the radar once and plays a short system sound.
    /// Under Reduce Motion, the sound alone.
    private func ping() {
        NSSound(named: "Ping")?.play()
        if !reduceMotion {
            sweeps += 1
        }
    }

    /// When a 429 or 503 paused polling, until when; nil once the pause is over. Re-read on the minute tick.
    private var pausedUntil: Date? {
        model.retryNotBefore.flatMap { $0 > model.now ? $0 : nil }
    }

    private var header: some View {
        HStack(spacing: 6) {
            // The menu bar's radar symbol: the needle and outer ring turn once for each sweep.
            MenuBarLabel.radar
                .symbolEffect(.rotate.byLayer, options: .speed(1.4), value: sweeps)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("Codex Reset Radar").font(.headline)
            Spacer()
            Button {
                model.refresh(.manual)
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .disabled(model.isRefreshing || pausedUntil != nil)
            .help(pausedUntil.map { LocalizedStringKey("Checking paused until \(Format.clock($0))") } ?? "Check now")
        }
    }

    @ViewBuilder
    private var announcement: some View {
        if let reset = model.pending {
            VStack(alignment: .leading, spacing: 6) {
                Label("\(reset.typeLabel) announced", systemImage: "bell.badge.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tint)
                if let when = reset.scheduledFor {
                    Text(Format.when(when)).font(.title3.weight(.semibold))
                    Text(
                        when > model.now
                            ? String(localized: "in \(Format.spokenCountdown(to: when, from: model.now))")
                            : String(localized: "Scheduled time passed, waiting for it to land")
                    )
                    .foregroundStyle(.secondary)
                } else {
                    Text("Time not given yet").foregroundStyle(.secondary)
                }
                Text("“\(reset.text)”")
                    .italic()
                    .fixedSize(horizontal: false, vertical: true)
                if let url = reset.source.url {
                    Link("View post", destination: url).font(.callout)
                }
            }
        } else if model.status != nil {
            Label("No reset announced", systemImage: "moon.zzz")
                .foregroundStyle(.secondary)
        } else {
            Text(model.lastError == nil ? LocalizedStringKey("Checking…") : "Couldn't reach codex-resets.com")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var history: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let last = model.status?.latestReset {
                Text("Last reset \(Format.relative(last.announcedAt, to: model.now))")
            }
            if let avg = model.status?.stats.avgIntervalDays {
                Text("Every \(avg, specifier: "%.1f") days on average")
                    .foregroundStyle(.secondary)
            }
            if let checked = model.lastChecked {
                Text("Checked \(checked.formatted(date: .omitted, time: .shortened))")
                    .foregroundStyle(.secondary)
            }
            if model.lastError != nil, let updated = model.lastUpdated {
                Text("Last updated \(Format.relative(updated, to: model.now))")
                    .foregroundStyle(.secondary)
            }
            if let error = model.lastError {
                Text(error).foregroundStyle(.red)
            }
            Link("Data from codex-resets.com", destination: URL(string: "https://codex-resets.com")!)
                .font(.caption)
                .padding(.top, 2)
        }
        .font(.callout)
    }

    private var footer: some View {
        HStack {
            Button("Settings…") { openSettings() }
                .keyboardShortcut(",")
            Spacer()
            Button("Quit") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}

/// Matches a word typed one letter at a time, ignoring case. It remembers only how far into the word it is.
private struct SecretWord {
    private let letters: [Character]
    private var matched = 0

    init(_ word: String) {
        letters = Array(word.lowercased())
    }

    /// Whether `letter` is one this word can use, so any other key is left alone.
    func isPart(of letter: Character) -> Bool {
        letters.contains(Character(letter.lowercased()))
    }

    /// Takes the next letter; true when it completes the word.
    mutating func type(_ letter: Character) -> Bool {
        let letter = Character(letter.lowercased())
        if letter == letters[matched] {
            matched += 1
        } else {
            matched = letter == letters[0] ? 1 : 0
        }
        guard matched == letters.count else { return false }
        matched = 0
        return true
    }

    mutating func reset() {
        matched = 0
    }
}

extension Color {
    /// Brand accent, #267CFF.
    static let signalBlue = Color(red: 0x26 / 255, green: 0x7C / 255, blue: 0xFF / 255)
}

/// The source's AI guess that a reset may be coming. Deliberately quieter than an announcement:
/// secondary colour, its own icon, and a line saying it is a guess.
private struct WatchForecast: View {
    let watch: Watch

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Forecast", systemImage: "sparkles")
                .font(.subheadline.weight(.semibold))
            if let chance = watch.resetChancePercent {
                Text("\(watch.levelLabel), \(chance)% chance")
            } else {
                Text(watch.levelLabel)
            }
            Text(verbatim: watch.forecastWindow)
            Text("“\(watch.text)”")
                .italic()
                .fixedSize(horizontal: false, vertical: true)
            if let url = watch.source.url {
                Link("View source", destination: url).font(.callout)
            }
            Text("AI guess, not an announcement")
                .font(.caption)
        }
        .foregroundStyle(.secondary)
    }
}
