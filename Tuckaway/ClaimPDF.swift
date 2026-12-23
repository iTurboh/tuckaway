import UIKit

/// A PDF to send with a warranty claim or return: the details first, then each receipt photo.
enum ClaimPDF {
    @MainActor
    static func make(for item: OwnedItem) throws -> URL {
        let metric = Locale.current.measurementSystem == .metric
        let page = metric ? CGRect(x: 0, y: 0, width: 595, height: 842) : CGRect(x: 0, y: 0, width: 612, height: 792)
        let margin: CGFloat = 54
        let fullWidth = page.width - margin * 2

        let data = UIGraphicsPDFRenderer(bounds: page).pdfData { pdf in
            pdf.beginPage()
            var y = margin

            func write(_ text: String, font: UIFont, color: UIColor = .black, indent: CGFloat = 0, limit: CGFloat? = nil) -> CGFloat {
                let width = limit ?? (fullWidth - indent)
                let text = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
                let height = ceil(text.boundingRect(
                    with: CGSize(width: width, height: .greatestFiniteMagnitude),
                    options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil
                ).height)
                if y + height > page.maxY - margin {
                    pdf.beginPage()
                    y = margin
                }
                text.draw(with: CGRect(x: margin + indent, y: y, width: width, height: height), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
                return height
            }

            y += write("Proof of purchase", font: .systemFont(ofSize: 12, weight: .semibold), color: .darkGray) + 4
            y += write(item.name, font: .systemFont(ofSize: 24, weight: .bold)) + 20

            let day = Date.FormatStyle(date: .long, time: .omitted)
            let rows: [(String, String?)] = [
                ("Store", item.store),
                ("Purchase date", item.purchaseDate.formatted(day)),
                ("Price", item.priceText),
                ("Brand", item.brand),
                ("Model number", item.modelNumber),
                ("Serial number", item.serial),
                ("Return by", item.returnBy?.formatted(day)),
                ("Warranty ends", item.warrantyEnds?.formatted(day)),
                ("Notes", item.notes),
            ]
            for (label, value) in rows {
                guard let value, !value.isEmpty else { continue }
                let height = write(value, font: .systemFont(ofSize: 13), indent: 130)
                _ = write(label, font: .systemFont(ofSize: 13), color: .darkGray, limit: 120)
                y += height + 10
            }

            for photo in item.receipt?.orderedPages ?? [] {
                guard let image = UIImage(data: photo.image) else { continue }
                pdf.beginPage()
                let area = page.insetBy(dx: 36, dy: 36)
                let scale = min(area.width / image.size.width, area.height / image.size.height)
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                image.draw(in: CGRect(x: area.midX - size.width / 2, y: area.minY, width: size.width, height: size.height))
            }
        }
        let safeName = item.name.components(separatedBy: CharacterSet.alphanumerics.union(.whitespaces).inverted).joined().prefix(60)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Proof of purchase \(safeName).pdf")
        try data.write(to: url, options: .atomic)
        return url
    }
}
