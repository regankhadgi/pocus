import Foundation

struct PhoneTimerSample: Equatable {
    let revision: UUID
    let countdown: PhoneCountdown?
}

struct PhoneCountdown: Codable, Hashable {
    enum Phase: String, Codable {
        case focus = "Focus"
        case rest = "Break"
    }

    enum State: Codable, Hashable {
        case running(deadline: Date, duration: TimeInterval)
        case paused(seconds: Int)
    }

    let phase: Phase
    let state: State

    var deadline: Date? {
        guard case .running(let deadline, _) = state else { return nil }
        return deadline
    }

    func matches(_ other: Self) -> Bool {
        guard phase == other.phase else { return false }
        if case .running(let end, let duration) = state,
           case .running(let previousEnd, let previousDuration) = other.state {
            return duration == previousDuration && abs(end.timeIntervalSince(previousEnd)) < 0.5
        }
        return state == other.state
    }
}

struct PhoneTimerResponse: Decodable {
    enum Stage: String, Decodable { case ready, running, paused }
    private struct InvalidSample: Error {}

    let revision: UUID
    let phase: PhoneCountdown.Phase
    let stage: Stage
    let remaining: TimeInterval
    let duration: TimeInterval
    let deadline: Double?
    let serverTime: Double

    func sample(receivedAt: Date, roundTrip: TimeInterval) throws -> PhoneTimerSample {
        guard remaining.isFinite, remaining >= 0, duration.isFinite, (1...10_800).contains(duration),
              serverTime.isFinite else { throw InvalidSample() }
        let countdown: PhoneCountdown?
        switch stage {
        case .ready:
            countdown = nil
        case .paused:
            countdown = PhoneCountdown(phase: phase, state: .paused(seconds: Int(ceil(min(duration, remaining)))))
        case .running:
            guard let deadline, deadline.isFinite else { throw InvalidSample() }
            let secondsLeft = (deadline - serverTime) / 1000 - roundTrip / 2
            countdown = secondsLeft > 0
                ? PhoneCountdown(phase: phase,
                                 state: .running(deadline: receivedAt.addingTimeInterval(min(duration, secondsLeft)),
                                                 duration: duration))
                : nil
        }
        return PhoneTimerSample(revision: revision, countdown: countdown)
    }
}
