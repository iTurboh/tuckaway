import SwiftUI

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        })
    }

    static let brand = Color(light: 0x0F6B5C, dark: 0x5FD3BC)
    static let onBrand = Color(light: 0xFFFFFF, dark: 0x0C1F1B)
    static let soon = Color(light: 0xA85400, dark: 0xFFB05C)
    static let urgent = Color(light: 0xC42B1C, dark: 0xFF8A7A)
}

/// The one deadline that matters most for an item right now.
struct Coverage {
    enum Kind { case returnWindow, warranty, returned, ended, unknown }

    var kind: Kind
    var text: String
    var icon: String
    var color: Color
    var deadline: Date?

    init(_ item: OwnedItem) {
        if item.isReturned {
            self.init(kind: .returned, text: "Returned", icon: "arrow.uturn.backward", color: .secondary)
            return
        }
        if let date = item.returnBy {
            let days = DeadlineMath.daysLeft(until: date)
            if days >= 0 {
                let color: Color = days <= 3 ? .urgent : days <= 10 ? .soon : .brand
                self.init(kind: .returnWindow, text: "Return: \(DeadlineMath.countdown(days).lowercased())", icon: "arrow.uturn.backward.circle.fill", color: color, deadline: date)
                return
            }
        }
        if let date = item.warrantyEnds {
            let days = DeadlineMath.daysLeft(until: date)
            if days >= 0 {
                self.init(kind: .warranty, text: "Warranty: \(DeadlineMath.countdown(days).lowercased())", icon: "checkmark.shield.fill", color: days <= 30 ? .soon : .brand, deadline: date)
            } else {
                self.init(kind: .ended, text: "Warranty ended", icon: "shield.slash", color: .secondary)
            }
            return
        }
        self.init(kind: .unknown, text: item.returnBy == nil ? "No dates set" : "Return window closed", icon: "calendar.badge.exclamationmark", color: .secondary)
    }

    private init(kind: Kind, text: String, icon: String, color: Color, deadline: Date? = nil) {
        self.kind = kind
        self.text = text
        self.icon = icon
        self.color = color
        self.deadline = deadline
    }
}

struct CategoryIcon: View {
    let category: ItemCategory
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: category.icon)
            .font(.system(size: size * 0.45, weight: .medium))
            .foregroundStyle(Color.brand)
            .frame(width: size, height: size)
            .background(Color.brand.opacity(0.13), in: RoundedRectangle(cornerRadius: size * 0.26))
            .accessibilityHidden(true)
    }
}

struct ItemRow: View {
    let item: OwnedItem

    private var subtitle: String {
        [item.store, item.purchaseDate.formatted(date: .abbreviated, time: .omitted)].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    var body: some View {
        let coverage = Coverage(item)
        HStack(alignment: .top, spacing: 12) {
            CategoryIcon(category: item.category)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).font(.headline).lineLimit(2)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                Label(coverage.text, systemImage: coverage.icon)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(coverage.color)
            }
            Spacer(minLength: 0)
            if let price = item.priceText {
                Text(price).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
