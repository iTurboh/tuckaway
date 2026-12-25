import Foundation

enum DistanceUnit: String, CaseIterable, Identifiable {
    case miles, kilometers

    var id: String { rawValue }
    var short: String { self == .miles ? "mi" : "km" }

    static var local: DistanceUnit { Locale.current.measurementSystem == .metric ? .kilometers : .miles }

    func text(_ distance: Decimal) -> String {
        "\(distance.formatted(.number.precision(.fractionLength(0...1)))) \(short)"
    }
}

enum MileageRate {
    /// US standard business rates per mile, by the first day each applied. The end is the last day known,
    /// so a year that hasn't been announced has no rate instead of an old one.
    private static let published: [(from: String, through: String, rate: String)] = [
        ("2025-01-01", "2025-12-31", "0.70"),
        ("2026-01-01", "2026-06-30", "0.725"),
        ("2026-07-01", "2026-12-31", "0.76"),
    ]

    static func standard(on date: Date, calendar: Calendar = .current) -> Decimal? {
        let day = CSV.day(date, calendar)
        return published.first { $0.from <= day && day <= $0.through }.flatMap { Decimal(string: $0.rate, locale: Locale(identifier: "en_US_POSIX")) }
    }

    static func key(year: Int) -> String { "mileageRate\(year)" }

    /// The person's own rate for that year if they set one, otherwise the US rate for trips in miles.
    static func rate(on date: Date, unit: DistanceUnit, settings: UserDefaults = .standard, calendar: Calendar = .current) -> Decimal? {
        let own = settings.string(forKey: key(year: calendar.component(.year, from: date)))
            .flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) }
        if let own, own > 0 { return own }
        return unit == .miles ? standard(on: date, calendar: calendar) : nil
    }

    static func amount(_ distance: Decimal, at rate: Decimal) -> Decimal {
        var exact = distance * rate
        var rounded = Decimal()
        NSDecimalRound(&rounded, &exact, 2, .plain)
        return rounded
    }
}

enum VehicleRecordKind: String, CaseIterable, Identifiable {
    case service, repair, tires, fuel, registration, insurance, odometer, other

    var id: String { rawValue }
    var label: String { self == .odometer ? "Odometer reading" : rawValue.capitalized }

    var icon: String {
        switch self {
        case .service: return "wrench.adjustable"
        case .repair: return "hammer"
        case .tires: return "circle.circle"
        case .fuel: return "fuelpump"
        case .registration: return "doc.text"
        case .insurance: return "umbrella"
        case .odometer: return "gauge.with.needle"
        case .other: return "ellipsis.circle"
        }
    }
}
