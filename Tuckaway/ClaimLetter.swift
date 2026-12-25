import Foundation

/// A first draft for the person to edit. It states only what is saved, and leaves clear gaps for the rest.
struct ClaimLetter {
    enum Kind: String, CaseIterable, Identifiable {
        case returning, warranty
        var id: String { rawValue }
        var label: String { self == .returning ? "Return" : "Warranty claim" }
    }

    enum Request: String, CaseIterable, Identifiable {
        case refund, exchange, repair, replacement
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
        static func options(for kind: Kind) -> [Request] { kind == .returning ? [.refund, .exchange] : [.repair, .replacement, .refund] }
    }

    var kind: Kind
    var request: Request
    var product: String
    var brand = ""
    var model = ""
    var serial = ""
    var store = ""
    var purchased: String
    var price: String?
    /// The last day of the return window or warranty.
    var deadline: String?
    var problem = ""
    var hasProof = false

    var subject: String { "\(kind.label): \(product)" }

    var body: String {
        let bought = store.isEmpty ? "on \(purchased)" : "from \(store) on \(purchased)"
        var parts = ["Hello,"]
        let problem = problem.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .returning:
            parts.append("I bought the \(product) \(bought) and would like to return it for \(request == .refund ? "a refund" : "an exchange").")
            if !problem.isEmpty { parts.append("Reason: \(problem)") }
            if let deadline { parts.append("My return window runs until \(deadline).") }
        case .warranty:
            parts.append("I'm making a warranty claim for the \(product) I bought \(bought).")
            parts.append(problem.isEmpty ? "The problem: [describe what's wrong and when it started]" : "The problem: \(problem)")
            if let deadline { parts.append("My records show the warranty runs until \(deadline).") }
            parts.append("I'd like \(request == .refund ? "a refund" : "a \(request.rawValue)").")
        }
        let facts = [("Brand", brand), ("Model", model), ("Serial number", serial), ("Price paid", price ?? "")]
            .filter { !$0.1.isEmpty }.map { "\($0.0): \($0.1)" }
        if !facts.isEmpty { parts.append(facts.joined(separator: "\n")) }
        if hasProof { parts.append("My proof of purchase is attached.") }
        parts.append("Please tell me what you need from me and what happens next.")
        parts.append("Thank you,\n[your name]")
        return parts.joined(separator: "\n\n")
    }
}
