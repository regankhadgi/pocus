import ActivityKit
import SwiftUI
import WidgetKit

@main
struct PocusWidgetBundle: WidgetBundle {
    var body: some Widget { PocusLiveActivity() }
}

struct PocusLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PocusTimerActivity.self) { context in
            let phase = context.state.phase
            HStack(spacing: 13) {
                phaseIcon(phase, finished: context.isStale)
                    .frame(width: 42, height: 42)
                    .background(tint(for: phase).opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text(context.isStale ? finishedTitle(for: phase) : "Pocus · \(phase.rawValue)")
                        .font(.headline)
                    if context.isStale {
                        Text(phase == .focus ? "Time for a break" : "Ready to focus again")
                            .font(.caption).foregroundStyle(.secondary)
                    } else if case .paused = context.state.state {
                        Text("Paused").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if !context.isStale {
                    TimerReadout(countdown: context.state)
                        .font(.system(.title2, design: .monospaced).weight(.medium))
                        .frame(width: 111, alignment: .trailing)
                        .multilineTextAlignment(.trailing)
                }
            }
            .padding(16)
            .activityBackgroundTint(Color(red: 0.08, green: 0.13, blue: 0.10))
            .activitySystemActionForegroundColor(tint(for: phase))
            .foregroundStyle(.white)
        } dynamicIsland: { context in
            let phase = context.state.phase
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.isStale ? "Done" : phase.rawValue,
                          systemImage: context.isStale ? "checkmark" : symbol(for: phase))
                        .font(.headline)
                        .foregroundStyle(tint(for: phase))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if !context.isStale {
                        TimerReadout(countdown: context.state)
                            .font(.system(.headline, design: .monospaced))
                            .frame(width: 80, alignment: .trailing)
                            .multilineTextAlignment(.trailing)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if context.isStale {
                        Text(finishedTitle(for: phase)).font(.caption).foregroundStyle(.secondary)
                    } else if case .paused = context.state.state {
                        Text("Paused").font(.caption).foregroundStyle(.secondary)
                    }
                }
            } compactLeading: {
                phaseIcon(phase, finished: context.isStale)
            } compactTrailing: {
                if context.isStale {
                    Text("Done").font(.caption2.weight(.semibold)).foregroundStyle(tint(for: phase))
                } else {
                    TimerReadout(countdown: context.state)
                        .font(.system(.caption2, design: .monospaced).weight(.semibold))
                        .lineLimit(1)
                        .frame(width: compactTimerWidth(context.state), alignment: .trailing)
                        .multilineTextAlignment(.trailing)
                }
            } minimal: {
                phaseIcon(phase, finished: context.isStale)
            }
            .keylineTint(tint(for: phase))
        }
    }

    private func phaseIcon(_ phase: PhoneCountdown.Phase, finished: Bool) -> some View {
        Image(systemName: finished ? "checkmark" : symbol(for: phase))
            .foregroundStyle(tint(for: phase))
            .accessibilityLabel(finished ? finishedTitle(for: phase) : phase.rawValue)
    }

    private func finishedTitle(for phase: PhoneCountdown.Phase) -> String {
        phase == .focus ? "Focus complete" : "Break complete"
    }

    private func compactTimerWidth(_ countdown: PhoneCountdown) -> CGFloat {
        switch countdown.state {
        case .running(_, let duration): return duration >= 3600 ? 50 : 38
        case .paused(let seconds): return seconds >= 3600 ? 50 : 38
        }
    }

    private func symbol(for phase: PhoneCountdown.Phase) -> String {
        phase == .focus ? "timer" : "cup.and.saucer"
    }

    private func tint(for phase: PhoneCountdown.Phase) -> Color {
        phase == .focus ? Color(red: 0.73, green: 0.94, blue: 0.71) : Color(red: 0.96, green: 0.84, blue: 0.59)
    }
}

private struct TimerReadout: View {
    let countdown: PhoneCountdown

    var body: some View {
        Group {
            switch countdown.state {
            case .running(let deadline, let duration):
                Text(timerInterval: deadline.addingTimeInterval(-duration)...deadline, countsDown: true)
            case .paused(let seconds):
                Text(Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond)))
            }
        }
        .monospacedDigit()
    }
}
