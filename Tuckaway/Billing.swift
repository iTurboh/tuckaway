import Foundation

/// How often a subscription charges.
enum BillingCycle: String, CaseIterable, Identifiable {
    case weekly, monthly, quarterly, halfYearly, yearly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .weekly: return "Weekly"
        case .monthly: return "Monthly"
        case .quarterly: return "Every 3 months"
        case .halfYearly: return "Every 6 months"
        case .yearly: return "Yearly"
        }
    }

    /// For use after a price, as in "$9.99 a month".
    var suffix: String {
        switch self {
        case .weekly: return "a week"
        case .monthly: return "a month"
        case .quarterly: return "every 3 months"
        case .halfYearly: return "every 6 months"
        case .yearly: return "a year"
        }
    }

    var perYear: Decimal {
        switch self {
        case .weekly: return 52
        case .monthly: return 12
        case .quarterly: return 4
        case .halfYearly: return 2
        case .yearly: return 1
        }
    }

    private var step: (Calendar.Component, Int) {
        switch self {
        case .weekly: return (.day, 7)
        case .monthly: return (.month, 1)
        case .quarterly: return (.month, 3)
        case .halfYearly: return (.month, 6)
        case .yearly: return (.year, 1)
        }
    }

    /// The first charge on or after today. Counted from the original date each time, so a
    /// subscription billed on the 31st returns to the 31st after a short month.
    func next(from anchor: Date, today: Date = Date(), calendar: Calendar = .current) -> Date {
        let start = calendar.startOfDay(for: anchor)
        let today = calendar.startOfDay(for: today)
        guard start < today else { return start }
        let (unit, size) = step
        let passed = calendar.dateComponents([unit], from: start, to: today).value(for: unit) ?? 0
        var count = max(0, passed / size - 1)
        while count < 100_000 {
            if let date = calendar.date(byAdding: unit, value: count * size, to: start), date >= today { return date }
            count += 1
        }
        return today
    }

    /// The next few charges, for reminders.
    func upcoming(_ count: Int, from anchor: Date, today: Date = Date(), calendar: Calendar = .current) -> [Date] {
        var dates: [Date] = []
        var day = today
        for _ in 0..<count {
            let date = next(from: anchor, today: day, calendar: calendar)
            dates.append(date)
            day = calendar.date(byAdding: .day, value: 1, to: date) ?? date
        }
        return dates
    }
}

enum SubscriptionCategory: String, CaseIterable, Identifiable {
    case streaming, music, software, games, news, fitness, storage, shopping, other

    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

/// Well-known services, spotted by the names used on screens and bank statements.
struct KnownService {
    var name: String
    var category: SubscriptionCategory
    var pattern: String

    static let all: [KnownService] = [
        .init(name: "Netflix", category: .streaming, pattern: "netflix"),
        .init(name: "Disney+", category: .streaming, pattern: #"disney ?(?:\+|plus)"#),
        .init(name: "Hulu", category: .streaming, pattern: "hulu"),
        .init(name: "HBO Max", category: .streaming, pattern: "hbo ?max"),
        .init(name: "Peacock", category: .streaming, pattern: "peacock"),
        .init(name: "Paramount+", category: .streaming, pattern: #"paramount ?(?:\+|plus)"#),
        .init(name: "Crunchyroll", category: .streaming, pattern: "crunchyroll"),
        .init(name: "YouTube TV", category: .streaming, pattern: "youtube ?tv"),
        .init(name: "YouTube Premium", category: .streaming, pattern: "youtube ?(?:premium|prem)"),
        .init(name: "Prime Video", category: .streaming, pattern: "prime video"),
        .init(name: "Amazon Prime", category: .shopping, pattern: "amazon prime|amzn prime|prime membership"),
        .init(name: "Walmart+", category: .shopping, pattern: #"walmart ?(?:\+|plus)"#),
        .init(name: "Apple TV+", category: .streaming, pattern: #"apple tv ?(?:\+|plus)"#),
        .init(name: "Apple Music", category: .music, pattern: "apple music"),
        .init(name: "Apple One", category: .streaming, pattern: "apple one"),
        .init(name: "Apple Arcade", category: .games, pattern: "apple arcade"),
        .init(name: "Apple Fitness+", category: .fitness, pattern: #"apple fitness ?(?:\+|plus)?"#),
        .init(name: "iCloud+", category: .storage, pattern: "icloud"),
        .init(name: "Spotify", category: .music, pattern: "spotify"),
        .init(name: "Tidal", category: .music, pattern: "tidal"),
        .init(name: "SiriusXM", category: .music, pattern: "sirius ?xm"),
        .init(name: "Audible", category: .music, pattern: "audible"),
        .init(name: "Google One", category: .storage, pattern: "google one"),
        .init(name: "Dropbox", category: .storage, pattern: "dropbox"),
        .init(name: "Microsoft 365", category: .software, pattern: "microsoft ?365|office 365"),
        .init(name: "Adobe", category: .software, pattern: "adobe"),
        .init(name: "ChatGPT", category: .software, pattern: "chatgpt|openai"),
        .init(name: "Claude", category: .software, pattern: "claude|anthropic"),
        .init(name: "GitHub", category: .software, pattern: "github"),
        .init(name: "Canva", category: .software, pattern: "canva"),
        .init(name: "NordVPN", category: .software, pattern: "nord ?vpn"),
        .init(name: "Duolingo", category: .software, pattern: "duolingo"),
        .init(name: "Xbox Game Pass", category: .games, pattern: "game ?pass"),
        .init(name: "PlayStation Plus", category: .games, pattern: "playstation ?plus|ps plus"),
        .init(name: "Nintendo Switch Online", category: .games, pattern: "nintendo switch online"),
        .init(name: "New York Times", category: .news, pattern: "ny ?times|new york times"),
        .init(name: "Strava", category: .fitness, pattern: "strava"),
        .init(name: "Peloton", category: .fitness, pattern: "peloton"),
        .init(name: "Planet Fitness", category: .fitness, pattern: "planet fit(?:ness)?"),
    ]

    static func find(in text: String) -> KnownService? {
        all.first { ReceiptParser.has("(?<![a-z])(?:\($0.pattern))(?![a-z])", text) }
    }
}
