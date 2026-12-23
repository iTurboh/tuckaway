import Foundation

/// How long a return window or warranty lasts. Lengths are kept as lengths, so correcting the
/// purchase date also moves the deadline.
enum CoverTerm: Equatable, Hashable {
    case none
    case days(Int)
    case months(Int)
    case date(Date)

    func deadline(from start: Date, calendar: Calendar = .current) -> Date? {
        let day = calendar.startOfDay(for: start)
        switch self {
        case .none: return nil
        case .days(let count): return calendar.date(byAdding: .day, value: count, to: day)
        case .months(let count): return calendar.date(byAdding: .month, value: count, to: day)
        case .date(let date): return calendar.startOfDay(for: date)
        }
    }

    var label: String {
        switch self {
        case .none: return "Not set"
        case .days(let count): return count == 1 ? "1 day" : "\(count) days"
        case .months(let count):
            if count % 12 == 0 { return count == 12 ? "1 year" : "\(count / 12) years" }
            return count == 1 ? "1 month" : "\(count) months"
        case .date: return "Until a date"
        }
    }

    // MARK: Storage

    var stored: String {
        switch self {
        case .none: return ""
        case .days(let count): return "d\(count)"
        case .months(let count): return "m\(count)"
        case .date(let date):
            let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
            return "@\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
        }
    }

    init(stored: String) {
        let value = String(stored.dropFirst())
        switch stored.first {
        case "d": self = Int(value).map(CoverTerm.days) ?? .none
        case "m": self = Int(value).map(CoverTerm.months) ?? .none
        case "@":
            let parts = value.split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3,
                  let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
            else { self = .none; return }
            self = .date(date)
        default: self = .none
        }
    }
}

/// Where a deadline came from, so the app never presents a guess as fact.
enum TermSource: String {
    case none, receipt, you

    var label: String? {
        switch self {
        case .none: return nil
        case .receipt: return "Read from the receipt"
        case .you: return "Set by you"
        }
    }
}

enum DeadlineMath {
    /// Whole days from today to the deadline. 0 means today is the last day.
    static func daysLeft(until deadline: Date, today: Date = Date(), calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: today), to: calendar.startOfDay(for: deadline)).day ?? 0
    }

    static func countdown(_ days: Int) -> String {
        switch days {
        case ..<0: return "Ended"
        case 0: return "Last day"
        case 1: return "1 day left"
        case ..<90: return "\(days) days left"
        case ..<730: return "\(days / 30) months left"
        default: return "\(days / 365) years left"
        }
    }
}
