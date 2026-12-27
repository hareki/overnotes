import Foundation

extension Date {
    /// The day as Notes' own list writes it: Today, Yesterday, a weekday within the
    /// past week, or else the date.
    public func relativeDay(to now: Date = .now, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: self), to: calendar.startOfDay(for: now)).day ?? 0
        let format = FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        switch days {
        case ...1:
            let formatter = RelativeDateTimeFormatter()
            formatter.locale = locale
            formatter.dateTimeStyle = .named
            formatter.formattingContext = .beginningOfSentence
            // A clock that runs ahead elsewhere can date a note into tomorrow.
            return formatter.localizedString(from: DateComponents(day: -max(days, 0)))
        case 2...6: return formatted(format.weekday(.wide))
        default: return formatted(format.year().month(.defaultDigits).day())
        }
    }
}
