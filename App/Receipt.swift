import SwiftUI
import UIKit
import Vision
import VisionKit

/// A piece of text found in a picture, with where it sits (Vision's normalized box: origin bottom-left).
struct OCRCell: Hashable {
    let text: String
    let box: CGRect
    var midY: CGFloat { box.midY }
}

/// Text recognition shared by receipts and scanned statements.
enum OCR {
    static let latin = ["en-US", "fr-FR", "de-DE", "es-ES", "it-IT", "pt-BR"]
    static let arabic = ["ar-SA", "ars-SA", "en-US"]

    static var supported: [String] {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        return (try? req.supportedRecognitionLanguages()) ?? []
    }

    /// Latin text first, then (when the phone can read Arabic) an Arabic pass whose Arabic lines replace what the first pass made of them.
    static func cells(_ image: UIImage, arabicPass: Bool = true) async -> [OCRCell] {
        guard let cg = image.cgImage else { return [] }
        let o = CGImagePropertyOrientation(image.imageOrientation)
        let first = await cells(cg, orientation: o, languages: latin)
        guard arabicPass, supported.contains(where: { $0.hasPrefix("ar") }) else { return first }
        let ar = await cells(cg, orientation: o, languages: arabic).filter { c in c.text.unicodeScalars.contains { (0x0621...0x064A).contains($0.value) } }
        guard !ar.isEmpty else { return first }
        func overlaps(_ a: CGRect, _ b: CGRect) -> Bool {
            let i = a.intersection(b)
            return !i.isNull && i.width * i.height > 0.3 * min(a.width * a.height, b.width * b.height)
        }
        return first.filter { c in !ar.contains { overlaps($0.box, c.box) } } + ar
    }

    static func cells(_ cg: CGImage, orientation: CGImagePropertyOrientation = .up, languages: [String] = latin) async -> [OCRCell] {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let req = VNRecognizeTextRequest()
                req.recognitionLevel = .accurate
                req.usesLanguageCorrection = false        // "correcting" words also changes digits: 45.50 → 45.60
                req.minimumTextHeight = 0
                if let langs = try? req.supportedRecognitionLanguages() {
                    let wanted = languages.filter { langs.contains($0) }
                    if !wanted.isEmpty { req.recognitionLanguages = wanted }
                }
                let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation)
                try? handler.perform([req])
                let out: [OCRCell] = (req.results ?? []).compactMap { obs in
                    guard let t = obs.topCandidates(1).first?.string.trimmingCharacters(in: .whitespaces), !t.isEmpty else { return nil }
                    return OCRCell(text: t, box: obs.boundingBox)
                }
                cont.resume(returning: out)
            }
        }
    }

    /// Cells on the same line of the picture, top to bottom, each line left to right.
    static func rows(_ cells: [OCRCell]) -> [[OCRCell]] {
        let sorted = cells.sorted { $0.midY > $1.midY }
        var rows: [[OCRCell]] = []
        for c in sorted {
            if let last = rows.last, let ref = last.first {
                let h = min(ref.box.height, c.box.height)
                if abs(ref.midY - c.midY) < max(0.004, h * 0.55) {
                    rows[rows.count - 1].append(c)
                    continue
                }
            }
            rows.append([c])
        }
        return rows.map { $0.sorted { $0.box.minX < $1.box.minX } }
    }
}

/// Reads a receipt photo on the iPhone (Vision text recognition): the total, the shop, the date and the currency.
enum ReceiptReader {
    struct Result {
        var amount: Double?
        var merchant: String
        var date: Date?
        var hasTime = false
        var currency: String? = nil
        var candidates: [Double] = []     // other amounts found, offered as one-tap choices
    }

    static func read(_ image: UIImage) async -> Result {
        let cells = await OCR.cells(image)
        return parse(rows: OCR.rows(cells))
    }

    private static let priceRE = try! NSRegularExpression(pattern: #"(?<![0-9])(?:[0-9]{1,3}(?:[.,][0-9]{3})+|[0-9]+)(?:[.,][0-9]{1,2})?(?![0-9])"#)

    /// A price as printed: "1,234.50", "1.234,50", "12,50" (Europe) or "45".
    static func price(_ raw: String) -> Double? {
        var t = raw
        let lastDot = t.lastIndex(of: "."), lastComma = t.lastIndex(of: ",")
        if let d = lastDot, let c = lastComma {
            if d > c { t = t.replacingOccurrences(of: ",", with: "") }
            else { t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") }
        } else if let c = lastComma {
            let after = t.distance(from: c, to: t.endIndex) - 1
            t = after == 3 ? t.replacingOccurrences(of: ",", with: "") : t.replacingOccurrences(of: ",", with: ".")
        } else if let d = lastDot {
            let after = t.distance(from: d, to: t.endIndex) - 1
            if after == 3 && t.filter({ $0 == "." }).count >= 1 && t.count > 4 { t = t.replacingOccurrences(of: ".", with: "") }
        }
        guard let v = Double(t), v > 0, v < 100_000 else { return nil }
        return v
    }

    /// Prices in a piece of text, ignoring long reference numbers, phone numbers, times, dates and card numbers.
    static func prices(_ text: String, decimalsOnly: Bool = false) -> [Double] {
        let s = SMSParser.normalize(text)
        let ns = s as NSString
        return priceRE.matches(in: s, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            let raw = ns.substring(with: m.range)
            let before = m.range.location > 0 ? ns.substring(with: NSRange(location: m.range.location - 1, length: 1)) : ""
            let afterIdx = m.range.location + m.range.length
            let after = afterIdx < ns.length ? ns.substring(with: NSRange(location: afterIdx, length: 1)) : ""
            if before == ":" || after == ":" || after == "/" || before == "/" { return nil }      // 10:30, 12/12
            func char(_ i: Int) -> String { i >= 0 && i < ns.length ? ns.substring(with: NSRange(location: i, length: 1)) : "" }
            if (after == "." || after == "-") && char(afterIdx + 1).first?.isNumber == true { return nil }                 // 07.12.2026
            if (before == "." || before == "-") && char(m.range.location - 2).first?.isNumber == true { return nil }
            if after == "%" { return nil }
            let back = ns.substring(with: NSRange(location: max(0, m.range.location - 2), length: min(2, m.range.location)))
            if back.contains(where: { "*xX•#".contains($0) }) { return nil }                       // **** 1234
            let hasDecimals = raw.range(of: #"[.,][0-9]{2}$"#, options: .regularExpression) != nil
            if decimalsOnly && !hasDecimals { return nil }
            if !hasDecimals && raw.count >= 5 { return nil }                                       // phone, receipt or card numbers
            return price(raw)
        }
    }

    static func parse(rows: [[OCRCell]]) -> Result {
        let lines = rows.map { $0.map(\.text).joined(separator: "  ") }
        func low(_ i: Int) -> String { SMSParser.normalize(lines[i]).lowercased() }
        let strong = ["grand total", "total due", "amount due", "balance due", "total to pay", "total a payer", "total à payer", "zu zahlen",
                      "gesamtbetrag", "importe total", "total amount", "net to pay", "net amount", "الإجمالي", "الاجمالي", "المبلغ المستحق", "المجموع الكلي"]
        let medium = ["total", "totale", "gesamt", "summe", "totaal", "toplam", "suma", "importe", "montant", "betrag", "المجموع"]
        let weak = ["card", "visa", "mastercard", "master card", "amex", "paid", "payment", "apple pay", "debit", "credit", "مدفوع"]
        let skip = ["sub", "vat", "tax", "tva", "mwst", "iva", "ust", "discount", "tip", "change", "tendered", "cash back", "rounding", "items",
                    "qty", "quantity", "saving", "points", "balance", "الضريبة", "الخصم", "الباقي", "خصم", "ضريبة"]
        var scored: [(score: Int, row: Int, value: Double)] = []
        for i in lines.indices {
            let l = low(i)
            if skip.contains(where: { l.contains($0) }) { continue }
            let score = strong.contains(where: { l.contains($0) }) ? 5 : medium.contains(where: { l.contains($0) }) ? 3 : weak.contains(where: { l.contains($0) }) ? 1 : 0
            guard score > 0 else { continue }
            // the amount is the right-most price on that line, or on the line just below it
            var value = prices(lines[i]).last
            if value == nil, i + 1 < lines.count { value = prices(lines[i + 1]).last }
            if let v = value { scored.append((score, i, v)) }
        }
        var amount: Double? = nil
        if let best = scored.max(by: { a, b in a.score != b.score ? a.score < b.score : a.row < b.row }) {
            amount = best.value
            // the card payment usually repeats the real total: trust a value that appears twice
            let twice = scored.filter { $0.score >= 1 }.map(\.value)
            if let repeated = Dictionary(grouping: twice, by: { $0 }).filter({ $0.value.count >= 2 }).keys.max(), best.score < 5 { amount = repeated }
        }
        // prices on lines that aren't phone, table, item-count or reference lines
        let noPrice = ["tel", "phone", "fax", "vat no", "vat reg", "trn", "cr no", "invoice no", "receipt no", "bill no", "order no", "table", "guest",
                       "items", "qty", "cashier", "terminal", "auth", "ref", "هاتف", "رقم", "طاولة"]
        let priced = lines.indices.filter { i in !noPrice.contains { low(i).contains($0) } }
        let decimals = priced.flatMap { prices(lines[$0], decimalsOnly: true) }
        if amount == nil {
            amount = decimals.max() ?? priced.flatMap { prices(lines[$0]) }.max()
        }
        // other amounts worth offering: totals first, then the largest prices
        var candidates: [Double] = []
        for v in scored.sorted(by: { $0.score > $1.score }).map(\.value) + decimals.sorted(by: >) where !candidates.contains(v) && v != amount && v > 0 {
            candidates.append(v)
            if candidates.count == 4 { break }
        }
        // shop: the biggest text near the top that has real letters
        let skipName = ["receipt", "invoice", "فاتورة", "ايصال", "إيصال", "welcome", "tel", "phone", "cr no", "vat", "tax", "www", "http", "date", "time",
                        "مرحبا", "اهلا", "أهلا"]
        let top = rows.prefix(6).filter { row in
            let t = row.map(\.text).joined(separator: " ")
            let letters = t.filter(\.isLetter).count
            return letters >= 3 && letters * 2 >= t.count && !t.contains(":") && !skipName.contains { t.lowercased().contains($0) }
        }
        func height(_ r: [OCRCell]) -> CGFloat { r.map(\.box.height).max() ?? 0 }
        let tallest = top.map(height).max() ?? 0
        // the name is the big print at the top: the first line that's (nearly) as tall as the tallest
        let merchantRow = top.first { height($0) >= tallest * 0.8 } ?? top.first
        let merchant = merchantRow.map { $0.map(\.text).joined(separator: " ") } ?? ""
        // date (and time) in any common format
        var date: Date? = nil, hasTime = false
        for l in lines {
            if let (d, t) = SMSParser.findDate(SMSParser.normalize(l)), d <= Date().addingTimeInterval(86400),
               d > Date().addingTimeInterval(-400 * 86400) {
                date = d; hasTime = t
                break
            }
        }
        // currency printed on the receipt (abroad): €, £, CHF, SEK…
        let joined = lines.joined(separator: " ")
        let marks: [(String, String)] = [("€", "EUR"), ("EUR", "EUR"), ("£", "GBP"), ("GBP", "GBP"), ("CHF", "CHF"), ("₺", "TRY"), ("TRY", "TRY"),
                                         ("SEK", "SEK"), ("NOK", "NOK"), ("DKK", "DKK"), ("zł", "PLN"), ("PLN", "PLN"), ("Kč", "CZK"), ("CZK", "CZK"),
                                         ("HUF", "HUF"), ("USD", "USD"), ("$", "USD"), ("AED", "AED"), ("SAR", "SAR"), ("QAR", "QAR"), ("ر.ق", "QAR")]
        let currency = marks.first { joined.contains($0.0) }?.1
        return Result(amount: amount, merchant: String(merchant.prefix(40)), date: date, hasTime: hasTime, currency: currency, candidates: candidates)
    }
}

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}

/// The system document camera (finds the receipt's edges and flattens it).
struct DocumentScanner: UIViewControllerRepresentable {
    let onScan: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan) }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let vc = VNDocumentCameraViewController()
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onScan: (UIImage?) -> Void
        init(onScan: @escaping (UIImage?) -> Void) { self.onScan = onScan }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            onScan(scan.pageCount > 0 ? scan.imageOfPage(at: 0) : nil)
        }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { onScan(nil) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { onScan(nil) }
    }
}
