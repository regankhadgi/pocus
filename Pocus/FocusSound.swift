import AVFoundation
import Combine
import OSLog

enum FocusSound: String, CaseIterable {
    case off, clock, campfire, rain
    case brownNoise = "brown-noise"

    static let preferenceKey = "PocusFocusSound"

    var title: String {
        switch self {
        case .off: "Off"
        case .clock: "Clock ticking"
        case .campfire: "Campfire"
        case .rain: "Rain"
        case .brownNoise: "Brown noise"
        }
    }

    var resource: URL? {
        guard self != .off else { return nil }
        return Bundle.main.url(forResource: rawValue, withExtension: "m4a", subdirectory: "FocusSounds")
    }
}

@MainActor
final class FocusSoundPlayer: ObservableObject {
    @Published private(set) var isPlaying = false

    private let logger = Logger(subsystem: "com.pocusapp.timer", category: "Focus sound")
    private var player: AVAudioPlayer?
    private var currentSound = FocusSound.off
    private var deadline: Date?
    private var stopTask: Task<Void, Never>?

    func update(sound: FocusSound, until end: Date?) {
        guard sound != .off, let end, end > .now else {
            stop()
            return
        }

        if currentSound != sound || player?.isPlaying != true {
            play(sound)
        }

        guard isPlaying, deadline != end else { return }
        deadline = end
        stopTask?.cancel()
        stopTask = Task { [weak self] in
            let remaining = max(0, end.timeIntervalSinceNow)
            try? await Task.sleep(for: .seconds(remaining))
            if !Task.isCancelled { self?.stop() }
        }
    }

    private func play(_ sound: FocusSound) {
        player?.stop()
        do {
            guard let url = sound.resource else { stop(); return }
            let next = try AVAudioPlayer(contentsOf: url)
            next.numberOfLoops = -1
            next.volume = 0.45
            player = next
            #if os(iOS)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, options: .mixWithOthers)
            try session.setActive(true)
            #endif
            guard next.play() else { stop(); return }
            currentSound = sound
            if !isPlaying { isPlaying = true }
        } catch {
            logger.error("Could not play focus sound: \(error.localizedDescription, privacy: .public)")
            stop()
        }
    }

    private func stop() {
        stopTask?.cancel()
        stopTask = nil
        deadline = nil
        if let player {
            player.stop()
            self.player = nil
            #if os(iOS)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            #endif
        }
        currentSound = .off
        if isPlaying { isPlaying = false }
    }
}
