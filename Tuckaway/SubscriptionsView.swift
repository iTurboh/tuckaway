import SwiftData
import SwiftUI

struct SubscriptionsView: View {
    @Query private var everyOne: [TrackedSubscription]
    @AppStorage(Space.businessOnKey) private var businessOn = false
    @AppStorage(Space.currentKey) private var spaceRaw = ""

    private var space: Space { businessOn ? Space(rawValue: spaceRaw) ?? .everything : .everything }
    private var all: [TrackedSubscription] { everyOne.filter { space.shows(isBusiness: $0.isBusiness) } }

    @State private var adding = false
    @State private var yearly = false

    var body: some View {
        let running = all.filter { !$0.isCancelled }.sorted { $0.nextCharge < $1.nextCharge }
        let trials = running.filter(\.isInTrial)
        let paid = running.filter { !$0.isInTrial }
        let cancelled = all.filter(\.isCancelled).sorted { ($0.endsOn ?? .distantPast) > ($1.endsOn ?? .distantPast) }
        NavigationStack {
            Group {
                if all.isEmpty {
                    ContentUnavailableView {
                        Label("No subscriptions yet", systemImage: "arrow.trianglehead.2.clockwise")
                    } description: {
                        Text("Add them from a screenshot, a statement or by hand. You never sign in to anything.")
                    } actions: {
                        Button("Add subscriptions") { adding = true }
                            .buttonStyle(.borderedProminent)
                            .foregroundStyle(Color.onBrand)
                            .controlSize(.large)
                    }
                } else {
                    List {
                        if !running.isEmpty {
                            Section { totals }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                        }
                        section("Free trials", trials)
                        section("Active", paid)
                        section("Cancelled", cancelled)
                    }
                }
            }
            .navigationTitle("Subscriptions")
            .appPages()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { SpaceMenu() }
                ToolbarItem(placement: .primaryAction) {
                    Button("Add subscription", systemImage: "plus") { adding = true }
                }
            }
            .sheet(isPresented: $adding) { AddSubscriptionView(existing: everyOne) }
        }
    }

    private var totals: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Show cost", selection: $yearly) {
                Text("Per month").tag(false)
                Text("Per year").tag(true)
            }
            .pickerStyle(.segmented)
            ForEach(TrackedSubscription.yearlyTotals(all), id: \.currency) { total in
                HStack(alignment: .firstTextBaseline) {
                    Text((yearly ? total.amount : total.amount / 12).formatted(.currency(code: total.currency)))
                        .font(.largeTitle.weight(.bold)).monospacedDigit()
                    Text(yearly ? "a year" : "a month").foregroundStyle(.secondary)
                }
            }
            if all.contains(where: \.isInTrial) {
                Text("Includes free trials at the price they'll charge.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 26)
        .background(Color(.secondarySystemGroupedBackground), in: ReceiptPaper())
        .shadow(color: .black.opacity(0.06), radius: 6, y: 3)
    }

    @ViewBuilder
    private func section(_ title: String, _ entries: [TrackedSubscription]) -> some View {
        if !entries.isEmpty {
            Section(title) {
                ForEach(entries) { entry in
                    NavigationLink(value: entry) { SubscriptionRow(subscription: entry) }
                }
            }
        }
    }
}

struct SubscriptionRow: View {
    let subscription: TrackedSubscription

    private var status: String {
        if let end = subscription.endsOn {
            return DeadlineMath.daysLeft(until: end) >= 0 ? "Usable until \(short(end))" : "Ended \(short(end))"
        }
        return (subscription.isInTrial ? "Trial ends " : "Renews ") + short(subscription.nextCharge)
    }

    private var color: Color {
        if subscription.isCancelled { return .secondary }
        let days = DeadlineMath.daysLeft(until: subscription.nextCharge)
        return subscription.isInTrial ? Urgency.color(days, soonWithin: 7) : days <= 3 ? .soon : .secondary
    }

    var body: some View {
        HStack(spacing: 12) {
            LetterIcon(name: subscription.name, category: subscription.category)
            VStack(alignment: .leading, spacing: 2) {
                Text(subscription.name).font(.headline).lineLimit(1)
                Text(status).font(.subheadline).foregroundStyle(color)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                Text(subscription.priceText).font(.subheadline.weight(.semibold)).monospacedDigit()
                Text(subscription.cycle.suffix).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .opacity(subscription.isCancelled ? 0.65 : 1)
        .accessibilityElement(children: .combine)
    }

    private func short(_ date: Date) -> String {
        let sameYear = Calendar.current.isDate(date, equalTo: Date(), toGranularity: .year)
        return date.formatted(sameYear ? .dateTime.month(.abbreviated).day() : .dateTime.month(.abbreviated).day().year())
    }
}

struct SubscriptionDetailView: View {
    let subscription: TrackedSubscription

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var confirmCancel = false
    @AppStorage(Space.businessOnKey) private var businessOn = false

    var body: some View {
        // The page is still sliding away when it is deleted, and a deleted entry can't be read.
        if subscription.isDeleted || subscription.modelContext == nil {
            Color(.systemGroupedBackground).ignoresSafeArea()
        } else {
            details
        }
    }

    private var details: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    LetterIcon(name: subscription.name, category: subscription.category, size: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(subscription.name).font(.title2.weight(.bold))
                        Text("\(subscription.priceText) \(subscription.cycle.suffix)").foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                if let end = subscription.endsOn {
                    LabeledContent(DeadlineMath.daysLeft(until: end) >= 0 ? "Usable until" : "Ended", value: end.formatted(date: .long, time: .omitted))
                } else {
                    LabeledContent(subscription.isInTrial ? "Trial ends" : "Next charge", value: subscription.nextCharge.formatted(date: .long, time: .omitted))
                    if subscription.cycle != .yearly {
                        LabeledContent("Cost per year", value: subscription.perYear.formatted(.currency(code: subscription.currency)))
                    }
                }
                LabeledContent("Category", value: subscription.category.label)
                if businessOn { LabeledContent("Used for", value: subscription.isBusiness ? "Business" : "Personal") }
                if !subscription.paidWith.isEmpty { LabeledContent("Paid with", value: subscription.paidWith) }
                if !subscription.notes.isEmpty { Text(subscription.notes) }
            }
            Section {
                if let link = subscription.link {
                    Button("Open website", systemImage: "safari") { openURL(link) }
                }
                Button("Open Apple subscriptions", systemImage: "arrow.up.forward.app") {
                    if let url = URL(string: "https://apps.apple.com/account/subscriptions") { openURL(url) }
                }
                if subscription.isCancelled {
                    Button("I subscribed again", systemImage: "arrow.uturn.backward") {
                        subscription.endsOn = nil
                        saved()
                    }
                } else {
                    Button("I cancelled this", systemImage: "xmark.circle") { confirmCancel = true }
                }
                Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }.foregroundStyle(Color.urgent)
            } footer: {
                Text("Tuckaway keeps track, but can't cancel for you. Cancel with the service, or in Apple subscriptions if you pay through Apple.")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Edit") { editing = true } }
        .sheet(isPresented: $editing) {
            SubscriptionEditor(draft: SubscriptionDraft(editing: subscription), title: "Edit subscription") { draft in
                draft.apply(to: subscription)
                saved()
            }
        }
        .confirmationDialog("Already cancelled with \(subscription.name)?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Yes, mark as cancelled") {
                subscription.endsOn = subscription.nextCharge
                saved()
            }
        } message: {
            Text("This only updates Tuckaway. It leaves your totals now, and stays listed until \(subscription.nextCharge.formatted(date: .abbreviated, time: .omitted)).")
        }
        .confirmationDialog("Delete \(subscription.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                dismiss()
                context.delete(subscription)
                saved()
            }
        } message: {
            Text("This removes it from Tuckaway. It doesn't cancel the subscription.")
        }
    }

    private func saved() {
        context.saveOrReport()
        ReminderService.sync()
    }
}
