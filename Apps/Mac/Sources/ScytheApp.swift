import AppKit
import OSLog
import ScytheCore

/// An AppKit entry point rather than a SwiftUI `App`.
///
/// Everything with a window is now owned directly — the status item, its popover,
/// the quick-entry panel, the settings window — because each needed behaviour
/// SwiftUI scenes do not offer: a menu bar button that acts on one click, and
/// windows that can be opened programmatically from a global hotkey. A SwiftUI
/// `App` would contribute only a scene that is never used.
@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // NSApplication holds its delegate weakly.
        withExtendedLifetime(delegate) {
            app.run()
        }
    }

    let tracker = AppDelegate.makeTracker()
    let hotKeyPreference = HotKeyPreference()
    let statusItemStyle = StatusItemStylePreference()
    let uiScale = UIScalePreference()
    let loginItem = LoginItemPreference()
    let dock = DockPreference()
    let entryDateFormat = EntryDateFormatPreference()

    /// A demo instance runs beside the real one, on the documentation account —
    /// so a real screenshot can show the status item and its panel without
    /// touching anyone's timesheet. `SCYTHE_DEMO=1` in the environment selects
    /// it; debug builds only.
    static var isDemo: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["SCYTHE_DEMO"] == "1"
        #else
        false
        #endif
    }

    /// Demo shares the app's bundle id, so keep its filter out of the real preferences.
    private static var demoDefaults: UserDefaults {
        let suite = "com.mxttbennett.scythe.demo"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private static func makeTracker() -> TimeTracker {
        #if DEBUG
        if isDemo {
            let scratch = URL.temporaryDirectory.appending(path: "scythe-demo-\(UUID().uuidString)")
            return TimeTracker(
                client: HarvestClient(
                    credentials: .init(accountID: "0", token: "demo"),
                    transport: DemoAccount()
                ),
                keychain: KeychainStore(service: "com.mxttbennett.scythe.demo-\(UUID().uuidString)"),
                snapshots: SnapshotStore(fileURL: scratch.appending(path: "snapshot.json")),
                queue: MutationQueue(fileURL: scratch.appending(path: "queue.json"))
            )
        }
        #endif
        return TimeTracker()
    }

    private static let log = Logger(subsystem: "com.mxttbennett.scythe", category: "hotkey")
    private static let presenceLog = Logger(subsystem: "com.mxttbennett.scythe", category: "presence")

    private var statusItem: StatusItemController?
    private var dockBadge: DockBadgeController?
    private var hotKey: GlobalHotKey?
    private var presence: PresenceMonitor?
    private var isBackgroundBadgeOnly = false
    private var didStartInteractiveMode = false
    /// Absences waiting their turn to be asked about, oldest first.
    private var absences: [Absence] = []

    private lazy var quickEntry = QuickEntryController(
        tracker: tracker,
        uiScale: uiScale,
        openSettings: { [weak self] in self?.showSettings() }
    )
    private lazy var absencePrompt = AbsencePromptController(tracker: tracker, uiScale: uiScale)
    private lazy var historyModel: HistoryModel = {
        #if DEBUG
        if Self.isDemo {
            return HistoryModel(tracker: tracker, store: nil, fetcher: DemoHistory.fetcher, userID: 1)
        }
        #endif
        return HistoryModel(tracker: tracker)
    }()
    lazy var desktopState = Self.isDemo
        ? DesktopState(store: nil, defaults: Self.demoDefaults)
        : DesktopState()
    lazy var desktop = DesktopWindowController(
        tracker: tracker,
        history: historyModel,
        state: desktopState,
        dock: dock,
        dateFormat: entryDateFormat
    )
    private lazy var settings = SettingsWindowController(
        tracker: tracker,
        hotKeys: hotKeyPreference,
        statusItemStyle: statusItemStyle,
        loginItem: loginItem,
        dock: dock
    )

    /// True when the app was launched only to host a unit test bundle.
    private var isHostingTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || ProcessInfo.processInfo.environment["XCTestBundlePath"] != nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Tests link against this app, so launching it must not claim a menu bar
        // slot, register a global hotkey or reach for the Keychain.
        guard !isHostingTests else { return }

        installMainMenu()

        dock.onChange = { [weak self, weak dock] in
            dock?.apply()
            guard let self, self.isBackgroundBadgeOnly else { return }
            guard self.dock.keepBadgeUpdatedInBackground,
                  self.dock.showInDock,
                  self.dock.showElapsedBadge else {
                self.startInteractiveMode()
                return
            }
        }
        dock.apply()

        tracker.powerState = { PowerSource.current() }

        if !Self.isDemo,
           dock.keepBadgeUpdatedInBackground,
           dock.showInDock,
           dock.showElapsedBadge {
            isBackgroundBadgeOnly = true
            dockBadge = DockBadgeController(tracker: tracker, preference: dock)
            Task { await tracker.bootstrapBadgeOnly() }
            return
        }

        startInteractiveMode()
    }

    private func startInteractiveMode() {
        guard !didStartInteractiveMode else { return }
        didStartInteractiveMode = true
        isBackgroundBadgeOnly = false

        statusItem = StatusItemController(
            tracker: tracker,
            history: historyModel,
            style: statusItemStyle,
            uiScale: uiScale,
            openSettings: { [weak self] in self?.showSettings() },
            openDesktop: { [weak self] in self?.showDesktop() }
        )
        dockBadge = dockBadge ?? DockBadgeController(tracker: tracker, preference: dock)

        if Self.isDemo {
            // The demo account needs no keychain, so sync directly — and open the
            // panel from inside, because a capture must never click anything: a
            // synthetic click is exactly what the dismissal watchers listen for.
            Task {
                await tracker.sync()
                await statusItem?.showPanelForDemo()
            }
            #if DEBUG
            let environment = ProcessInfo.processInfo.environment
            if environment["SCYTHE_DEMO_WINDOW"] == "1" {
                switch environment["SCYTHE_DEMO_SECTION"] {
                case "analytics": desktopState.section = .analytics
                case "timesheet": desktopState.section = .timesheet
                default: break
                }
                showDesktop()
            }
            #endif
            // No hotkey and no presence monitoring: the demo exists to be
            // photographed, not to compete with the real instance beside it.
            return
        }

        Task {
            await tracker.bootstrap()
            // Nothing in the menu bar is usable without a token, and the popover is
            // easy to miss on a first launch, so ask for one straight away.
            if tracker.connection == .needsCredentials {
                showSettings()
            }
        }

        hotKeyPreference.onChange = { [weak self] shortcut in
            self?.registerHotKey(shortcut)
        }
        registerHotKey(hotKeyPreference.shortcut)

        absencePrompt.onFinished = { [weak self] in self?.askAboutNextAbsence() }

        let presence = PresenceMonitor()
        presence.onAbsence = { [weak self] absence in self?.offerToTrim(absence) }
        presence.start()
        self.presence = presence
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        startInteractiveMode()
        showDesktop()
        return false
    }

    @objc func showSettings() {
        startInteractiveMode()
        settings.show()
    }

    @objc func showDesktop() {
        startInteractiveMode()
        desktop.show()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard dock.keepBadgeUpdatedInBackground,
              dock.showInDock,
              dock.showElapsedBadge else { return .terminateNow }
        enterBackgroundBadgeMode()
        return .terminateCancel
    }

    private func enterBackgroundBadgeMode() {
        isBackgroundBadgeOnly = true
        didStartInteractiveMode = false
        presence?.stop()
        presence = nil
        hotKey = nil
        statusItem = nil
        for window in NSApp.windows where window.isVisible {
            window.orderOut(nil)
        }
        dock.isDesktopWindowOpen = false
        dock.apply()
        dockBadge = dockBadge ?? DockBadgeController(tracker: tracker, preference: dock)
        NSApp.hide(nil)
        Task { await tracker.bootstrapBadgeOnly() }
    }

    /// An absence is only worth raising if a timer of ours ran through it.
    ///
    /// `trimmedHours(for:)` is nil when nobody was at this Mac at any point while
    /// that timer ran — a timer started on the web or a phone — and this machine
    /// has nothing to say about work it never saw.
    private func offerToTrim(_ absence: Absence) {
        // Queued, not substituted. Each absence describes a different stretch, and
        // answering only the most recent one silently bills every stretch before it:
        // a trim keeps everything earlier than where it starts.
        absences.append(absence)
        askAboutNextAbsence()
    }

    private func askAboutNextAbsence() {
        guard absencePrompt.pending == nil else { return }
        while !absences.isEmpty {
            let absence = absences.removeFirst()
            guard let running = tracker.runningEntry,
                  absence.trimmedHours(for: running) != nil
            else {
                Self.presenceLog.info("absence ignored: no timer of ours was running through it")
                continue
            }
            absencePrompt.present(absence, for: running)
            return
        }
    }

    private func registerHotKey(_ shortcut: HotKeyShortcut) {
        // Release the old registration first: Carbon refuses a combination that is
        // still held, including the one being replaced.
        hotKey = nil
        // The Carbon callback is not isolated, so hop back to the main actor.
        hotKey = GlobalHotKey(keyCode: shortcut.keyCode, modifiers: shortcut.carbonModifiers) { [weak self] in
            Task { @MainActor in self?.quickEntry.toggle() }
        }
        let registered = hotKey != nil
        hotKeyPreference.isRegistered = registered
        // Carbon reports a taken combination by failing silently; Settings shows this,
        // but the log is the only trace when nobody is looking at Settings.
        Self.log.info(
            "quick entry hotkey \(shortcut.display, privacy: .public) registered: \(registered, privacy: .public)"
        )
    }
}
