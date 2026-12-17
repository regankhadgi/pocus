import Foundation

enum FocusHistoryPeriod: String, CaseIterable {
    case day = "Day"
    case week = "Week"
    case month = "Month"

    var component: Calendar.Component {
        switch self {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        }
    }

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        calendar.firstWeekday = 2
        return calendar
    }

    func interval(containing date: Date, calendar: Calendar) -> DateInterval {
        calendar.dateInterval(of: component, for: date) ?? DateInterval(start: date, duration: 0)
    }
}

struct FocusHistorySummary {
    struct Day: Identifiable {
        let date: Date
        let sessions: [FocusSession]
        var id: Date { date }
        var seconds: TimeInterval { sessions.reduce(0) { $0 + $1.seconds } }
    }

    let interval: DateInterval
    let days: [Day]
    let seconds: TimeInterval
    let count: Int

    init(sessions: [FocusSession], interval: DateInterval, calendar: Calendar) {
        self.interval = interval
        let completed = sessions.filter { $0.finishedAt >= interval.start && $0.finishedAt < interval.end }
        seconds = completed.reduce(0) { $0 + $1.seconds }
        count = completed.count

        let byDay = Dictionary(grouping: completed) { calendar.startOfDay(for: $0.finishedAt) }
        var days = [Day]()
        var date = interval.start
        while date < interval.end {
            days.append(Day(date: date, sessions: byDay[date] ?? []))
            guard let next = calendar.date(byAdding: .day, value: 1, to: date) else { break }
            let nextDay = calendar.startOfDay(for: next)
            guard nextDay > date else { break }
            date = nextDay
        }
        self.days = days
    }
}
