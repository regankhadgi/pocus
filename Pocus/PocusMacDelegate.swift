#if os(macOS)
import AppKit
import CloudKit
import Combine
import OSLog
import SwiftUI
import UserNotifications

@MainActor
final class PocusMacDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    static let windowID = "pocus"

    let controller = TimerController()
    let macFocus = MacFocus()
    lazy var wifiSync = WiFiSyncServer(controller: controller)
    var openDashboard: (() -> Void)?

    private let notifications = PhaseNotifications()
    private var statusItem: NSStatusItem?
    private var snapshot = TimerSnapshot()
    private var displayTicks: AnyCancellable?
    private var dataObservation: AnyCancellable?
    private var accountObservation: AnyCancellable?
    private var focusObservation: AnyCancellable?
    private var monitorTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        notifications.configure(delegate: self) { [weak self] in self?.showDashboard() }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.imagePosition = .imageLeft
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        item.button?.target = self
        item.button?.action = #selector(showDashboard)
        statusItem = item

        dataObservation = controller.$data
            .map(\.snapshot)
            .removeDuplicates()
            .sink { [weak self] snapshot in self?.update(snapshot) }
        accountObservation = NotificationCenter.default.publisher(for: .CKAccountChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.controller.accountChanged() }
        focusObservation = controller.$data.map(\.snapshot.timer).removeDuplicates()
            .combineLatest(controller.$connection)
            .sink { [weak self] timer, connection in
                if connection == .connected { self?.macFocus.update(timer: timer, at: .now) }
            }
        monitorTask = Task { [controller] in await controller.monitor() }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Task { [controller] in await controller.refresh() }
        notifications.refresh()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let cleanup = macFocus.prepareToQuit() else { return .terminateNow }
        Task {
            await cleanup.value
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        wifiSync.stop()
        notifications.stop()
        monitorTask?.cancel()
    }

    @objc private func showDashboard() {
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue == Self.windowID }),
           window.isVisible || window.isMiniaturized {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            openDashboard?()
        }

        if !NSApp.isActive {
            // Reopen the running app through Launch Services to bring it forward from the menu bar.
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL,
                                               configuration: NSWorkspace.OpenConfiguration())
        }
    }

    private func update(_ snapshot: TimerSnapshot) {
        self.snapshot = snapshot
        let timer = snapshot.timer
        let symbol: String = switch timer.stage {
        case .ready: "timer"
        case .running: timer.phase == .focus ? "timer" : "cup.and.saucer"
        case .paused: "pause.circle"
        }
        statusItem?.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        updateCountdown()

        if let deadline = timer.deadline, deadline > .now, displayTicks == nil {
            displayTicks = Timer.publish(every: 0.25, tolerance: 0.05, on: .main, in: .common)
                .autoconnect()
                .sink { [weak self] _ in self?.updateCountdown() }
        }
        notifications.update(for: timer)
    }

    private func updateCountdown() {
        let timer = snapshot.timer
        guard let button = statusItem?.button else { return }
        let now = Date.now
        let remaining = min(timer.remaining(at: now, using: snapshot.settings),
                            timer.total(using: snapshot.settings))
        let seconds = Int(ceil(remaining))
        let title = timer.isReady ? "" : countdownText(seconds: seconds)
        if button.title != title { button.title = title }

        let description: String = switch timer.stage {
        case .ready: "\(timer.phase.title) ready"
        case .running: "\(timer.phase.title): \(spokenTime(seconds)) remaining"
        case .paused: "\(timer.phase.title) paused, \(spokenTime(seconds)) remaining"
        }
        button.toolTip = "Pocus · \(description)"
        button.setAccessibilityLabel("Pocus, \(description)")
        if timer.deadline.map({ $0 <= now }) ?? true {
            displayTicks = nil
            if timer.deadline != nil { macFocus.update(timer: timer, at: now) }
        }
    }

    private func spokenTime(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .wide))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            await showDashboard()
        }
    }
}

@MainActor
private final class PhaseNotifications {
    private struct Alert: Equatable {
        let sessionID: UUID
        let phase: TimerPhase
        let deadline: Date

        var title: String { phase == .focus ? "Focus complete" : "Break complete" }
        var message: String {
            phase == .focus
                ? "Time to relax. Start a break when you’re ready."
                : "Ready to start focusing again?"
        }
    }

    private let usePopup = Bundle.main.object(forInfoDictionaryKey: "PocusUseInAppPhaseAlerts") as? Bool == true
    private let identifier = "pocus.phase-complete"
    private let logger = Logger(subsystem: "Pocus", category: "Phase notifications")
    private var desired: Alert?
    private var scheduled: Alert?
    private var updateTask: Task<Void, Never>?
    private var popupTask: Task<Void, Never>?
    private var dismissalTask: Task<Void, Never>?
    private var popup: NSPanel?
    private var openDashboard: (() -> Void)?

    func configure(delegate: any UNUserNotificationCenterDelegate, openDashboard: @escaping () -> Void) {
        self.openDashboard = openDashboard
        if !usePopup {
            UNUserNotificationCenter.current().delegate = delegate
            clearPending()
        }
    }

    func update(for timer: TimerState) {
        let alert = timer.deadline.flatMap { deadline in
            timer.sessionID.map { Alert(sessionID: $0, phase: timer.phase, deadline: deadline) }
        }
        guard alert != desired else { return }
        desired = alert
        refresh()
    }

    func stop() {
        clearPending()
        dismissPopup()
    }

    func refresh() {
        guard updateTask == nil, desired != scheduled else { return }
        updateTask = Task {
            defer { updateTask = nil }
            var candidate: Alert?
            repeat {
                candidate = desired
                if let scheduled, scheduled != candidate {
                    // Give the system time to deliver an alert that is already due.
                    if scheduled.deadline > .now { clearPending() }
                    self.scheduled = nil
                }
                if let candidate, candidate != scheduled { await schedule(candidate) }
            } while candidate != desired
        }
    }

    private func schedule(_ alert: Alert) async {
        guard alert.deadline > .now else { return }
        if usePopup {
            popupTask = Task {
                do {
                    try await Task.sleep(for: .seconds(max(0, alert.deadline.timeIntervalSinceNow)))
                } catch {
                    return
                }
                showPopup(for: alert)
            }
            scheduled = alert
            return
        }
        let center = UNUserNotificationCenter.current()
        let authorization = await center.notificationSettings().authorizationStatus
        guard alert == desired else { return }
        do {
            switch authorization {
            case .notDetermined:
                guard try await center.requestAuthorization(options: [.alert, .sound]) else { return }
            case .denied:
                return
            default:
                break
            }
            let delay = alert.deadline.timeIntervalSinceNow
            guard alert == desired, delay > 0 else { return }
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.message
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
            try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
            scheduled = alert
        } catch {
            logger.error("Could not schedule a phase notification: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func clearPending() {
        if usePopup {
            popupTask?.cancel()
            popupTask = nil
        } else {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
        }
    }

    private func showPopup(for alert: Alert) {
        guard let screen = NSScreen.main else { return }
        dismissPopup()

        let visible = screen.visibleFrame
        let frame = NSRect(x: visible.maxX - 369, y: visible.maxY - 152, width: 350, height: 136)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.title = alert.title
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: popupContent(for: alert))
        popup = panel
        panel.orderFrontRegardless()

        dismissalTask = Task {
            do {
                try await Task.sleep(for: .seconds(12))
            } catch {
                return
            }
            dismissPopup()
        }
    }

    private func popupContent(for alert: Alert) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: alert.phase == .focus ? "cup.and.saucer.fill" : "timer")
                .font(.system(size: 20, weight: .medium))
                .accessibilityHidden(true)
                .frame(width: 30, height: 30)

            VStack(alignment: .leading, spacing: 6) {
                Text(alert.title).font(.headline).accessibilityAddTraits(.isHeader)
                Text(alert.message).font(.subheadline)
                HStack {
                    Button("Open Pocus") { [weak self] in
                        self?.dismissPopup()
                        self?.openDashboard?()
                    }
                    Button("Dismiss") { [weak self] in self?.dismissPopup() }
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 17))
    }

    private func dismissPopup() {
        dismissalTask?.cancel()
        dismissalTask = nil
        popup?.orderOut(nil)
        popup = nil
    }
}
#endif
