import Foundation

/// The parts of an official recall notice that are needed to match and show it.
struct Recall: Codable, Equatable, Identifiable {
    var id: Int
    var date: String
    var title: String
    var url: String
    var companies: [String]
    var products: [String]
    /// Model numbers are usually only in the description, so its words are kept.
    var details: String
}

enum RecallFeed {
    private struct Entry: Decodable {
        struct Named: Decodable { var Name: String? }
        struct Item: Decodable {
            var name: String?
            var model: String?
            var kind: String?
            enum CodingKeys: String, CodingKey { case name = "Name", model = "Model", kind = "Type" }
        }
        var RecallID: Int
        var RecallDate: String?
        var Title: String?
        var Description: String?
        var URL: String?
        var Products: [Item]?
        var Manufacturers: [Named]?
        var Importers: [Named]?
        var Distributors: [Named]?
    }

    /// Reads the US Consumer Product Safety Commission's public list.
    static func decode(_ data: Data) throws -> [Recall] {
        try JSONDecoder().decode([Entry].self, from: data).compactMap { entry in
            guard let title = entry.Title, let url = entry.URL, url.hasPrefix("https://") || url.hasPrefix("http://") else { return nil }
            let products = entry.Products ?? []
            // Retailers are left out: a store selling one recalled product says nothing about the others.
            let companies = ((entry.Manufacturers ?? []) + (entry.Importers ?? []) + (entry.Distributors ?? [])).compactMap(\.Name)
            return Recall(
                id: entry.RecallID, date: String((entry.RecallDate ?? "").prefix(10)), title: title,
                url: url.replacingOccurrences(of: "http://", with: "https://"), companies: companies,
                products: products.compactMap(\.name) + products.compactMap(\.kind).filter { !$0.isEmpty },
                details: ([entry.Description ?? ""] + products.compactMap(\.model)).joined(separator: " ")
            )
        }
    }
}

enum RecallMatcher {
    enum Strength: Int, Comparable {
        /// Same brand and kind of product.
        case possible
        /// The model number itself is named.
        case model
        static func < (a: Strength, b: Strength) -> Bool { a.rawValue < b.rawValue }
    }

    /// Never says a product is recalled. It finds notices worth reading.
    static func strength(name: String, brand: String, model: String, recall: Recall) -> Strength? {
        let headline = ([recall.title] + recall.products).joined(separator: " ")
        let notice = headline + " " + recall.companies.joined(separator: " ")
        let brand = brand.trimmingCharacters(in: .whitespaces)
        let sameBrand = brand.isEmpty ? recall.companies.contains { company in shortName(company).map { contains($0, in: name) } ?? false }
            : contains(brand, in: notice)
        // Most notices stop here, before the slower word comparison.
        guard sameBrand || (brand.isEmpty && !plain(model).isEmpty) else { return nil }
        let shared = !words(name, without: brand + " " + recall.companies.joined(separator: " ")).isDisjoint(with: words(headline, without: ""))

        let code = plain(model)
        if code.count >= 4, code.contains(where: \.isNumber), codes(recall.details + " " + headline).contains(code), sameBrand || (brand.isEmpty && shared) {
            return .model
        }
        return sameBrand && shared ? .possible : nil
    }

    /// Without a brand or a model number there is little to go on.
    static func canCheck(brand: String, model: String) -> Bool {
        !brand.trimmingCharacters(in: .whitespaces).isEmpty || plain(model).count >= 4
    }

    private static func contains(_ phrase: String, in text: String) -> Bool {
        phrase.count >= 2 && text.range(of: phrase, options: .caseInsensitive) != nil && ReceiptParser.has("(?<![A-Za-z0-9])" + NSRegularExpression.escapedPattern(for: phrase) + "(?![A-Za-z0-9])", text)
    }

    /// "Acme Home Products Inc., of Ohio" is known to buyers as "Acme".
    private static func shortName(_ company: String) -> String? {
        let first = company.split(whereSeparator: { ",(".contains($0) }).first.map(String.init) ?? company
        let kept = first.split(separator: " ").map(String.init).prefix { !legal.contains($0.lowercased().filter(\.isLetter)) }
        guard let lead = kept.first, lead.count >= 4, !common.contains(lead.lowercased()) else { return nil }
        return lead
    }

    private static let legal: Set<String> = ["inc", "llc", "ltd", "co", "corp", "corporation", "company", "limited", "of", "usa", "gmbh", "home", "products", "group", "international", "brands"]
    private static let common: Set<String> = ["home", "american", "general", "global", "north", "south", "east", "west", "great", "best", "first", "world", "national", "united", "shenzhen", "guangzhou", "hangzhou", "ningbo", "dongguan", "zhejiang"]
    private static let filler: Set<String> = [
        "recall", "recalled", "recalling", "hazard", "risk", "injury", "death", "sold", "exclusively", "online", "with", "from", "that", "violate", "violation", "federal", "mandatory",
        "standard", "serious", "remedy", "announced", "reannounce", "expand", "product", "unit", "and", "the", "for", "due", "amazon", "walmart", "target", "costco", "fire", "burn", "shock", "electric",
        "black", "white", "blue", "small", "large", "mini", "pack", "inch", "model", "series", "other", "adult", "children", "kid", "power", "set",
    ]

    private static func words(_ text: String, without other: String) -> Set<String> {
        func split(_ text: String) -> [String] {
            text.lowercased().split { !$0.isLetter }.map(String.init).filter { $0.count >= 3 }.map(singular)
        }
        return Set(split(text)).subtracting(split(other)).subtracting(filler)
    }

    private static func singular(_ word: String) -> String {
        if word.count > 4, word.hasSuffix("ies") { return word.dropLast(3) + "y" }
        if word.count > 4, ["ches", "shes", "xes", "sses"].contains(where: word.hasSuffix) { return String(word.dropLast(2)) }
        return word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") ? String(word.dropLast()) : word
    }

    private static func plain(_ text: String) -> String { text.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) } }

    private static func codes(_ text: String) -> Set<String> {
        Set(text.split { $0.isWhitespace || ",;:()\"/".contains($0) }.map { plain(String($0)) })
    }
}
