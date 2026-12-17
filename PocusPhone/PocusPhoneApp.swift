import SwiftUI
import UIKit

@main
@MainActor
struct PocusPhoneApp: App {
    var body: some Scene {
        WindowGroup {
            PhoneView()
                .preferredColorScheme(.dark)
        }
    }
}

@MainActor
private struct PhoneView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @AppStorage("PocusPhonePairing") private var savedLink = ""
    @AppStorage("PocusCompletionAlertMode") private var completionAlertMode = CompletionAlertMode.off
    @AppStorage("PocusCompletionAlarmSound") private var completionAlarmSound = CompletionAlarmSound.system
    @AppStorage(FocusSound.preferenceKey) private var focusSound = FocusSound.off
    @StateObject private var focusAudio = FocusSoundPlayer()
    @State private var focusDeadline: Date?
    @StateObject private var activities = PhoneActivityController()
    @StateObject private var completionAlerts = PhoneCompletionAlerts()
    @State private var editingPairing = false
    @State private var editingAlerts = false
    @State private var connectedPairing: WiFiPairing?
    @State private var problem: String?
    @State private var webViewID = UUID()
    @State private var reloadOnReconnect = false

    private var pairing: WiFiPairing? { WiFiPairing(savedLink) }
    private let background = Color(red: 0.063, green: 0.082, blue: 0.071)
    private let accent = Color(red: 0.73, green: 0.94, blue: 0.71)

    var body: some View {
        Group {
            if let pairing {
                VStack(spacing: 0) {
                    if connectedPairing == pairing {
                        PhoneCompanionView(pairing: pairing)
                            .id(webViewID)
                    } else {
                        ContentUnavailableView("Connect to your Mac", systemImage: "wifi",
                                               description: Text(problem ?? "Starting Wi-Fi sync…"))
                            .frame(maxHeight: .infinity)
                    }
                    HStack {
                        liveActivityStatus
                        Spacer()
                        Button("Sounds") { editingAlerts = true }
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                            .accessibilityLabel("Focus sounds and timer alerts")
                        Button("Pairing") { editingPairing = true }
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                    }
                    .padding(.horizontal, 17)
                    .background(.bar)
                }
            } else {
                PhonePairingView(isPaired: false, connect: connect, disconnect: disconnect)
            }
        }
        .background(background.ignoresSafeArea())
        .tint(accent)
        .sheet(isPresented: $editingPairing) {
            PhonePairingView(isPaired: pairing != nil, connect: connect, disconnect: disconnect)
        }
        .sheet(isPresented: $editingAlerts) {
            CompletionAlertSettings(mode: $completionAlertMode, sound: $completionAlarmSound,
                                    focusSound: $focusSound,
                                    alarmProblem: completionAlerts.alarmProblem,
                                    timedAlertProblem: completionAlerts.timedAlertProblem)
        }
        .onChange(of: completionAlertMode, initial: true) { _, mode in
            completionAlerts.configure(mode: mode, sound: completionAlarmSound)
        }
        .onChange(of: completionAlarmSound) { _, sound in
            completionAlerts.configure(mode: completionAlertMode, sound: sound)
        }
        .onChange(of: focusSound) { _, sound in
            focusAudio.update(sound: sound, until: focusDeadline)
        }
        .task(id: pollingContext) {
            let context = pollingContext
            completionAlerts.prepare(for: context.pairing)
            await activities.prepare(for: context.pairing)
            if let pairing = context.pairing, context.active {
                await monitor(pairing)
            }
        }
    }

    private var pollingContext: PollingContext {
        PollingContext(pairing: pairing, active: scenePhase == .active || focusAudio.isPlaying)
    }

    private struct PollingContext: Equatable {
        let pairing: WiFiPairing?
        let active: Bool
    }

    private var footer: String {
        if connectedPairing != nil, let problem { return problem }
        switch activities.status {
        case .waiting: return "Start a timer to show it on the Lock Screen."
        case .showing: return "Live Activity on"
        case .disabled: return "Live Activities are off"
        case .dismissed: return "Live Activity dismissed"
        case .unavailable: return "Live Activity unavailable"
        }
    }

    @ViewBuilder
    private var liveActivityStatus: some View {
        if problem == nil && activities.status != .waiting {
            Menu {
                if activities.status != .disabled {
                    Button("Restart Live Activity") {
                        Task { await activities.restart() }
                    }
                }
                if let settings = URL(string: UIApplication.openSettingsURLString) {
                    Button("Open iPhone Settings") { openURL(settings) }
                }
            } label: {
                Label(footer, systemImage: "chevron.up.chevron.down")
                    .font(.footnote)
            }
            .frame(minHeight: 44)
        } else {
            Text(footer)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func connect(_ pairing: WiFiPairing) {
        if self.pairing != pairing {
            updateFocusSound(until: nil)
            connectedPairing = nil
            reloadOnReconnect = false
            problem = nil
            webViewID = UUID()
            savedLink = pairing.url.absoluteString
        }
        editingPairing = false
    }

    private func disconnect() {
        savedLink = ""
        updateFocusSound(until: nil)
        completionAlerts.clear()
        connectedPairing = nil
        reloadOnReconnect = false
        problem = nil
        editingPairing = false
    }

    private func updateFocusSound(until deadline: Date?) {
        focusDeadline = deadline
        focusAudio.update(sound: focusSound, until: deadline)
    }

    private func monitor(_ pairing: WiFiPairing) async {
        completionAlerts.retryAlarmIfNeeded()
        let client = WiFiTimerClient()
        while !Task.isCancelled {
            do {
                let sample = try await client.timer(from: pairing)
                guard !Task.isCancelled else { return }
                if reloadOnReconnect {
                    webViewID = UUID()
                    reloadOnReconnect = false
                }
                connectedPairing = pairing
                if problem != nil { problem = nil }
                let countdown = sample.countdown
                updateFocusSound(until: countdown?.phase == .focus ? countdown?.deadline : nil)
                completionAlerts.observe(sample)
                await activities.update(from: sample, for: pairing)
            } catch WiFiTimerClient.Failure.invalidPairing {
                guard !Task.isCancelled else { return }
                problem = "Scan the current pairing code on your Mac."
                connectedPairing = nil
                updateFocusSound(until: nil)
                completionAlerts.clear()
                await activities.stop()
            } catch {
                guard !Task.isCancelled else { return }
                problem = "Keep Pocus running on your Mac and check Wi-Fi."
                reloadOnReconnect = true
            }
            try? await Task.sleep(for: .seconds(1))
        }
    }
}
