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

/// One meaning for each color, everywhere: red is days away, orange is worth planning for.
enum Urgency {
    static func color(_ days: Int, soonWithin: Int) -> Color {
        days < 0 ? .secondary : days <= 3 ? .urgent : days <= soonWithin ? .soon : .brand
    }

    static let returnSoon = 10
    static let warrantySoon = 30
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
                self.init(kind: .returnWindow, text: "Return: \(DeadlineMath.countdown(days).lowercased())", icon: "arrow.uturn.backward.circle.fill", color: Urgency.color(days, soonWithin: Urgency.returnSoon), deadline: date)
                return
            }
        }
        if let date = item.warrantyEnds {
            let days = DeadlineMath.daysLeft(until: date)
            if days >= 0 {
                self.init(kind: .warranty, text: "Warranty: \(DeadlineMath.countdown(days).lowercased())", icon: "checkmark.shield.fill", color: Urgency.color(days, soonWithin: Urgency.warrantySoon), deadline: date)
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

extension ItemCategory {
    var tint: Color {
        switch self {
        case .electronics: return Color(light: 0x2F5FA8, dark: 0x8DB4F0)
        case .appliances: return Color(light: 0x0F6B5C, dark: 0x5FD3BC)
        case .furniture: return Color(light: 0x8A5A2B, dark: 0xDDB083)
        case .tools: return Color(light: 0xA04A1E, dark: 0xF0A27A)
        case .clothing: return Color(light: 0x8C3B73, dark: 0xE39BCB)
        case .kitchen: return Color(light: 0xA33B3B, dark: 0xF09C9C)
        case .sports: return Color(light: 0x3E7A2C, dark: 0x9AD486)
        case .toys: return Color(light: 0x6A4BB0, dark: 0xBBA3F0)
        case .vehicle: return Color(light: 0x4A5866, dark: 0xAEBECD)
        case .other: return Color(light: 0x5C6460, dark: 0xB4BDB8)
        }
    }
}

extension SubscriptionCategory {
    var tint: Color {
        switch self {
        case .streaming: return ItemCategory.kitchen.tint
        case .music: return ItemCategory.clothing.tint
        case .software: return ItemCategory.electronics.tint
        case .games: return ItemCategory.toys.tint
        case .news: return ItemCategory.vehicle.tint
        case .fitness: return ItemCategory.sports.tint
        case .storage: return ItemCategory.appliances.tint
        case .shopping: return ItemCategory.furniture.tint
        case .other: return ItemCategory.other.tint
        }
    }
}

/// The service's first letter. Real logos belong to their owners.
struct LetterIcon: View {
    let name: String
    let category: SubscriptionCategory
    var size: CGFloat = 40

    var body: some View {
        Text(name.prefix(1).uppercased())
            .font(.system(size: size * 0.45, weight: .bold, design: .rounded))
            .foregroundStyle(category.tint)
            .frame(width: size, height: size)
            .background(category.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: size * 0.26))
            .accessibilityHidden(true)
    }
}

/// A sheet of receipt paper with a torn lower edge.
struct ReceiptPaper: Shape {
    var tooth: CGFloat = 7

    func path(in rect: CGRect) -> Path {
        let corner: CGFloat = 16
        let count = max(1, Int((rect.width / (tooth * 2)).rounded()))
        let step = rect.width / CGFloat(count)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY - tooth))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + corner))
        path.addQuadCurve(to: CGPoint(x: rect.minX + corner, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - corner, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + corner), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - tooth))
        for index in 0..<count {
            let right = rect.maxX - CGFloat(index) * step
            path.addLine(to: CGPoint(x: right - step / 2, y: rect.maxY))
            path.addLine(to: CGPoint(x: right - step, y: rect.maxY - tooth))
        }
        path.closeSubpath()
        return path
    }
}

struct DashedLine: View {
    var body: some View {
        Line().stroke(Color.secondary.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [4, 4])).frame(height: 1).accessibilityHidden(true)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.move(to: CGPoint(x: 0, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
        }
    }
}

struct CategoryIcon: View {
    let category: ItemCategory
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: category.icon)
            .font(.system(size: size * 0.45, weight: .medium))
            .foregroundStyle(category.tint)
            .frame(width: size, height: size)
            .background(category.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: size * 0.26))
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
                HStack(alignment: .firstTextBaseline) {
                    Text(item.name).font(.headline).lineLimit(2)
                    Spacer(minLength: 8)
                    if let price = item.priceText {
                        Text(price).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 5) {
                    Image(systemName: coverage.icon)
                    Text(coverage.text)
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(coverage.color)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
