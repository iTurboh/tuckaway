import SwiftData
import SwiftUI

struct JobsView: View {
    @Query(sort: \Job.createdAt, order: .reverse) private var jobs: [Job]
    @State private var adding = false

    var body: some View {
        List {
            section("Open", jobs.filter { !$0.isClosed })
            section("Closed", jobs.filter(\.isClosed))
        }
        .overlay {
            if jobs.isEmpty {
                ContentUnavailableView {
                    Label("No jobs yet", systemImage: "person.crop.rectangle")
                } description: {
                    Text("Add a job, then choose it when you save a receipt to see what each one costs.")
                } actions: {
                    Button("Add a job") { adding = true }.buttonStyle(.borderedProminent).foregroundStyle(Color.onBrand)
                }
            }
        }
        .navigationTitle("Jobs and clients")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("New job", systemImage: "plus") { adding = true } }
        .sheet(isPresented: $adding) { JobEditor(job: nil) }
    }

    @ViewBuilder
    private func section(_ title: String, _ jobs: [Job]) -> some View {
        if !jobs.isEmpty {
            Section(title) {
                ForEach(jobs) { job in
                    NavigationLink(value: job) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(job.name).font(.headline)
                                if !job.client.isEmpty { Text(job.client).font(.subheadline).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            Text(Receipt.totalText(job.expenses)).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}

struct JobEditor: View {
    let job: Job?
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var client: String
    @State private var notes: String

    init(job: Job?) {
        self.job = job
        _name = State(initialValue: job?.name ?? "")
        _client = State(initialValue: job?.client ?? "")
        _notes = State(initialValue: job?.notes ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Job name", text: $name)
                TextField("Client", text: $client)
                TextField("Notes", text: $notes, axis: .vertical)
            }
            .navigationTitle(job == nil ? "New job" : "Edit job")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let entry = job ?? Job()
                        if job == nil { context.insert(entry) }
                        entry.name = name.trimmingCharacters(in: .whitespaces)
                        entry.client = client.trimmingCharacters(in: .whitespaces)
                        entry.notes = notes
                        context.saveOrReport()
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

struct JobDetailView: View {
    let job: Job
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var confirmDelete = false

    var body: some View {
        if job.isDeleted || job.modelContext == nil {
            Color(.systemGroupedBackground).ignoresSafeArea()
        } else {
            details
        }
    }

    private var details: some View {
        let expenses = job.expenses
        return List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(job.name).font(.title2.weight(.bold))
                    if !job.client.isEmpty { Text(job.client).foregroundStyle(.secondary) }
                }
                if !job.notes.isEmpty { Text(job.notes) }
            }
            Section {
                LabeledContent("Spent", value: Receipt.totalText(expenses))
                if !job.trips.isEmpty { LabeledContent("Driven", value: Trip.distanceText(job.trips)) }
                LabeledContent("To charge the client", value: Receipt.totalText(job.billable))
            }
            Section("Receipts") {
                if expenses.isEmpty { Text("Choose this job when you save a business receipt.").foregroundStyle(.secondary) }
                ForEach(expenses) { receipt in NavigationLink(value: receipt) { ExpenseRow(receipt: receipt) } }
            }
            Section {
                if !expenses.isEmpty || !job.trips.isEmpty { NavigationLink { ExportView(job: job) } label: { Label("Export this job", systemImage: "square.and.arrow.up") } }
                Button(job.isClosed ? "Reopen job" : "Close job", systemImage: job.isClosed ? "arrow.uturn.backward" : "checkmark.circle") {
                    job.isClosed.toggle()
                    context.saveOrReport()
                }
                Button("Delete job", systemImage: "trash", role: .destructive) { confirmDelete = true }.foregroundStyle(Color.urgent)
            }
        }
        .navigationTitle("Job")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Edit") { editing = true } }
        .sheet(isPresented: $editing) { JobEditor(job: job) }
        .confirmationDialog("Delete this job?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                dismiss()
                for receipt in job.receipts { receipt.isBillable = false }
                context.delete(job)
                context.saveOrReport()
            }
        } message: {
            Text("Its receipts and trips are kept, without a job.")
        }
    }
}
