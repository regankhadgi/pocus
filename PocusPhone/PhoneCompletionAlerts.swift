import AlarmKit
import ActivityKit
import AVFoundation
import CoreHaptics
import SwiftUI
import UIKit
import UserNotifications

enum CompletionAlertMode: String {
    case off
    case alarm
    case timed
    case vibration
}

enum CompletionAlarmSound: String, CaseIterable {
    case system
    case chime
    case bell
    case pulse

    var title: String {
        switch self {
        case .system: "System default"
        case .chime: "Chime"
        case .bell: "Bell"
        case .pulse: "Pulse"
        }
    }

    private var fileName: String? {
        self == .system ? nil : "Pocus-\(title).caf"
    }

    var timedFileName: String {
        let tone = self == .system ? Self.chime : self
        return "Pocus-\(tone.title)-10s.caf"
    }

    func previewURL(timed: Bool) -> URL? {
        (timed ? timedFileName : fileName).flatMap { Bundle.main.url(forResource: $0, withExtension: nil) }
    }

    var alarmSound: AlertConfiguration.AlertSound {
        fileName.map { .named($0) } ?? .default
    }
}

@MainActor
final class PhoneCompletionAlerts: ObservableObject {
    @Published private(set) var alarmProblem: String?
    @Published private(set) var timedAlertProblem: String?

    private struct Deadline: Equatable {
        let phase: PhoneCountdown.Phase
        let date: Date
    }

    private struct AlarmPlan: Equatable {
        let deadline: Deadline
        let sound: CompletionAlarmSound
    }

    private enum AlarmRequest: Equatable {
        case keep
        case authorize
        case cancel(preserveRinging: Bool)
        case schedule(AlarmPlan)
    }

    private static let alarmID = UUID(uuidString: "3AB33561-ED28-4913-81C7-326811A72702")!
    private var mode = CompletionAlertMode.off
    private var sound = CompletionAlarmSound.system
    private var pairing: WiFiPairing?
    private var sample: PhoneTimerSample?
    private var vibration: Task<Void, Never>?
    private var vibratingAt: Date?
    private var alarmRequest = AlarmRequest.keep
    private var alarmUpdates: Task<Void, Never>?
    private var scheduledAlarm: AlarmPlan?
    private let timedAlert = TimedCompletionAlert()

    init() {
        timedAlert.problemDidChange = { [weak self] problem in self?.timedAlertProblem = problem }
    }

    func prepare(for pairing: WiFiPairing?) {
        guard self.pairing != pairing else { return }
        let changingMac = self.pairing != nil
        self.pairing = pairing
        if changingMac { clear() }
    }

    func configure(mode: CompletionAlertMode, sound: CompletionAlarmSound) {
        let enablingAlarm = mode == .alarm && self.mode != .alarm
        self.mode = mode
        self.sound = sound
        if mode != .alarm { alarmProblem = nil }
        updateVibration()
        updateAlarm()
        updateTimedAlert()
        if #available(iOS 26.0, *), enablingAlarm, deadline == nil,
           AlarmManager.shared.authorizationState != .authorized {
            enqueue(.authorize)
        }
    }

    func retryAlarmIfNeeded() {
        if mode == .timed { timedAlert.retryIfNeeded() }
        guard alarmProblem != nil, alarmUpdates == nil, mode == .alarm else { return }
        alarmRequest = .keep
        updateAlarm()
    }

    func observe(_ sample: PhoneTimerSample) {
        if let previous = self.sample, sample.revision == previous.revision {
            if let countdown = sample.countdown, let previousCountdown = previous.countdown,
               previousCountdown.matches(countdown) { return }
            if sample.countdown == nil && previous.countdown == nil { return }
        }
        self.sample = sample
        updateVibration()
        updateAlarm()
        updateTimedAlert()
    }

    func clear() {
        sample = nil
        cancelVibration()
        enqueue(.cancel(preserveRinging: false))
        timedAlert.set(.disabled)
    }

    private var deadline: Deadline? {
        guard let countdown = sample?.countdown, let date = countdown.deadline, date > .now else { return nil }
        return Deadline(phase: countdown.phase, date: date)
    }

    private func updateVibration() {
        guard mode == .vibration else { cancelVibration(); return }
        guard let date = deadline?.date else {
            // If the sample advances at the deadline, let the due haptic finish.
            if let vibratingAt, vibratingAt > .now { cancelVibration() }
            return
        }
        if vibratingAt == date { return }
        cancelVibration()
        vibratingAt = date
        vibration = Task {
            do { try await Task.sleep(for: .seconds(max(0, date.timeIntervalSinceNow))) }
            catch { return }
            guard !Task.isCancelled, UIApplication.shared.applicationState == .active,
                  abs(date.timeIntervalSinceNow) < 1 else { return }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    private func cancelVibration() {
        vibration?.cancel()
        vibration = nil
        vibratingAt = nil
    }

    private func updateAlarm() {
        guard mode == .alarm else { enqueue(.cancel(preserveRinging: false)); return }
        if let deadline {
            enqueue(.schedule(AlarmPlan(deadline: deadline, sound: sound)))
        } else if sample != nil {
            enqueue(.cancel(preserveRinging: true))
        } else {
            enqueue(.keep)
        }
    }

    private func updateTimedAlert() {
        guard mode == .timed else { timedAlert.set(.disabled); return }
        if let deadline {
            timedAlert.set(.schedule(phase: deadline.phase, end: deadline.date, sound: sound.timedFileName))
        } else {
            timedAlert.set(sample == nil ? .waitingForTimer : .timerStopped)
        }
    }

    private func enqueue(_ request: AlarmRequest) {
        guard alarmRequest != request else { return }
        alarmRequest = request
        guard #available(iOS 26.0, *), alarmUpdates == nil else { return }
        alarmUpdates = Task {
            defer { alarmUpdates = nil }
            var current: AlarmRequest
            repeat {
                current = alarmRequest
                await applyAlarm(current)
            } while current != alarmRequest
        }
    }

    @available(iOS 26.0, *)
    private func applyAlarm(_ request: AlarmRequest) async {
        let manager = AlarmManager.shared
        do {
            switch request {
            case .keep:
                return
            case .authorize:
                let authorization = manager.authorizationState == .notDetermined
                    ? try await manager.requestAuthorization()
                    : manager.authorizationState
                if mode == .alarm {
                    alarmProblem = authorization == .authorized ? nil : "Allow alarms for Pocus in iPhone Settings."
                }
            case .cancel(let preserveRinging):
                guard manager.authorizationState == .authorized,
                      let alarm = try manager.alarms.first(where: { $0.id == Self.alarmID }) else { return }
                if preserveRinging {
                    if alarm.state == .alerting { return }
                    if case .fixed(let date) = alarm.schedule, date <= .now { return }
                }
                if alarm.state == .alerting {
                    try manager.stop(id: alarm.id)
                } else {
                    try manager.cancel(id: alarm.id)
                }
                scheduledAlarm = nil
            case .schedule(let plan):
                let deadline = plan.deadline
                let authorization = manager.authorizationState == .notDetermined
                    ? try await manager.requestAuthorization()
                    : manager.authorizationState
                guard request == alarmRequest, deadline.date > .now else { return }
                guard authorization == .authorized else {
                    alarmProblem = "Allow alarms for Pocus in iPhone Settings."
                    return
                }
                alarmProblem = nil
                if let existing = try manager.alarms.first(where: { $0.id == Self.alarmID }) {
                    if case .fixed(let date) = existing.schedule,
                       abs(date.timeIntervalSince(deadline.date)) < 0.5,
                       scheduledAlarm?.deadline.phase == deadline.phase,
                       scheduledAlarm?.sound == plan.sound {
                        return
                    }
                    if existing.state == .alerting {
                        try manager.stop(id: existing.id)
                    } else {
                        try manager.cancel(id: existing.id)
                    }
                }
                let title: LocalizedStringResource = deadline.phase == .focus ? "Focus complete" : "Break complete"
                let alert: AlarmPresentation.Alert
                if #available(iOS 26.1, *) {
                    alert = AlarmPresentation.Alert(title: title)
                } else {
                    let stop = AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.circle")
                    alert = AlarmPresentation.Alert(title: title, stopButton: stop)
                }
                let attributes = AlarmAttributes(presentation: AlarmPresentation(alert: alert),
                                                 metadata: PocusAlarmMetadata(), tintColor: .green)
                _ = try await manager.schedule(id: Self.alarmID, configuration: .alarm(
                    schedule: .fixed(deadline.date), attributes: attributes, sound: plan.sound.alarmSound
                ))
                scheduledAlarm = plan
            }
        } catch {
            if request == alarmRequest, mode == .alarm {
                alarmProblem = "Pocus couldn’t update the alarm. Reopen Pocus and check your alarm permissions."
            }
        }
    }
}

@available(iOS 26.0, *)
private struct PocusAlarmMetadata: AlarmMetadata {}

@MainActor
private final class TimedCompletionAlert: NSObject, UNUserNotificationCenterDelegate {
    enum Request: Equatable {
        case disabled
        case waitingForTimer
        case timerStopped
        case schedule(phase: PhoneCountdown.Phase, end: Date, sound: String)
    }

    private nonisolated static let identifier = "pocus.timer-finished.ten-seconds"
    private let center = UNUserNotificationCenter.current()
    private var request: Request?
    private var work: Task<Void, Never>?
    private var scheduledEnd: Date?
    private var haptics: CHHapticEngine?
    private var hapticPlayer: (any CHHapticPatternPlayer)?
    private var problem: String?
    var problemDidChange: ((String?) -> Void)?

    override init() {
        super.init()
        center.delegate = self
    }

    func set(_ request: Request) {
        guard self.request != request else { return }
        self.request = request
        guard work == nil else { return }
        work = Task {
            defer { work = nil }
            var applying: Request?
            repeat {
                applying = self.request
                if let applying { await apply(applying) }
            } while applying != self.request
        }
    }

    func retryIfNeeded() {
        guard problem != nil, work == nil, let request else { return }
        self.request = nil
        set(request)
    }

    private func apply(_ request: Request) async {
        if request == .disabled {
            removePending()
            stopHaptics()
            report(nil)
            return
        }
        if request == .timerStopped, scheduledEnd.map({ $0 > .now }) ?? true {
            removePending()
        }
        do {
            var settings = await center.notificationSettings()
            guard request == self.request else { return }
            if settings.authorizationStatus == .notDetermined {
                _ = try await center.requestAuthorization(options: [.alert, .sound])
                settings = await center.notificationSettings()
            }
            guard request == self.request else { return }
            guard settings.authorizationStatus != .denied,
                  settings.authorizationStatus != .notDetermined else {
                report("Allow notifications for Pocus in iPhone Settings.")
                return
            }
            report(settings.soundSetting == .disabled ? "Turn on Sounds for Pocus in iPhone Settings." : nil)
            guard case .schedule(let phase, let end, let sound) = request else { return }
            let delay = end.timeIntervalSinceNow
            guard delay > 0 else { return }
            let content = UNMutableNotificationContent()
            content.title = phase == .focus ? "Focus complete" : "Break complete"
            content.body = phase == .focus ? "Time for a break." : "Ready to focus again?"
            content.sound = UNNotificationSound(named: UNNotificationSoundName(rawValue: sound))
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
            try await center.add(UNNotificationRequest(identifier: Self.identifier, content: content, trigger: trigger))
            scheduledEnd = end
        } catch {
            if request == self.request { report("Pocus couldn’t update the timer notification.") }
        }
    }

    private func report(_ message: String?) {
        guard problem != message else { return }
        problem = message
        problemDidChange?(message)
    }

    private func removePending() {
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
        scheduledEnd = nil
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        guard notification.request.identifier == Self.identifier else { return [.banner, .list, .sound] }
        return await presentTimerNotification()
    }

    private func presentTimerNotification() -> UNNotificationPresentationOptions {
        guard request != .disabled else { return [] }
        if UIApplication.shared.applicationState == .active { playHaptics() }
        return [.banner, .list, .sound]
    }

    private func playHaptics() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        stopHaptics()
        do {
            let engine = try CHHapticEngine()
            engine.isAutoShutdownEnabled = true
            engine.playsHapticsOnly = true
            try engine.start()
            let events = (0..<10).map { index in
                CHHapticEvent(eventType: .hapticContinuous,
                              parameters: [.init(parameterID: .hapticIntensity, value: 0.75),
                                           .init(parameterID: .hapticSharpness, value: 0.35)],
                              relativeTime: Double(index) * 9.5 / 9, duration: 0.5)
            }
            let pattern = try CHHapticPattern(events: events, parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
            haptics = engine
            hapticPlayer = player
        } catch {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    private func stopHaptics() {
        try? hapticPlayer?.stop(atTime: CHHapticTimeImmediate)
        haptics?.stop(completionHandler: nil)
        hapticPlayer = nil
        haptics = nil
    }
}

struct CompletionAlertSettings: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var mode: CompletionAlertMode
    @Binding var sound: CompletionAlarmSound
    @Binding var focusSound: FocusSound
    @State private var previewPlayer: AVAudioPlayer?
    let alarmProblem: String?
    let timedAlertProblem: String?

    private var selection: Binding<CompletionAlarmSound> {
        Binding {
            mode == .timed && sound == .system ? .chime : sound
        } set: { sound = $0 }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Focus sound", selection: $focusSound) {
                        ForEach(FocusSound.allCases, id: \.self) { sound in
                            Text(sound.title).tag(sound)
                        }
                    }
                } footer: {
                    Text("Plays while your focus timer is running.")
                }
                Section {
                    Picker("When a timer finishes", selection: $mode) {
                        Text("Off").tag(CompletionAlertMode.off)
                        if #available(iOS 26.0, *) {
                            Text("Alarm").tag(CompletionAlertMode.alarm)
                        }
                        Text("Ring + Vibrate · 10 sec").tag(CompletionAlertMode.timed)
                        Text("Vibration").tag(CompletionAlertMode.vibration)
                    }
                    .pickerStyle(.inline)
                } footer: {
                    switch mode {
                    case .off:
                        Text("Pocus shows when the timer finishes in its Live Activity.")
                    case .alarm:
                        Text("The alarm can ring while the iPhone is locked. It uses the last deadline synced from your Mac.")
                    case .timed:
                        Text("The tone plays once for ten seconds. Pocus pulses for ten seconds while open. When locked, iOS controls vibration and notification sounds.")
                    case .vibration:
                        Text("Pocus vibrates when the timer finishes while the iPhone app is open.")
                    }
                }
                if mode == .alarm, let alarmProblem {
                    Section { Text(alarmProblem).foregroundStyle(.orange) }
                }
                if mode == .timed, let timedAlertProblem {
                    Section { Text(timedAlertProblem).foregroundStyle(.orange) }
                }
                if mode == .alarm || mode == .timed {
                    Section {
                        Picker("Alarm sound", selection: selection) {
                            ForEach(CompletionAlarmSound.allCases, id: \.self) { sound in
                                if mode == .alarm || sound != .system {
                                    Text(sound.title).tag(sound)
                                }
                            }
                        }
                        if let url = selection.wrappedValue.previewURL(timed: mode == .timed) {
                            Button {
                                previewPlayer?.stop()
                                previewPlayer = try? AVAudioPlayer(contentsOf: url)
                                previewPlayer?.play()
                            } label: {
                                Label("Preview sound", systemImage: "play.circle")
                            }
                        }
                    }
                }
            }
            .navigationTitle("Timer sounds")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: sound) { previewPlayer?.stop() }
            .onChange(of: mode) { previewPlayer?.stop() }
            .onDisappear { previewPlayer?.stop() }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
