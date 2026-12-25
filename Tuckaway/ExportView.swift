import SwiftData
import SwiftUI

struct ExportView: View {
    private enum Range: String, CaseIterable {
        case thisMonth = "This month", lastMonth = "Last month", thisYear = "This year", lastYear = "Last year", custom = "Choose dates"
    }

    private struct SharedFile: Identifiable {
        let id = UUID()
        let url: URL
    }

    private let job: Job?
    @Environment(\.modelContext) private var context
    @State private var range = Range.thisYear
    @State private var from = ExpensePeriod(.year, containing: Date()).start
    @State private var through = Date()
    @State private var photos = true
    @State private var working = false
    @State private var file: SharedFile?
    @State private var problem = false

    init(job: Job? = nil) {
        self.job = job
        // A job can run across years, so start from its first receipt.
        if let first = ((job?.expenses.map(\.purchaseDate) ?? []) + (job?.trips.map(\.date) ?? [])).min() {
            _range = State(initialValue: .custom)
            _from = State(initialValue: first)
        }
    }

    private var dates: (from: Date, through: Date) {
        func whole(_ period: ExpensePeriod) -> (Date, Date) {
            (period.start, Calendar.current.date(byAdding: .day, value: -1, to: period.end) ?? period.end)
        }
        switch range {
        case .thisMonth: return whole(ExpensePeriod(.month, containing: Date()))
        case .lastMonth: return whole(ExpensePeriod(.month, containing: Date()).moved(by: -1))
        case .thisYear: return whole(ExpensePeriod(.year, containing: Date()))
        case .lastYear: return whole(ExpensePeriod(.year, containing: Date()).moved(by: -1))
        case .custom: return (from, max(from, through))
        }
    }

    var body: some View {
        let dates = dates
        let chosen = (try? ExpenseExport.receipts(in: context, from: dates.from, through: dates.through, job: job)) ?? []
        let trips = (try? ExpenseExport.trips(in: context, from: dates.from, through: dates.through, job: job)) ?? []
        let incomplete = chosen.filter { !$0.missing.isEmpty }.count
        let noPhoto = chosen.filter(\.pages.isEmpty).count
        Form {
            Section {
                Picker("Dates", selection: $range) {
                    ForEach(Range.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                if range == .custom {
                    DatePicker("From", selection: $from, displayedComponents: .date)
                    DatePicker("Through", selection: $through, in: from..., displayedComponents: .date)
                }
                Toggle("Include receipt photos", isOn: $photos)
            } header: {
                if let job { Text(job.name) }
            }
            Section {
                LabeledContent("Receipts", value: "\(chosen.count)")
                LabeledContent("Total", value: Receipt.totalText(chosen))
                if !trips.isEmpty { LabeledContent("Mileage", value: Trip.distanceText(trips)) }
                if incomplete > 0 {
                    Label("\(incomplete) \(incomplete == 1 ? "is" : "are") missing details", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.soon)
                }
                if noPhoto > 0 {
                    Label("\(noPhoto) \(noPhoto == 1 ? "has" : "have") no photo", systemImage: "photo").foregroundStyle(Color.soon)
                }
            }
            Section {
                Button {
                    export(dates)
                } label: {
                    HStack {
                        Text(working ? "Preparing" : "Create export").font(.headline)
                        if working { ProgressView() }
                    }
                    .frame(maxWidth: .infinity, minHeight: 30)
                }
                .disabled(working || (chosen.isEmpty && trips.isEmpty))
            } footer: {
                Text("Makes one zip file with spreadsheets of your expenses, mileage, totals by category\(job == nil ? ", subscriptions and equipment" : "") and the receipt photos. The spreadsheets open in Excel, Numbers and Google Sheets.")
            }
        }
        .navigationTitle(job == nil ? "Export" : "Export job")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $file) { ShareSheet(url: $0.url) }
        .alert("The export couldn't be made", isPresented: $problem) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check that your iPhone has free space, then try again.")
        }
    }

    private func export(_ dates: (from: Date, through: Date)) {
        working = true
        let (from, through, photos, jobID) = (dates.from, dates.through, photos, job?.id)
        Task {
            // A year of photos takes a while, so it happens away from the screen.
            let result = await Task.detached(priority: .userInitiated) { () -> URL? in
                let context = ModelContext(AppData.container)
                let job = jobID.flatMap { id in (try? context.fetch(FetchDescriptor<Job>()))?.first { $0.id == id } }
                if jobID != nil, job == nil { return nil }
                return try? ExpenseExport.make(context: context, from: from, through: through, job: job, photos: photos)
            }.value
            working = false
            if let result { file = SharedFile(url: result) } else { problem = true }
        }
    }
}
