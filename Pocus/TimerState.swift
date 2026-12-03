import Foundation

func countdownText(seconds: Int) -> String {
    "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
}

enum TimerPhase: String, Codable, CaseIterable, Identifiable {
    case focus
    case rest

    var id: Self { self }
    var title: String { self == .focus ? "Focus" : "Break" }
    var next: Self { self == .focus ? .rest : .focus }
}

struct TimerSettings: Codable, Equatable {
    static let focusRange = 1...180
    static let breakRange = 1...60

    var focusMinutes = 25
    var breakMinutes = 5

    func seconds(for phase: TimerPhase) -> TimeInterval {
        TimeInterval((phase == .focus ? focusMinutes : breakMinutes) * 60)
    }

    var isValid: Bool {
        Self.focusRange.contains(focusMinutes) && Self.breakRange.contains(breakMinutes)
    }
}

struct FocusSession: Codable, Equatable, Identifiable {
    let id: UUID
    let finishedAt: Date
    let seconds: TimeInterval
}

struct TimerState: Codable, Equatable {
    enum Stage: Codable, Equatable {
        case ready
        case running(until: Date)
        case paused(remaining: TimeInterval)
    }

    var phase: TimerPhase = .focus
    private(set) var stage: Stage = .ready
    private(set) var sessionID: UUID?
    private(set) var sessionDuration: TimeInterval?

    var isReady: Bool { stage == .ready }
    var deadline: Date? {
        guard case .running(let until) = stage else { return nil }
        return until
    }

    func total(using settings: TimerSettings) -> TimeInterval {
        sessionDuration ?? settings.seconds(for: phase)
    }

    func remaining(at now: Date, using settings: TimerSettings) -> TimeInterval {
        switch stage {
        case .ready: total(using: settings)
        case .running(let until): max(0, until.timeIntervalSince(now))
        case .paused(let remaining): remaining
        }
    }

    mutating func toggle(at now: Date, using settings: TimerSettings) {
        switch stage {
        case .ready:
            let duration = settings.seconds(for: phase)
            sessionID = UUID()
            sessionDuration = duration
            stage = .running(until: now.addingTimeInterval(duration))
        case .running(let until):
            guard until > now else { return }
            stage = .paused(remaining: until.timeIntervalSince(now))
        case .paused(let remaining):
            stage = .running(until: now.addingTimeInterval(remaining))
        }
    }

    @discardableResult
    mutating func finishIfDue(at now: Date) -> FocusSession? {
        guard let deadline, deadline <= now else { return nil }
        let session: FocusSession?
        if phase == .focus, let sessionID, let sessionDuration {
            session = FocusSession(id: sessionID, finishedAt: deadline, seconds: sessionDuration)
        } else {
            session = nil
        }
        self = TimerState(phase: phase.next)
        return session
    }

    mutating func reset() {
        self = TimerState(phase: phase)
    }
}

struct TimerSnapshot: Codable, Equatable {
    var timer = TimerState()
    var settings = TimerSettings()
}

enum TimerCommand {
    case toggle
    case reset
    case select(TimerPhase)
    case settings(TimerSettings)

    func apply(to snapshot: inout TimerSnapshot, at now: Date) {
        guard snapshot.timer.deadline.map({ $0 > now }) ?? true else { return }
        switch self {
        case .toggle:
            snapshot.timer.toggle(at: now, using: snapshot.settings)
        case .reset:
            snapshot.timer.reset()
        case .select(let phase):
            guard snapshot.timer.isReady else { return }
            snapshot.timer.phase = phase
        case .settings(let settings):
            guard settings.isValid else { return }
            snapshot.settings = settings
        }
    }
}

struct TimerData: Codable, Equatable {
    var snapshot = TimerSnapshot()
    var history: [FocusSession] = []

    mutating func apply(_ snapshot: TimerSnapshot, session: FocusSession?) {
        self.snapshot = snapshot
        if let session, !history.contains(where: { $0.id == session.id }) {
            history.append(session)
            history.sort { $0.finishedAt > $1.finishedAt }
        }
    }
}
