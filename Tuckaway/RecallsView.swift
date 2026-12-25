import SwiftData
import SwiftUI

/// Keeps a copy of the official recall list and compares it on the phone. Only the public list is
/// downloaded. Nothing about what the person owns is sent.
@MainActor
@Observable
final class RecallStore {
    static let shared = RecallStore()
    static let onKey = "recallsOn"
    private static let checkedKey = "recallsChecked"
    private static let hiddenKey = "recallsHidden"
    private static let yearsBack = 5

    struct Match: Identifiable {
        var id: String { "\(item.id)-\(recall.id)" }
        var item: OwnedItem
        var recall: Recall
        var strength: RecallMatcher.Strength
    }

    /// What a comparison depends on. Products with the same details share an answer.
    struct Product: Hashable {
        var name: String
        var brand: String
        var model: String
        init(_ item: OwnedItem) { (name, brand, model) = (item.name, item.brand, item.modelNumber) }
    }

    /// Changes whenever something needs comparing again.
    struct Work: Hashable {
        var products: Set<Product>
        var newest: Date?
        var isOn: Bool
    }

    private(set) var recalls: [Recall] = []
    private(set) var isUpdating = false
    private(set) var failed = false
    private(set) var checked: Date?
    private var hidden = Set(UserDefaults.standard.stringArray(forKey: hiddenKey) ?? [])
    private var answers: [Product: [(Recall, RecallMatcher.Strength)]] = [:]

    private static let file = URL.applicationSupportDirectory.appending(path: "recalls.json")

    private init() {
        guard ProcessInfo.processInfo.environment["TUCKAWAY_IN_MEMORY"] == nil else { return }
        if let data = try? Data(contentsOf: Self.file), let saved = try? JSONDecoder().decode([Recall].self, from: data) {
            recalls = saved
            checked = UserDefaults.standard.object(forKey: Self.checkedKey) as? Date
        }
    }

    var isOn: Bool { UserDefaults.standard.bool(forKey: Self.onKey) }

    /// Every three days is enough: notices come out weekly.
    func updateIfNeeded() {
        guard isOn, checked.map({ Date().timeIntervalSince($0) > 3 * 86_400 }) ?? true else { return }
        Task { await update() }
    }

    func update() async {
        guard !isUpdating else { return }
        isUpdating = true
        failed = false
        defer { isUpdating = false }
        #if DEBUG
        if ProcessInfo.processInfo.environment["TUCKAWAY_SAMPLE"] != nil {
            recalls = [Recall(id: 1, date: "2026-12-17", title: "Brewline Recalls Electric Kettles Due to Burn Hazard", url: "https://www.cpsc.gov/Recalls",
                              companies: ["Brewline Home Products Inc."], products: ["Electric Kettles"], details: "Model BK-1200")]
            answers = [:]
            checked = Date()
            return
        }
        #endif
        let calendar = Calendar.current
        // The first time covers five years. Later ones overlap by a month, because notices can be posted late.
        let start = checked.flatMap { recalls.isEmpty ? nil : calendar.date(byAdding: .month, value: -1, to: $0) }
            ?? calendar.date(byAdding: .year, value: -Self.yearsBack, to: Date()) ?? Date()
        do {
            var found: [Int: Recall] = Dictionary(recalls.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
            var from = start
            while from <= Date() {
                let to = calendar.date(byAdding: .month, value: 6, to: from) ?? Date()
                for recall in try await Self.download(from: from, through: to) { found[recall.id] = recall }
                from = to
            }
            recalls = found.values.sorted { $0.date > $1.date }
            answers = [:]
            checked = Date()
            try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try JSONEncoder().encode(recalls).write(to: Self.file, options: .atomic)
            UserDefaults.standard.set(checked, forKey: Self.checkedKey)
        } catch {
            failed = true
        }
    }

    private nonisolated static func download(from: Date, through: Date) async throws -> [Recall] {
        var address = URLComponents(string: "https://www.saferproducts.gov/RestWebServices/Recall")!
        address.queryItems = [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "RecallDateStart", value: CSV.day(from, Calendar(identifier: .gregorian))),
            URLQueryItem(name: "RecallDateEnd", value: CSV.day(through, Calendar(identifier: .gregorian))),
        ]
        let (data, response) = try await URLSession.shared.data(from: address.url!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try RecallFeed.decode(data)
    }

    func work(for items: [OwnedItem]) -> Work { Work(products: Set(items.map(Product.init)), newest: checked, isOn: isOn) }

    /// Compares away from the screen, because there are thousands of notices. Each product is compared once.
    func compare(_ work: Work) async {
        let new = work.products.filter { answers[$0] == nil }
        guard work.isOn, !recalls.isEmpty, !new.isEmpty else { return }
        let (list, stamp) = (recalls, checked)
        let found = await Task.detached(priority: .utility) { () -> [Product: [(Recall, RecallMatcher.Strength)]] in
            var found: [Product: [(Recall, RecallMatcher.Strength)]] = [:]
            for product in new {
                var hits: [(Recall, RecallMatcher.Strength)] = []
                for recall in list {
                    let strength = RecallMatcher.strength(name: product.name, brand: product.brand, model: product.model, recall: recall)
                    if let strength { hits.append((recall, strength)) }
                }
                found[product] = hits
            }
            return found
        }.value
        // A newer list arrived meanwhile, so these answers are out of date.
        guard stamp == checked else { return }
        answers.merge(found) { _, new in new }
    }

    func matches(for items: [OwnedItem]) -> [Match] {
        guard isOn, !recalls.isEmpty else { return [] }
        var found: [Match] = []
        for item in items where !item.isReturned && item.retiredOn == nil {
            for (recall, strength) in answers[Product(item)] ?? [] {
                let match = Match(item: item, recall: recall, strength: strength)
                if !hidden.contains(match.id) { found.append(match) }
            }
        }
        return found.sorted { (first: Match, second: Match) -> Bool in
            if first.strength != second.strength { return first.strength > second.strength }
            return first.recall.date > second.recall.date
        }
    }

    func hide(_ match: Match) {
        hidden.insert(match.id)
        UserDefaults.standard.set(Array(hidden), forKey: Self.hiddenKey)
    }
}

extension View {
    func checksRecalls(for items: [OwnedItem]) -> some View {
        let work = RecallStore.shared.work(for: items)
        return task(id: work) { await RecallStore.shared.compare(work) }
    }
}

struct RecallsView: View {
    @Query private var items: [OwnedItem]
    @AppStorage(RecallStore.onKey) private var isOn = false
    @Environment(\.openURL) private var openURL
    private let store = RecallStore.shared

    var body: some View {
        let owned = items.filter { !$0.isReturned && $0.retiredOn == nil }
        let matches = isOn ? store.matches(for: owned) : []
        let vague = owned.filter { !RecallMatcher.canCheck(brand: $0.brand, model: $0.modelNumber) }
        List {
            Section {
                Toggle("Check for recalls", isOn: $isOn)
                    .onChange(of: isOn) { if isOn { store.updateIfNeeded() } }
                if isOn {
                    if store.isUpdating {
                        HStack { Text("Getting the latest list"); Spacer(); ProgressView() }
                    } else {
                        LabeledContent("Last updated", value: store.checked?.formatted(date: .abbreviated, time: .shortened) ?? "Never")
                        Button("Update now") { Task { await store.update() } }
                    }
                    if store.failed { Text("The list couldn't be downloaded. Check your connection and try again.").foregroundStyle(Color.soon) }
                }
            } footer: {
                Text("Downloads the public list from the US Consumer Product Safety Commission and compares it on this iPhone. Nothing about what you own is sent. It covers the last 5 years of US consumer products, not cars, food or medicine, and updates when you open the app.")
            }
            if isOn, !matches.isEmpty {
                Section("Worth checking") {
                    ForEach(matches) { match in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(match.item.name).font(.headline)
                            Text(match.strength == .model ? "Your model number appears in this notice." : "Same brand and type of product. Yours may not be included.")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(match.strength == .model ? Color.urgent : .soon)
                            Text(match.recall.title).font(.subheadline)
                            HStack {
                                Button("Read the notice") { if let url = URL(string: match.recall.url) { openURL(url) } }.buttonStyle(.borderedProminent).foregroundStyle(Color.onBrand)
                                Button("Not mine") { store.hide(match) }.buttonStyle(.bordered)
                            }
                            .font(.subheadline)
                        }
                        .padding(.vertical, 4)
                    }
                }
            } else if isOn, store.checked != nil, !store.isUpdating {
                Section { Label("Nothing found for your items", systemImage: "checkmark.circle").foregroundStyle(Color.brand) } footer: {
                    Text("This is a helper, not a guarantee. You can search every recall at cpsc.gov.")
                }
            }
            if isOn, !vague.isEmpty {
                Section {
                    ForEach(vague.prefix(20)) { item in NavigationLink(value: item) { Text(item.name) } }
                } header: {
                    Text("Add a brand or model number")
                } footer: {
                    Text("These can't be checked properly without one.")
                }
            }
        }
        .checksRecalls(for: owned)
        .navigationTitle("Recalls")
        .navigationBarTitleDisplayMode(.inline)
    }
}
