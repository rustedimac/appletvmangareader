import Foundation

/// A column of the Mac's tables (docs/MAC.md, "Tables").
public enum MacColumn: String, Hashable, Sendable {
    /// The place in a list's own order.
    case number
    case title, author, unread, lastRead, added, type, server
    // History and Updates
    case series, read, new, arrived, likely
    // Bookmarks
    case chapter, page, note
    // Downloads
    case chapters, size, status
    // Word List
    case word, reading, meaning, from

    /// Of a page of covers.
    public static let covers: [MacColumn] = [.number, .title, .author, .unread, .lastRead, .added, .type, .server]

    public var title: String {
        switch self {
        case .number: "#"
        case .lastRead: "Last Read"
        case .arrived: "When"
        default: rawValue.prefix(1).uppercased() + rawValue.dropFirst()
        }
    }

    /// The gap to the next column is part of it.
    var minimum: CGFloat {
        switch self {
        case .number: 36
        case .title, .series: 200
        case .word: 140
        case .author, .server, .chapter, .new, .reading, .read: 120
        case .note, .meaning, .from: 140
        case .status: 160
        case .unread, .page: 72
        case .size: 76
        case .chapters: 100
        case .lastRead, .added, .arrived, .likely: 112
        case .type: 88
        }
    }

    /// Its part of the room that's left.
    private var share: CGFloat {
        switch self {
        case .title, .series, .meaning, .note: 0.7
        case .author, .new, .chapter, .word, .from, .status: 0.3
        default: 0
        }
    }

    /// A date or a number starts with the newest or the most.
    public var startsAscending: Bool {
        switch self {
        case .unread, .lastRead, .added, .read, .new, .arrived, .chapters, .size: false
        default: true
        }
    }

    /// The columns that fit and how wide each is, for the header and the rows
    /// alike. Without room the last goes first; the number and the first name
    /// always stay.
    public static func layout(_ columns: [MacColumn], in width: CGFloat) -> [(column: MacColumn, width: CGFloat)] {
        var shown = columns
        let stays = shown.first == .number ? 2 : 1
        while shown.count > stays, shown.reduce(0, { $0 + $1.minimum }) > width { shown.removeLast() }
        let spare = max(0, width - shown.reduce(0) { $0 + $1.minimum })
        let shares = max(0.7, shown.reduce(0) { $0 + $1.share })
        return shown.map { ($0, $0.minimum + spare * $0.share / shares) }
    }
}

/// What a table draws, one under the other.
public enum TableLine<Row: Identifiable>: Identifiable {
    case heading(String)
    /// `index`: counted without the headings.
    case row(Row, index: Int)

    public enum ID: Hashable {
        case heading(String)
        case row(Row.ID)
    }

    public var id: ID {
        switch self {
        case .heading(let title): .heading(title)
        case .row(let row, _): .row(row.id)
        }
    }

    /// `rows` in the order they come. `day`: what they're sorted by, when that is
    /// a day; they stand under Today, Yesterday, Last 7 Days and Earlier then.
    public static func make(_ rows: [Row], day: ((Row) -> Date)? = nil, now: Date = Date(), calendar: Calendar = .current) -> [TableLine] {
        var lines: [TableLine] = [], last: String?
        for (index, row) in rows.enumerated() {
            if let day {
                let heading = TableDay.heading(day(row), now: now, calendar: calendar)
                if heading != last { lines.append(.heading(heading)) }
                last = heading
            }
            lines.append(.row(row, index: index))
        }
        return lines
    }
}

/// A day as every table says it.
public enum TableDay {
    /// Days from `date` to `now`.
    private static func age(_ date: Date, _ now: Date, _ calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
    }

    public static func heading(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        switch age(date, now, calendar) {
        case ...0: "Today"
        case 1: "Yesterday"
        case 2...6: "Last 7 Days"
        default: "Earlier"
        }
    }

    /// "Today", "Yesterday", "Monday", "Dec 3", and with the year from another one.
    /// `underHeading`: the first two are said there already, so the time.
    public static func text(_ date: Date, underHeading: Bool = false, now: Date = Date(), calendar: Calendar = .current) -> String {
        switch age(date, now, calendar) {
        case 0...1 where underHeading: return date.formatted(date: .omitted, time: .shortened)
        case 0: return "Today"
        case 1: return "Yesterday"
        case 2...6: return date.formatted(.dateTime.weekday(.wide))
        default:
            let day = Date.FormatStyle.dateTime.month(.abbreviated).day()
            return date.formatted(calendar.isDate(date, equalTo: now, toGranularity: .year) ? day : day.year())
        }
    }
}
