import CloudKit
import SwiftUI

private let ink = Color(red: 0.055, green: 0.075, blue: 0.073)
private let panel = Color(red: 0.083, green: 0.109, blue: 0.104)
private let line = Color(red: 0.17, green: 0.21, blue: 0.20)
private let paper = Color(red: 0.94, green: 0.95, blue: 0.90)
private let muted = Color(red: 0.65, green: 0.70, blue: 0.67)
private let mint = Color(red: 0.73, green: 0.95, blue: 0.72)
private let gold = Color(red: 0.98, green: 0.85, blue: 0.58)

struct Dashboard: View {
    @ObservedObject var controller: TimerController
    var onPhoneSync: (() -> Void)? = nil
    #if os(macOS)
    @EnvironmentObject private var macFocus: MacFocus
    #else
    @Environment(\.scenePhase) private var scenePhase
    #endif
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var tab = Page.timer
    @State private var showingSettings = false

    private enum Page: String, CaseIterable, Identifiable {
        case timer = "Timer"
        case history = "History"
        var id: Self { self }
    }

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width >= 760 && !typeSize.isAccessibilitySize
            ScrollView {
                VStack(spacing: wide ? 25 : 20) {
                    header
                    if !wide { navigation }
                    if wide {
                        HStack(alignment: .top, spacing: 22) {
                            timerCard
                                .frame(maxWidth: .infinity)
                            history
                                .frame(width: min(335, (geometry.size.width - 100) * 0.38))
                        }
                    } else {
                        switch tab {
                        case .timer: timerCard
                        case .history: history
                        }
                    }
                    footer
                }
                .frame(maxWidth: 1050)
                .padding(.horizontal, wide ? 39 : 18)
                .padding(.top, topPadding)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.top)
        }
        .background(ink.ignoresSafeArea())
        .foregroundStyle(paper)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showingSettings) {
            DurationSettings(settings: controller.data.snapshot.settings, focusSound: controller.focusSound) { settings, sound in
                controller.setFocusSound(sound)
                if settings != controller.data.snapshot.settings {
                    controller.send(.settings(settings))
                }
            }
        }
        #if os(iOS)
        .task(id: scenePhase == .background) {
            if scenePhase != .background { await controller.monitor() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await controller.refresh() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .CKAccountChanged).receive(on: RunLoop.main)) { _ in
            controller.accountChanged()
        }
        #endif
    }

    private var topPadding: CGFloat {
        #if os(macOS)
        32
        #else
        14
        #endif
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11).fill(mint)
                Image(systemName: "timer")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(ink)
            }
            .frame(width: 41, height: 41)
            .accessibilityHidden(true)

            Text("Pocus")
                .font(.system(.largeTitle, design: .serif, weight: .semibold))
                .accessibilityAddTraits(.isHeader)

            Spacer()
            if let onPhoneSync {
                Button(action: onPhoneSync) {
                    Label("iPhone", systemImage: "iphone")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .frame(height: 44)
                        .background(panel, in: RoundedRectangle(cornerRadius: 13))
                        .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(line) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("iPhone Wi-Fi sync")
                .help("iPhone Wi-Fi sync")
            }
            Button {
                showingSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 17, weight: .medium))
                    .frame(width: 44, height: 44)
                    .background(panel, in: RoundedRectangle(cornerRadius: 13))
                    .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(line) }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Timer settings")
            .help("Timer settings")
            .disabled(!controller.canEdit)
        }
    }

    private var navigation: some View {
        HStack(spacing: 4) {
            ForEach(Page.allCases) { page in
                Button {
                    tab = page
                } label: {
                    Text(page.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(tab == page ? line : .clear, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .foregroundStyle(tab == page ? paper : muted)
                .accessibilityAddTraits(tab == page ? .isSelected : [])
            }
        }
        .padding(4)
        .background(panel, in: RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(line) }
    }

    private var timerCard: some View {
        let snapshot = controller.data.snapshot
        return TimelineView(.periodic(from: Date(timeIntervalSince1970: 0), by: 1)) { context in
            TimerCard(snapshot: snapshot, now: context.date, canEdit: controller.canEdit, send: controller.send)
        }
    }

    private var history: some View {
        HistoryColumn(sessions: controller.data.history, canClear: controller.canEdit) {
            Task { await controller.clearHistory() }
        }
    }

    private var footer: some View {
        let status: (String, String, Color) = switch controller.connection {
        case .connecting where controller.containerIdentifier == nil: ("internaldrive", "Loading timer", muted)
        case .connecting: ("icloud", "Connecting to iCloud", muted)
        case .connected where controller.containerIdentifier == nil: ("internaldrive", "Stored on this device", muted)
        case .connected: ("checkmark.icloud", "iCloud connected", mint)
        case .unavailable(let message): ("exclamationmark.icloud", message, gold)
        }

        return VStack(spacing: 8) {
            if let error = controller.commandError {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(gold)
                    .multilineTextAlignment(.center)
            }
            #if os(macOS)
            if let problem = macFocus.problem {
                Text(problem)
                    .font(.footnote)
                    .foregroundStyle(gold)
                    .multilineTextAlignment(.center)
            }
            #endif
            Label(status.1, systemImage: status.0)
                .font(.footnote.weight(.medium))
                .foregroundStyle(status.2)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct TimerCard: View {
    let snapshot: TimerSnapshot
    let now: Date
    let canEdit: Bool
    let send: (TimerCommand) -> Void

    @ScaledMetric(relativeTo: .largeTitle) private var dialSize = 282.0

    private var timer: TimerState { snapshot.timer }
    private var accent: Color { timer.phase == .focus ? mint : gold }

    var body: some View {
        let remaining = timer.remaining(at: now, using: snapshot.settings)
        let timedOut = remaining == 0 && timer.deadline != nil
        VStack(spacing: 25) {
            phasePicker

            Dial(remaining: min(remaining, timer.total(using: snapshot.settings)),
                 duration: timer.total(using: snapshot.settings),
                 status: timedOut ? "Complete" : status,
                 accent: accent)
                .frame(maxWidth: dialSize)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 9) {
                    primaryButton
                    resetButton
                }
                VStack(spacing: 9) {
                    primaryButton
                    resetButton
                }
            }
            .disabled(!canEdit || timedOut)
        }
        .padding(.horizontal, 17)
        .padding(.vertical, 25)
        .frame(maxWidth: .infinity)
        .card()
    }

    private var phasePicker: some View {
        HStack(spacing: 5) {
            ForEach(TimerPhase.allCases) { phase in
                Button {
                    send(.select(phase))
                } label: {
                    Label(phase.title, systemImage: phase == .focus ? "scope" : "cup.and.saucer")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 11)
                        .frame(minHeight: 44)
                        .frame(maxWidth: .infinity)
                        .background(timer.phase == phase ? line : .clear, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .foregroundStyle(timer.phase == phase ? accent : muted)
                .accessibilityAddTraits(timer.phase == phase ? .isSelected : [])
            }
        }
        .padding(4)
        .frame(maxWidth: 275)
        .background(ink, in: RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(line) }
        .disabled(!timer.isReady || !canEdit)
    }

    private var status: String {
        switch timer.stage {
        case .ready: "Ready"
        case .running: timer.phase == .focus ? "Focusing" : "On break"
        case .paused: "Paused"
        }
    }

    private var primaryButton: some View {
        let action: (String, String) = switch timer.stage {
        case .ready: (timer.phase == .focus ? "Start focus" : "Start break", "play.fill")
        case .running: ("Pause", "pause.fill")
        case .paused: ("Resume", "play.fill")
        }

        return Button {
            send(.toggle)
        } label: {
            Label(action.0, systemImage: action.1)
                .font(.headline)
                .padding(.horizontal, 17)
                .frame(minHeight: 49)
                .frame(minWidth: 154)
                .foregroundStyle(ink)
                .background(accent, in: RoundedRectangle(cornerRadius: 13))
        }
        .buttonStyle(TimerButtonStyle())
        .keyboardShortcut(.space, modifiers: [])
    }

    private var resetButton: some View {
        Button {
            send(.reset)
        } label: {
            Image(systemName: "arrow.counterclockwise")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(timer.isReady ? muted : paper)
                .frame(width: 49, height: 49)
                .background(ink, in: RoundedRectangle(cornerRadius: 13))
                .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(line) }
        }
        .buttonStyle(TimerButtonStyle())
        .disabled(timer.isReady)
        .accessibilityLabel("Reset timer")
        .help("Reset timer")
    }
}

private struct TimerButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(enabled ? (configuration.isPressed ? 0.78 : 1) : 0.47)
    }
}

private struct Dial: View {
    let remaining: TimeInterval
    let duration: TimeInterval
    let status: String
    let accent: Color

    var body: some View {
        let seconds = Int(ceil(remaining))
        let progress = CGFloat(remaining / duration)
        GeometryReader { proxy in
            let size = proxy.size.width
            ZStack {
                dialMarks
                    .accessibilityHidden(true)
                Circle()
                    .strokeBorder(line, lineWidth: 4)
                    .padding(size * 0.084)
                if progress > 0 {
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(size * 0.084 + 2)
                }
                VStack(spacing: 9) {
                    Text(countdownText(seconds: seconds))
                        .font(.system(size: size * 0.235, weight: .light, design: .monospaced))
                        .tracking(-size * 0.02)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .contentTransition(.identity)
                    Text(status)
                        .textCase(.uppercase)
                        .font(.caption2.weight(.semibold).monospaced())
                        .tracking(2)
                        .foregroundStyle(accent)
                }
                .padding(size * 0.13)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Timer, \(status)")
        .accessibilityValue(Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .wide)))
    }

    private var dialMarks: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = size.width / 2 - 1
            for index in 0..<60 {
                let angle = Double(index) * .pi / 30 - .pi / 2
                let major = index.isMultiple(of: 5)
                let depth = major ? 8.0 : 3.0
                let start = CGPoint(x: center.x + cos(angle) * (radius - depth),
                                    y: center.y + sin(angle) * (radius - depth))
                let end = CGPoint(x: center.x + cos(angle) * radius,
                                  y: center.y + sin(angle) * radius)
                var mark = Path()
                mark.move(to: start)
                mark.addLine(to: end)
                context.stroke(mark, with: .color(major ? muted.opacity(0.6) : line),
                               style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
            }
        }
    }
}

private struct HistoryColumn: View {
    @State private var confirmingClear = false
    @State private var period = FocusHistoryPeriod.week
    @State private var selectedDate: Date?
    let sessions: [FocusSession]
    let canClear: Bool
    let clearHistory: () -> Void

    var body: some View {
        TimelineView(.everyMinute) { context in
            let calendar = FocusHistoryPeriod.calendar
            let current = period.interval(containing: context.date, calendar: calendar)
            let interval = period.interval(containing: selectedDate ?? context.date, calendar: calendar)
            let summary = FocusHistorySummary(sessions: sessions, interval: interval, calendar: calendar)

            VStack(alignment: .leading, spacing: 17) {
                overview(summary, current: current, calendar: calendar)
                sessionLog(summary)
            }
        }
        .onChange(of: period) { selectedDate = nil }
        .onChange(of: sessions.isEmpty) { _, empty in
            if empty { selectedDate = nil }
        }
        .alert("Clear focus history?", isPresented: $confirmingClear) {
            Button("Cancel", role: .cancel) {}
            Button("Clear history", role: .destructive, action: clearHistory)
        } message: {
            Text("This permanently deletes completed focus sessions and resets your total focus time to zero.")
        }
    }

    private func overview(_ summary: FocusHistorySummary, current: DateInterval, calendar: Calendar) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Focus history")
                .font(.system(.title2, design: .serif, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Picker("Focus history period", selection: $period) {
                ForEach(FocusHistoryPeriod.allCases, id: \.self) { period in
                    Text(period.rawValue).tag(period)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            HStack(spacing: 8) {
                periodButton("Previous period", symbol: "chevron.left") {
                    selectedDate = calendar.date(byAdding: period.component, value: -1, to: summary.interval.start)
                }
                .disabled(!sessions.contains { $0.finishedAt < summary.interval.start })
                Text(periodLabel(summary.interval, calendar: calendar))
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                periodButton("Next period", symbol: "chevron.right") {
                    let next = calendar.date(byAdding: period.component, value: 1, to: summary.interval.start)
                    selectedDate = next.flatMap { $0 < current.start ? $0 : nil }
                }
                .disabled(summary.interval.start >= current.start)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Focus time")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(mint)
                Text(focusDuration(summary.seconds))
                    .font(.system(.largeTitle, design: .monospaced, weight: .medium))
                Text(summary.count == 1 ? "1 completed session" : "\(summary.count) completed sessions")
                    .font(.footnote)
                    .foregroundStyle(muted)
            }
            .accessibilityElement(children: .combine)
            if summary.days.count > 1 && summary.count > 0 {
                dailyChart(summary.days)
            }
            Divider().overlay(line)
            Text("All-time focus · \(focusDuration(sessions.reduce(0) { $0 + $1.seconds }))")
                .font(.footnote)
                .foregroundStyle(muted)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 0.103, green: 0.156, blue: 0.125), in: RoundedRectangle(cornerRadius: 21))
        .overlay { RoundedRectangle(cornerRadius: 21).strokeBorder(mint.opacity(0.22)).allowsHitTesting(false) }
    }

    private func periodButton(_ label: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(panel, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }
        .buttonStyle(TimerButtonStyle())
        .accessibilityLabel(label)
        .help(label)
    }

    private func periodLabel(_ interval: DateInterval, calendar: Calendar) -> String {
        switch period {
        case .day:
            interval.start.formatted(.dateTime.month(.wide).day().year())
        case .week:
            if let last = calendar.date(byAdding: .day, value: -1, to: interval.end) {
                "\(interval.start.formatted(.dateTime.month(.abbreviated).day())) – \(last.formatted(.dateTime.month(.abbreviated).day().year()))"
            } else {
                interval.start.formatted(date: .abbreviated, time: .omitted)
            }
        case .month:
            interval.start.formatted(.dateTime.month(.wide).year())
        }
    }

    private func dailyChart(_ days: [FocusHistorySummary.Day]) -> some View {
        let highest = max(1, days.map(\.seconds).max() ?? 0)
        return VStack(alignment: .leading, spacing: 5) {
            Text("Daily focus")
                .font(.caption)
                .foregroundStyle(muted)
            HStack(alignment: .bottom, spacing: days.count > 7 ? 2 : 5) {
                ForEach(days) { day in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(day.seconds > 0 ? mint : line)
                        .frame(height: max(2, 46 * day.seconds / highest))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 46, alignment: .bottom)
            HStack {
                Text(days.first?.date.formatted(.dateTime.month(.abbreviated).day()) ?? "")
                Spacer()
                Text(days.last?.date.formatted(.dateTime.month(.abbreviated).day()) ?? "")
            }
            .font(.caption)
            .foregroundStyle(muted)
        }
        .accessibilityHidden(true)
    }

    private func sessionLog(_ summary: FocusHistorySummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Sessions")
                .font(.system(.headline, design: .serif, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Button("Clear history", role: .destructive) { confirmingClear = true }
                .disabled(!canClear || sessions.isEmpty)
            if summary.count == 0 {
                Text(sessions.isEmpty ? "Completed focus sessions will appear here." : "No completed sessions in this period.")
                    .font(.subheadline)
                    .foregroundStyle(muted)
                    .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(summary.days.reversed().filter { !$0.sessions.isEmpty }) { day in
                        if period != .day {
                            ViewThatFits(in: .horizontal) {
                                HStack {
                                    dayLabel(day)
                                    Spacer(minLength: 8)
                                    Text(focusDuration(day.seconds))
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    dayLabel(day)
                                    Text(focusDuration(day.seconds))
                                }
                            }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(mint)
                            .padding(.top, 12)
                            .padding(.bottom, 8)
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(.isHeader)
                        }
                        ForEach(day.sessions) { session in
                            Rectangle().fill(line).frame(height: 1)
                            HStack {
                                Text(session.finishedAt.formatted(.dateTime.hour().minute()))
                                Spacer()
                                Text(focusDuration(session.seconds))
                                    .monospacedDigit()
                            }
                            .font(.footnote)
                            .padding(.vertical, 10)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }

    private func dayLabel(_ day: FocusHistorySummary.Day) -> some View {
        Text(day.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
    }

    private func focusDuration(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }
}

private struct DurationSettings: View {
    @Environment(\.dismiss) private var dismiss
    #if os(macOS)
    @EnvironmentObject private var macFocus: MacFocus
    @State private var configuringMacFocus = false
    #endif
    @State private var focusMinutes: String
    @State private var breakMinutes: String
    @State private var focusSound: FocusSound
    let save: (TimerSettings, FocusSound) -> Void

    init(settings: TimerSettings, focusSound: FocusSound, save: @escaping (TimerSettings, FocusSound) -> Void) {
        _focusMinutes = State(initialValue: String(settings.focusMinutes))
        _breakMinutes = State(initialValue: String(settings.breakMinutes))
        _focusSound = State(initialValue: focusSound)
        self.save = save
    }

    private var validSettings: TimerSettings? {
        guard let focus = Int(focusMinutes), let rest = Int(breakMinutes) else { return nil }
        let candidate = TimerSettings(focusMinutes: focus, breakMinutes: rest)
        return candidate.isValid ? candidate : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Timer settings")
                .font(.system(.title, design: .serif, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 14) {
                durationField("Focus minutes", value: $focusMinutes, range: TimerSettings.focusRange)
                durationField("Break minutes", value: $breakMinutes, range: TimerSettings.breakRange)
                Picker("Focus sound", selection: $focusSound) {
                    ForEach(FocusSound.allCases, id: \.self) { sound in
                        Text(sound.title).tag(sound)
                    }
                }
                .pickerStyle(.menu)
                #if os(macOS)
                HStack {
                    Text("Mac Focus")
                    Spacer()
                    Button(macFocus.shortcuts == nil ? "Set Up…" : "Configure…") {
                        configuringMacFocus = true
                    }
                    .accessibilityLabel("Configure Mac Focus")
                }
                #endif
            }
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button {
                    guard let settings = validSettings else { return }
                    save(settings, focusSound)
                    dismiss()
                } label: {
                    Text("Save")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 18)
                        .frame(minHeight: 34)
                        .foregroundStyle(ink)
                        .background(mint, in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(TimerButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(validSettings == nil)
            }
        }
        .padding(24)
        .frame(minWidth: 300, maxWidth: 420)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(panel.ignoresSafeArea())
        .foregroundStyle(paper)
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .sheet(isPresented: $configuringMacFocus) {
            MacFocusSettings(focus: macFocus)
        }
        #endif
    }

    private func durationField(_ title: String, value: Binding<String>, range: ClosedRange<Int>) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.medium))
                Text("\(range.lowerBound)–\(range.upperBound) min")
                    .font(.caption)
                    .foregroundStyle(muted)
            }
            Spacer()
            TextField(title, text: value)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 69)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
        }
    }
}

private extension View {
    func card() -> some View {
        background(panel, in: RoundedRectangle(cornerRadius: 21))
            .overlay { RoundedRectangle(cornerRadius: 21).strokeBorder(line).allowsHitTesting(false) }
    }
}
