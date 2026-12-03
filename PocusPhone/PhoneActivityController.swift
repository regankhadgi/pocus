import ActivityKit
import SwiftUI

@MainActor
final class PhoneActivityController: ObservableObject {
    enum Status: Equatable {
        case waiting
        case showing
        case disabled
        case dismissed
        case unavailable
    }

    @Published private(set) var status = Status.waiting

    private var pairing: WiFiPairing?
    private var activity: Activity<PocusTimerActivity>?
    private var rendered: PhoneCountdown?
    private var lastRevision: UUID?
    private var dismissedRevision: UUID?
    private var failedRevision: UUID?
    private var initialized = false
    private var latestSample: PhoneTimerSample?
    private var restarting = false

    func prepare(for pairing: WiFiPairing?) async {
        failedRevision = nil
        if !initialized {
            initialized = true
            self.pairing = pairing
            let existing = Activity<PocusTimerActivity>.activities
            if pairing != nil, let current = existing.first {
                activity = current
                rendered = current.content.state
            }
            for previous in existing where previous.id != activity?.id {
                await previous.end(nil, dismissalPolicy: .immediate)
            }
        } else if self.pairing != pairing {
            self.pairing = pairing
            lastRevision = nil
            dismissedRevision = nil
            await stop()
        }
    }

    func update(from sample: PhoneTimerSample, for pairing: WiFiPairing) async {
        guard self.pairing == pairing, !Task.isCancelled else { return }
        latestSample = sample
        if !restarting { await present(sample) }
    }

    func restart() async {
        guard !restarting, let pairing, latestSample?.countdown != nil else { return }
        restarting = true
        defer { restarting = false }
        dismissedRevision = nil
        failedRevision = nil
        await dismissCurrent(status: .waiting)
        guard self.pairing == pairing, let latestSample else { return }
        await present(latestSample)
    }

    private func present(_ sample: PhoneTimerSample) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            await dismissCurrent(status: .disabled)
            return
        }
        guard let countdown = sample.countdown, countdown.deadline.map({ $0 > .now }) ?? true else {
            dismissedRevision = nil
            // Keep the finish state visible in the Dynamic Island after the timer reaches zero.
            if let end = rendered?.deadline, (0..<20).contains(Date.now.timeIntervalSince(end)) {
                return
            }
            await dismissCurrent(status: .waiting)
            return
        }

        if let activity, activity.activityState == .dismissed || activity.activityState == .ended {
            dismissedRevision = lastRevision
            self.activity = nil
            rendered = nil
        }
        let revisionChanged = lastRevision != sample.revision
        lastRevision = sample.revision
        guard dismissedRevision != sample.revision else {
            setStatus(.dismissed)
            return
        }
        let content = ActivityContent(state: countdown, staleDate: countdown.deadline, relevanceScore: 100)
        if let activity {
            setStatus(.showing)
            if revisionChanged || rendered.map({ $0.matches(countdown) }) != true {
                rendered = countdown
                await activity.update(content)
            }
        } else if failedRevision != sample.revision {
            do {
                activity = try Activity.request(attributes: PocusTimerActivity(), content: content, pushType: nil)
                rendered = countdown
                setStatus(.showing)
            } catch {
                failedRevision = sample.revision
                setStatus(.unavailable)
            }
        }
    }

    func stop(status: Status = .waiting) async {
        latestSample = nil
        await dismissCurrent(status: status)
    }

    private func dismissCurrent(status: Status) async {
        let current = activity
        activity = nil
        rendered = nil
        setStatus(status)
        await current?.end(nil, dismissalPolicy: .immediate)
    }

    private func setStatus(_ status: Status) {
        if self.status != status { self.status = status }
    }
}
