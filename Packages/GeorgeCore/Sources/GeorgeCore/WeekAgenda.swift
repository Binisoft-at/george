import Foundation

/// Today's "This Week" agenda: seven days, each with one mark (done, planned, missed, scheduled or
/// nothing), the workouts of the day and a VoiceOver sentence.
public enum WeekAgenda {
    /// A workout of the week: done, or planned for a day.
    public struct Entry: Equatable, Identifiable, Sendable {
        public enum State: Equatable, Sendable {
            case done, planned
        }

        public var id: UUID
        public var title: String
        /// "U" – shown in the day's mark.
        public var initial: String
        /// The workout's colour ("#RRGGBB"); nil for the kind's.
        public var colorHex: String?
        public var day: Date
        public var state: State

        public init(id: UUID, title: String, initial: String, colorHex: String?, day: Date, state: State) {
            self.id = id
            self.title = title
            self.initial = initial
            self.colorHex = colorHex
            self.day = day
            self.state = state
        }
    }

    public enum Mark: Equatable, Sendable {
        /// Trained that day (wins over anything planned).
        case done
        /// A workout planned for today or later.
        case planned(colorHex: String?, initial: String)
        /// Planned for a day that is over, and not done.
        case missed
        /// Today or later, the program schedules a template that day (not planned yet).
        case scheduled(initial: String)
        case none
    }

    public struct Day: Equatable, Identifiable, Sendable {
        public var date: Date
        public var isToday: Bool
        public var mark: Mark
        /// The day's workouts, done ones first.
        public var entries: [Entry]
        /// Today or later, on a weekday energy often dips.
        public var isLowEnergy: Bool
        /// "Thursday 17, today, planned Upper".
        public var accessibilityText: String

        public init(date: Date, isToday: Bool, mark: Mark, entries: [Entry], isLowEnergy: Bool, accessibilityText: String) {
            self.date = date
            self.isToday = isToday
            self.mark = mark
            self.entries = entries
            self.isLowEnergy = isLowEnergy
            self.accessibilityText = accessibilityText
        }

        public var id: Date { date }
    }

    /// The week from `weekStart`, always seven days.
    /// - `scheduled`: the program's templates by weekday (`Calendar` weekday, 1 = Sunday).
    /// - `lowEnergyWeekdays`: weekdays (1 = Sunday) the energy forecast expects a dip.
    public static func build(weekStart: Date, today: Date, entries: [Entry], scheduled: [Int: (title: String, initial: String, colorHex: String?)],
                             lowEnergyWeekdays: Set<Int>, calendar: Calendar) -> [Day] {
        let start = calendar.startOfDay(for: weekStart)
        let todayStart = calendar.startOfDay(for: today)
        return (0..<7).map { offset in
            let date = calendar.date(byAdding: .day, value: offset, to: start) ?? start.addingTimeInterval(TimeInterval(offset) * 24 * 60 * 60)
            let weekday = calendar.component(.weekday, from: date)
            let isPast = date < todayStart
            let isToday = calendar.isDate(date, inSameDayAs: today)
            let ofDay = entries.filter { calendar.isDate($0.day, inSameDayAs: date) }
            let done = ofDay.filter { $0.state == .done }
            let planned = ofDay.filter { $0.state == .planned }
            let schedule = isPast ? nil : scheduled[weekday]

            let mark: Mark
            var what: String?
            if !done.isEmpty {
                mark = .done
                what = "done " + done.map(\.title).joined(separator: " and ")
            } else if let first = planned.first {
                mark = isPast ? .missed : .planned(colorHex: first.colorHex, initial: first.initial)
                what = (isPast ? "missed " : "planned ") + planned.map(\.title).joined(separator: " and ")
            } else if let schedule {
                mark = .scheduled(initial: schedule.initial)
                what = "scheduled " + schedule.title
            } else {
                mark = .none
            }
            let isLowEnergy = !isPast && lowEnergyWeekdays.contains(weekday)

            var parts = ["\(weekdayName(weekday)) \(calendar.component(.day, from: date))"]
            if isToday { parts.append("today") }
            if let what { parts.append(what) }
            if isLowEnergy { parts.append("energy often dips") }
            return Day(date: date, isToday: isToday, mark: mark, entries: done + planned, isLowEnergy: isLowEnergy,
                       accessibilityText: parts.joined(separator: ", "))
        }
    }

    /// English, whatever the device's language (George's words are English).
    private static func weekdayName(_ weekday: Int) -> String {
        let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        return names.indices.contains(weekday - 1) ? names[weekday - 1] : ""
    }
}
