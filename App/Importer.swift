import Foundation
import UIKit
import PDFKit
import Compression

// Importing: a CSV exported from Masroufi (any version), or a bank statement (PDF, Excel .xlsx, CSV).
// Nothing already in the app is changed or removed; rows that are already there are skipped.

// MARK: - Result

struct ImportRow: Identifiable, Hashable {
    var id: String = UUID().uuidString
    var date: Date
    var hasTime: Bool
    var amountHome: Double
    var amount: Double
    var currency: String = "QAR"
    var kind: TxKind
    var merchant: String
    var raw: String = ""                 // the statement line, kept on the transaction
    var categoryID: String? = nil
    var categoryName: String? = nil      // from a Masroufi export: created if missing
    var note: String = ""
    var title: String? = nil
    var card: String = ""
    var account: String = ""
    var bank: String = ""
    var source: TxSource = .statement
    var excluded: Bool = false
    var keepID: String? = nil
    var balance: Double? = nil
    var balanceOK: Bool? = nil           // the running balance confirms this line
    var duplicate = false
    var include = true
    var dateGuess = false                // a message above the first time on a screenshot: its day isn't known
}

struct ImportResult {
    enum Kind { case ownExport, statement, messages }
    var kind: Kind
    var rows: [ImportRow]
    var bank: String = ""
    var checked = 0          // lines whose running balance matched
    var checkable = 0        // lines that had a balance to check
    var scanned = false      // read from a picture (less certain)
    var via = ""             // how a PDF was read in the end

    var newRows: [ImportRow] { rows.filter(\.include) }
    var duplicates: Int { rows.filter(\.duplicate).count }
}

enum ImportFailure: Error { case locked, unreadable, noTable }

/// A cell of a table with its horizontal position (column index for CSV/Excel, points for PDF).
struct TCell {
    var text: String
    var minX: CGFloat
    var maxX: CGFloat
    var y: CGFloat = 0          // PDF: height on the page (points, from the bottom)
    var page: Int = -1          // PDF page; -1 for CSV / Excel
    var midX: CGFloat { (minX + maxX) / 2 }
}

// MARK: - Entry

enum Importer {
    /// Largest file read for an import (statements, screenshots), and largest sheet unpacked from an .xlsx.
    static let maxFile = 40_000_000
    static let maxUnzipped = 60_000_000

    /// Reads any supported file. `password` opens a protected PDF.
    static func isImage(_ data: Data) -> Bool {
        let b = [UInt8](data.prefix(12))
        guard b.count >= 12 else { return false }
        if b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47 { return true }      // PNG
        if b[0] == 0xFF && b[1] == 0xD8 { return true }                                      // JPEG
        let brand = String(bytes: b[4..<12], encoding: .ascii) ?? ""
        return brand.hasPrefix("ftypheic") || brand.hasPrefix("ftypheix") || brand.hasPrefix("ftypmif1") || brand.hasPrefix("ftypmsf1")   // HEIC
    }

    /// Several files at once (screenshots of each page, or a few statements): read one after another,
    /// each checked against what's in the app and what the earlier files already brought.
    static func readMany(_ files: [(Data, String)], password: String?, existing: AppData,
                         progress: ((Int) -> Void)? = nil) async throws -> ImportResult {
        guard files.count > 1 else { return try await read(files[0].0, name: files[0].1, password: password, existing: existing) }
        var seen = existing
        var all = ImportResult(kind: .statement, rows: [], bank: "", checked: 0, checkable: 0, scanned: false)
        var anyRead = false
        var kinds = Set<String>()
        for (i, (data, name)) in files.enumerated() {
            await MainActor.run { progress?(i + 1) }
            guard let r = try? await read(data, name: name, password: password, existing: seen) else {
                if data.starts(with: [0x25, 0x50, 0x44, 0x46]), let doc = PDFDocument(data: data), doc.isLocked, password == nil || !doc.unlock(withPassword: password!) {
                    throw ImportFailure.locked
                }
                continue
            }
            anyRead = true
            kinds.insert("\(r.kind)")
            if all.bank.isEmpty { all.bank = r.bank }
            all.checked += r.checked; all.checkable += r.checkable; all.scanned = all.scanned || r.scanned
            all.rows += r.rows
            seen.transactions += r.rows.filter(\.include).map { row in
                Transaction(date: row.date, noTime: !row.hasTime, amount: row.amount, currency: row.currency, amountHome: row.amountHome, kind: row.kind,
                            merchant: row.merchant, merchantKey: SMSParser.merchantKey(row.merchant), categoryID: "other", card: row.card,
                            account: row.account, balance: row.balance, bank: row.bank, raw: row.raw, source: row.source)
            }
        }
        guard anyRead else { throw ImportFailure.noTable }
        all.kind = kinds.contains("statement") ? .statement : kinds.contains("messages") ? .messages : .ownExport
        // a message whose day wasn't on its screenshot, found with its day on another one
        for i in all.rows.indices where all.rows[i].dateGuess && !all.rows[i].duplicate {
            let r = all.rows[i]
            if all.rows.contains(where: { $0.include && !$0.dateGuess && $0.kind == r.kind && abs($0.amountHome - r.amountHome) < 0.005
                                           && SMSParser.merchantKey($0.merchant) == SMSParser.merchantKey(r.merchant) }) {
                all.rows[i].duplicate = true; all.rows[i].include = false
            }
        }
        return all
    }

    static func read(_ data: Data, name: String, password: String?, existing: AppData) async throws -> ImportResult {
        let lower = name.lowercased()
        var lines: [[TCell]] = []
        var allText = ""
        if isImage(data), let img = UIImage(data: data) {             // a screenshot: a statement page, or the bank's messages
            let cells = await OCR.cells(img)
            let unit = 600 / max(1, img.size.width)                     // the page as ~600 points wide, like a PDF
            let rows = OCR.rows(cells).map { row in
                row.map { TCell(text: $0.text, minX: $0.box.minX * 1000, maxX: $0.box.maxX * 1000, y: $0.box.midY * img.size.height * unit, page: 0) }
            }
            let text = cells.map(\.text).joined(separator: " ")
            if var res = Statement.parse(rows, text: text, existing: existing), !res.rows.isEmpty {
                res.scanned = true; res.via = "picture"
                Dedupe.mark(&res.rows, existing: existing.transactions, own: false)
                return res
            }
            if let res = await MessageShots.read(data, image: img, cells: cells, existing: existing) { return res }
            throw ImportFailure.noTable
        }
        if data.starts(with: [0x25, 0x50, 0x44, 0x46]) || lower.hasSuffix(".pdf") {          // %PDF
            guard let doc = PDFDocument(data: data) else { throw ImportFailure.unreadable }
            if doc.isLocked {
                guard let pw = password, doc.unlock(withPassword: pw) else { throw ImportFailure.locked }
            }
            // read it more than one way when the running balance doesn't agree with the first reading
            func attempt(_ mode: PDFTable.Mode) async -> ImportResult? {
                let r = await PDFTable.lines(doc, mode: mode)
                guard var res = Statement.parse(r.lines, text: r.text, existing: existing) else { return nil }
                res.scanned = r.scanned
                res.via = "\(mode)"
                return res
            }
            func score(_ r: ImportResult?) -> (Double, Int) {
                guard let r, !r.rows.isEmpty else { return (-1, 0) }
                return (r.checkable > 0 ? Double(r.checked) / Double(r.checkable) : 0.5, r.rows.count)
            }
            var best = await attempt(.glyphs)
            if best?.scanned != true && score(best).0 < 1 {
                let alt = await attempt(.indexes)
                if score(alt) > score(best) { best = alt }
            }
            if best?.scanned != true, best == nil || best!.rows.isEmpty || (best!.checkable > 0 && score(best).0 < 0.8) {
                let pics = await attempt(.pictures)
                if score(pics) > score(best) { best = pics }
            }
            guard var res = best else { throw ImportFailure.noTable }
            Dedupe.mark(&res.rows, existing: existing.transactions, own: false)
            return res
        } else if data.starts(with: [0x50, 0x4B, 0x03, 0x04]) || lower.hasSuffix(".xlsx") {    // zip (Excel)
            guard let rows = XLSX.rows(data) else { throw ImportFailure.unreadable }
            lines = grid(rows)
            allText = rows.prefix(30).map { $0.joined(separator: " ") }.joined(separator: "\n")
        } else {
            guard let text = decodeText(data) else { throw ImportFailure.unreadable }
            let rows = CSV.parse(text)
            if let own = OwnExport.parse(rows, data: existing) {
                var res = ImportResult(kind: .ownExport, rows: own)
                Dedupe.mark(&res.rows, existing: existing.transactions, own: true)
                return res
            }
            lines = grid(rows)
            allText = String(text.prefix(4000))
        }
        guard var res = Statement.parse(lines, text: allText, existing: existing) else { throw ImportFailure.noTable }
        Dedupe.mark(&res.rows, existing: existing.transactions, own: false)
        return res
    }

    static func grid(_ rows: [[String]]) -> [[TCell]] {
        rows.map { r in r.enumerated().compactMap { i, t in
            let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
            return s.isEmpty ? nil : TCell(text: s, minX: CGFloat(i), maxX: CGFloat(i) + 0.9)
        } }
    }

    static func decodeText(_ data: Data) -> String? {
        if let s = String(data: data, encoding: .utf8) { return s }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]), let s = String(data: data, encoding: .utf16) { return s }
        let arabic = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.windowsArabic.rawValue)))
        if let s = String(data: data, encoding: arabic) { return s }
        return String(data: data, encoding: .isoLatin1)
    }

    /// Latin digits, folded Arabic letters, lower case: for matching words.
    static func fold(_ s: String) -> String {
        Category.arabicFold(SMSParser.normalize(s).lowercased()).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - CSV

enum CSV {
    /// RFC 4180 with quotes; comma, semicolon or tab, whichever the first line uses.
    static func parse(_ text: String) -> [[String]] {
        var t = text
        if t.hasPrefix("\u{FEFF}") { t.removeFirst() }
        let firstLine = t.prefix { $0 != "\n" && $0 != "\r" && $0 != "\r\n" }
        let counts: [(Character, Int)] = [(",", firstLine.filter { $0 == "," }.count), (";", firstLine.filter { $0 == ";" }.count),
                                          ("\t", firstLine.filter { $0 == "\t" }.count)]
        let sep = counts.max { $0.1 < $1.1 }.map { $0.1 > 0 ? $0.0 : "," } ?? ","
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var i = t.startIndex
        while i < t.endIndex {
            let c = t[i]
            if quoted {
                if c == "\"" {
                    let next = t.index(after: i)
                    if next < t.endIndex && t[next] == "\"" { field.append("\""); i = next } else { quoted = false }
                } else { field.append(c) }
            } else if c == "\"" && field.isEmpty {
                quoted = true
            } else if c == sep {
                row.append(field); field = ""
            } else if c == "\n" || c == "\r" || c == "\r\n" {
                row.append(field); field = ""
                if row.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) { rows.append(row) }
                row = []
            } else { field.append(c) }
            i = t.index(after: i)
        }
        row.append(field)
        if row.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) { rows.append(row) }
        // undo the "'" Masroufi puts before = + - @ so spreadsheets don't run them
        return rows.map { $0.map { f in
            if f.hasPrefix("'"), let second = f.dropFirst().first, "=+-@".contains(second) { return String(f.dropFirst()) }
            return f
        } }
    }
}

// MARK: - Masroufi's own export

enum OwnExport {
    static func parse(_ rows: [[String]], data d: AppData) -> [ImportRow]? {
        guard let header = rows.first else { return nil }
        let h = header.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        func col(_ names: String...) -> Int? { h.firstIndex { names.contains($0) } }
        guard let cDate = col("date"), let cAmount = col("amount (qar)"), let cType = col("type"), let cCat = col("category") else { return nil }
        let cTime = col("time"), cName = col("name", "merchant"), cOrig = col("original amount"), cCur = col("currency"),
            cCounted = col("counted"), cCard = col("card"), cAcc = col("account"), cBank = col("bank"), cSource = col("source"),
            cNote = col("note"), cMsgMerchant = col("merchant in message"), cID = col("id")
        let cal = Calendar.current
        var out: [ImportRow] = []
        for r in rows.dropFirst() {
            func v(_ i: Int?) -> String { guard let i, i < r.count else { return "" }; return r[i].trimmingCharacters(in: .whitespaces) }
            let parts = v(cDate).split(separator: "-").compactMap { Int($0) }
            guard parts.count == 3, let home = Double(v(cAmount).replacingOccurrences(of: ",", with: "")) else { continue }
            var comps = DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12, minute: 0)
            let tm = v(cTime).split(separator: ":").compactMap { Int($0) }
            if tm.count >= 2 { comps.hour = tm[0]; comps.minute = tm[1] }
            guard let date = cal.date(from: comps) else { continue }
            let name = v(cName), inMsg = v(cMsgMerchant)
            let merchant = inMsg.isEmpty ? name : inMsg
            let catText = v(cCat)
            let cat = d.categories.first { $0.id == catText || $0.nameAR == catText || $0.nameEN.lowercased() == catText.lowercased() || $0.name(.ar) == catText || $0.name(.en) == catText }
            let kind = TxKind(rawValue: v(cType).lowercased()) ?? .debit
            var row = ImportRow(date: date, hasTime: tm.count >= 2, amountHome: home, amount: Double(v(cOrig)) ?? home,
                                currency: v(cCur).isEmpty ? "QAR" : v(cCur).uppercased(), kind: kind, merchant: merchant)
            row.categoryID = cat?.id
            row.categoryName = cat == nil ? catText : nil
            row.title = (!inMsg.isEmpty && name != inMsg) ? name : nil
            row.note = v(cNote); row.card = v(cCard); row.account = v(cAcc); row.bank = v(cBank)
            row.source = TxSource(rawValue: v(cSource)) ?? .manual
            row.excluded = kind == .debit && v(cCounted).lowercased() == "no"
            row.keepID = v(cID).isEmpty ? nil : v(cID)
            out.append(row)
        }
        return out
    }
}

// MARK: - Bank statements

enum Statement {
    enum Role { case date, postDate, desc, debit, credit, amount, balance, other }

    static func role(_ raw: String) -> Role? {
        let s = Importer.fold(raw)
        guard !s.isEmpty, s.count <= 40 else { return nil }
        let words = Set(s.split(whereSeparator: { !$0.isLetter }).map(String.init))
        func has(_ list: [String]) -> Bool { list.contains { k in k.contains(" ") ? s.contains(k) : (words.contains(k) || s.contains(k) && k.count >= 4) } }
        if has(["balance", "الرصيد", "رصيد"]) { return .balance }
        if has(["debit", "withdrawal", "withdrawals", "dr", "money out", "paid out", "مدين", "سحب", "مسحوبات", "المسحوبات", "مدفوعات"]) { return .debit }
        if has(["credit", "deposit", "deposits", "cr", "money in", "paid in", "دائن", "ايداع", "ايداعات", "الايداعات"]) { return .credit }
        if has(["date", "تاريخ", "التاريخ"]) {
            return has(["value", "posting", "post", "استحقاق", "القيد", "قيد"]) ? .postDate : .date
        }
        if has(["amount", "المبلغ", "مبلغ", "qar", "value"]) { return .amount }
        if has(["description", "details", "detail", "narration", "particulars", "remarks", "merchant", "transaction", "البيان", "بيان", "التفاصيل", "تفاصيل", "الوصف", "وصف", "شرح"]) { return .desc }
        if has(["reference", "ref", "cheque", "chq", "المرجع", "مرجع", "currency", "العملة", "no"]) { return .other }
        return nil
    }

    struct Col { var role: Role; var mid: CGFloat; var lo: CGFloat; var hi: CGFloat }
    struct Header { var cols: [Col]; var amountX: CGFloat? }

    static func header(_ line: [TCell]) -> Header? {
        var found: [(Role, TCell)] = []
        var amountCandidates: [(CGFloat, String)] = []
        for c in line {
            guard let r = role(c.text) else { continue }
            if r == .amount { amountCandidates.append((c.midX, Importer.fold(c.text))) }
            found.append((r, c))
        }
        found.sort { $0.1.minX < $1.1.minX }
        // each column reaches halfway to its neighbours' titles
        var cols: [Col] = []
        for (i, f) in found.enumerated() {
            let lo = i == 0 ? -CGFloat.greatestFiniteMagnitude : (found[i - 1].1.maxX + f.1.minX) / 2
            let hi = i == found.count - 1 ? CGFloat.greatestFiniteMagnitude : (f.1.maxX + found[i + 1].1.minX) / 2
            cols.append(Col(role: f.0, mid: f.1.midX, lo: lo, hi: hi))
        }
        let roles = Set(cols.map(\.role))
        guard roles.contains(.date) || roles.contains(.postDate),
              roles.contains(.debit) || roles.contains(.credit) || roles.contains(.amount),
              roles.count >= 3 || (roles.contains(.desc) && roles.count >= 2) else { return nil }
        // several amount columns (credit cards: original + billed): the riyal / billed one
        let preferred = amountCandidates.first { $0.1.contains("qar") || $0.1.contains("billing") || $0.1.contains("billed") || $0.1.contains("local") || $0.1.contains("ريال") }
        return Header(cols: cols, amountX: preferred?.0 ?? amountCandidates.last?.0)
    }

    /// The role of a cell under a header: the column it overlaps most (or whose centre is nearest).
    static func assign(_ c: TCell, _ h: Header) -> Role {
        var best: Col? = nil, most: CGFloat = 0
        for col in h.cols {
            let ov = min(col.hi, c.maxX) - max(col.lo, c.minX)
            if ov > most { most = ov; best = col }
        }
        if best == nil { best = h.cols.min(by: { a, b in abs(a.mid - c.midX) < abs(b.mid - c.midX) }) }
        guard let col = best else { return .other }
        // several amount columns: only the billed (riyal) one counts
        if col.role == .amount, let ax = h.amountX, abs(col.mid - ax) > 0.001 { return .other }
        return col.role
    }

    // MARK: values

    static let moneyRE = try! NSRegularExpression(pattern: #"^\(?\s*(?:qar|qr|ر\.?\s?ق\.?)?\s*([-+−]?)\s*((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{1,12})?)\s*([-−])?\s*(cr|dr|db|c|d)?\.?\s*\)?\s*(?:qar|qr)?$"#, options: [.caseInsensitive])

    /// "1,234.50", "-45.00", "(45.00)", "45.00 CR", "QAR 12.00", "45.00-"
    static func money(_ raw: String) -> (value: Double, negative: Bool, marker: String?)? {
        let s = SMSParser.normalize(raw).trimmingCharacters(in: .whitespaces)
        let ns = s as NSString
        guard !s.isEmpty, let m = moneyRE.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        func g(_ i: Int) -> String { m.range(at: i).location == NSNotFound ? "" : ns.substring(with: m.range(at: i)) }
        guard let raw = Double(g(2).replacingOccurrences(of: ",", with: "")) else { return nil }
        let v = (raw * 1000).rounded() / 1000          // Excel writes 24192.760000000002
        let neg = !g(1).isEmpty && g(1) != "+" || !g(3).isEmpty || (s.hasPrefix("(") && s.hasSuffix(")"))
        let mk = g(4).lowercased()
        return (v, neg, mk.isEmpty ? nil : (mk.hasPrefix("c") ? "cr" : "dr"))
    }

    static let dmyRE = try! NSRegularExpression(pattern: #"^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{2,4})(?:\s+(\d{1,2}):(\d{2}))?"#)

    /// The date in a date cell. `dayFirst` decides 05/06 (5 June in Qatar).
    static func date(_ raw: String, dayFirst: Bool) -> (Date, Bool)? {
        let s = SMSParser.normalize(raw).trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, s.count <= 24 else { return nil }
        let cal = Calendar.current
        if let serial = Double(s), serial > 30000, serial < 80000 {        // Excel stores dates as days since 1899-12-30
            let base = cal.date(from: DateComponents(year: 1899, month: 12, day: 30, hour: 12)) ?? Date()
            if let d = cal.date(byAdding: .day, value: Int(serial), to: base) { return (d, false) }
        }
        let ns = s as NSString
        if let m = dmyRE.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) {
            func g(_ i: Int) -> Int? { m.range(at: i).location == NSNotFound ? nil : Int(ns.substring(with: m.range(at: i))) }
            guard let a = g(1), let b = g(2), var y = g(3) else { return nil }
            if y < 100 { y += 2000 }
            let (d, mo) = dayFirst ? (a, b) : (b, a)
            guard (1...12).contains(mo), (1...31).contains(d) else { return nil }
            var c = DateComponents(year: y, month: mo, day: d, hour: 12)
            var hasTime = false
            if let h = g(4), let mi = g(5) { c.hour = h; c.minute = mi; hasTime = true }
            return cal.date(from: c).map { ($0, hasTime) }
        }
        // "12-Dec-2026", "12 DEC 26", "2026-12-12", "Dec 12, 2026": only when the cell starts with the date
        guard s.first?.isNumber == true || s.first?.isLetter == true, let (d, t) = SMSParser.findDate(s) else { return nil }
        let start = s.prefix(3).lowercased()
        guard s.first?.isNumber == true || SMSParser.monthNumbers[start] != nil else { return nil }
        return (t ? d : (cal.date(bySettingHour: 12, minute: 0, second: 0, of: d) ?? d), t)
    }

    static let timeRE = try! NSRegularExpression(pattern: #"(?<![\d:.])([01]?\d|2[0-3]):([0-5]\d)(?::[0-5]\d)?(?![\d:])"#)

    /// "POS 12/10/2026 14:22 CARREFOUR" → 14:22
    static func timeIn(_ s: String) -> (Int, Int)? {
        let ns = s as NSString
        guard let m = timeRE.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)),
              let h = Int(ns.substring(with: m.range(at: 1))), let mi = Int(ns.substring(with: m.range(at: 2))) else { return nil }
        return (h, mi)
    }

    static let openingWords = ["opening balance", "balance b/f", "balance brought forward", "brought forward", "previous balance", "opening bal",
                               "الرصيد الافتتاحي", "رصيد افتتاحي", "الرصيد السابق", "رصيد سابق"]
    static let amountTokenRE = try! NSRegularExpression(pattern: #"[-+]?(?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)\.[0-9]{2}(?:\s?(?:cr|dr))?"#, options: [.caseInsensitive])

    /// The last amount written in a line ("Opening balance 9,480.25 CR" → 9480.25).
    static func lastMoney(in raw: String) -> Double? {
        let s = SMSParser.normalize(raw), ns = s as NSString
        guard let m = amountTokenRE.matches(in: s, range: NSRange(location: 0, length: ns.length)).last,
              let v = money(ns.substring(with: m.range)) else { return nil }
        return v.negative || v.marker == "dr" ? -v.value : v.value
    }

    static let skipWords = ["opening balance", "closing balance", "balance brought forward", "brought forward", "carried forward", "balance b/f",
                            "balance c/f", "total", "subtotal", "الرصيد الافتتاحي", "رصيد افتتاحي", "الرصيد السابق", "رصيد سابق", "الرصيد الختامي", "المجموع"]
    static let creditWords = ["payment received", "payment - thank", "thank you", "refund", "reversal", "reversed", "cashback", "cash back", "salary",
                              "transfer from", "inward", "deposit", "credit interest", "استرداد", "استرجاع", "راتب", "ايداع", "سداد", "تحويل وارد"]

    struct Draft {
        var date: Date; var hasTime: Bool; var desc: [String]; var debit: Double?; var credit: Double?; var amount: (Double, Bool, String?)?; var balance: Double?
        var y: CGFloat = 0; var page: Int = -1
        var orig: (String, Double)? = nil     // "EUR 79.95" in an original-amount column
    }

    static func parse(_ lines: [[TCell]], text: String, existing d: AppData) -> ImportResult? {
        // which way round are dates written? (any day above 12 tells)
        var dayFirst = true, decided = false
        for l in lines { for c in l {
            let s = SMSParser.normalize(c.text); let ns = s as NSString
            if let m = dmyRE.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)),
               let a = Int(ns.substring(with: m.range(at: 1))), let b = Int(ns.substring(with: m.range(at: 2))) {
                if a > 12 { dayFirst = true; decided = true; break }
                if b > 12 { dayFirst = false; decided = true; break }
            }
        }; if decided { break } }

        var header: Header? = nil
        var drafts: [Draft] = []
        var previous: [TCell] = []
        var undo: (index: Int, desc: [String])? = nil      // the last line glued to a transaction, in case it was half a header
        var previousWasHeader = false
        var opening: Double? = nil      // "Opening balance 9,480.25": lets the first line be checked too
        var sealed = -1                 // a transaction that can't take more lines (a footer came after it)
        func hasValues(_ l: [TCell]) -> Bool { l.contains { money($0.text) != nil || date($0.text, dayFirst: dayFirst) != nil } }
        for line in lines {
            defer { previous = line }
            if let h = Statement.header(line) { header = h; undo = nil; previousWasHeader = true; continue }
            defer { previousWasHeader = false }
            // headers printed on two lines ("Transaction" over "Date")
            if !previous.isEmpty, !previousWasHeader, !hasValues(previous), !hasValues(line), let h = Statement.header(stack(previous, line)) {
                header = h
                if let u = undo, u.index < drafts.count { drafts[u.index].desc = u.desc }
                undo = nil
                continue
            }
            undo = nil
            if opening == nil, drafts.isEmpty {
                let joined = line.map(\.text).joined(separator: " ")
                let fj = Importer.fold(joined)
                if Statement.openingWords.contains(where: { fj.contains($0) }), let v = lastMoney(in: joined) { opening = v }
            }
            guard let h = header else { continue }
            var dateCell: (Date, Bool)? = nil
            var desc: [String] = []
            var debit: Double? = nil, credit: Double? = nil, balance: Double? = nil
            var amount: (Double, Bool, String?)? = nil
            var orig: (String, Double)? = nil
            for c in line {
                let r = assign(c, h)
                switch r {
                case .date:
                    if dateCell == nil, let dt = date(c.text, dayFirst: dayFirst) { dateCell = dt } else { desc.append(c.text) }
                case .postDate:
                    if dateCell == nil, let dt = date(c.text, dayFirst: dayFirst), !h.cols.contains(where: { $0.role == .date }) { dateCell = dt }
                case .debit: if let m = money(c.text) { debit = m.value } else { desc.append(c.text) }
                case .credit: if let m = money(c.text) { credit = m.value } else { desc.append(c.text) }
                case .amount: if let m = money(c.text) { amount = (m.value, m.negative, m.marker) } else { desc.append(c.text) }
                case .balance: if let m = money(c.text) { balance = m.negative || m.marker == "dr" ? -m.value : m.value }
                case .desc: desc.append(c.text)
                case .other: if let f = foreign(in: c.text) { orig = f }
                }
            }
            let descText = desc.joined(separator: " ")
            if Statement.skipWords.contains(where: { Importer.fold(descText).hasPrefix($0) || Importer.fold(descText) == $0 }) && dateCell == nil { continue }
            if let dt = dateCell {
                if Statement.skipWords.contains(where: { Importer.fold(descText).contains($0) }) && debit == nil && credit == nil && amount == nil { continue }
                var dr = Draft(date: dt.0, hasTime: dt.1, desc: desc, debit: debit, credit: credit, amount: amount, balance: balance)
                dr.y = line.first?.y ?? 0; dr.page = line.first?.page ?? -1
                dr.orig = orig
                drafts.append(dr)
            } else if let last = drafts.last, sealed != drafts.count - 1 {
                // only right under its transaction (not page headers, footers or page numbers further away)
                let page = line.first?.page ?? -1
                let close = page == -1 ? line.allSatisfy({ assign($0, h) == .desc }) : (page == last.page && last.y - (line.first?.y ?? 0) < 26)
                guard close else { continue }
                // and shaped like one: words in the description column, amounts in amount columns, at most a time under the date.
                // A footer that starts under the date or runs into the amount columns ends the transaction instead.
                var timeUnder: (Int, Int)? = nil
                let fits = line.allSatisfy { c in
                    switch assign(c, h) {
                    case .desc, .other: return true
                    case .debit, .credit, .amount, .balance: return money(c.text) != nil
                    case .date, .postDate:
                        if let t = Statement.timeIn(c.text), c.text.count <= 11 { timeUnder = t; return true }
                        return false
                    }
                }
                guard fits else { sealed = drafts.count - 1; continue }
                if let t = timeUnder, !last.hasTime,
                   let d = Calendar.current.date(bySettingHour: t.0, minute: t.1, second: 0, of: last.date) {
                    drafts[drafts.count - 1].date = d; drafts[drafts.count - 1].hasTime = true
                }
                // a description that runs over a second line; or amounts printed on the line after the date
                if !descText.isEmpty && debit == nil && credit == nil && amount == nil {
                    undo = (drafts.count - 1, last.desc)
                    drafts[drafts.count - 1].desc.append(descText)
                    drafts[drafts.count - 1].y = line.first?.y ?? last.y
                }
                else if drafts[drafts.count - 1].debit == nil && drafts[drafts.count - 1].credit == nil && drafts[drafts.count - 1].amount == nil {
                    drafts[drafts.count - 1].debit = debit; drafts[drafts.count - 1].credit = credit; drafts[drafts.count - 1].amount = amount
                    if balance != nil { drafts[drafts.count - 1].balance = balance }
                    if !descText.isEmpty { drafts[drafts.count - 1].desc.append(descText) }
                }
            }
        }
        if drafts.isEmpty { drafts = headerless(lines, dayFirst: dayFirst) }
        drafts.removeAll { ($0.debit ?? 0) == 0 && ($0.credit ?? 0) == 0 && ($0.amount?.0 ?? 0) == 0 }
        guard !drafts.isEmpty else { return nil }

        // sign rules for a single amount column
        let signed = drafts.compactMap(\.amount)
        let negatives = signed.filter { $0.1 }.count, positives = signed.filter { !$0.1 }.count
        let negativeIsDebit = negatives >= positives      // the more common sign is spending

        var bank = ""
        for (r, n) in SMSParser.banks where r.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil { bank = n; break }

        // chronological order to read the running balance
        let ascending = (drafts.first?.date ?? Date()) <= (drafts.last?.date ?? Date())
        let chrono: [Draft] = ascending ? drafts : Array(drafts.reversed())
        // which way the balance moves when money goes out: down for accounts, up for credit cards
        func explicitKind(_ dr: Draft) -> TxKind? {
            if let db = dr.debit, db > 0 { return .debit }
            if let cr = dr.credit, cr > 0 { return .credit }
            if let a = dr.amount {
                if let mk = a.2 { return mk == "cr" ? .credit : .debit }
                if negatives > 0 && positives > 0 { return a.1 == negativeIsDebit ? .debit : .credit }
            }
            return nil
        }
        var agree = 0, disagree = 0
        var pb: Double? = opening
        for dr in chrono {
            guard let bal = dr.balance else { continue }
            if let prev = pb, let k = explicitKind(dr), abs(bal - prev) > 0.001 {
                if (bal - prev > 0) == (k == .credit) { agree += 1 } else { disagree += 1 }
            }
            pb = bal
        }
        let foldedText = Importer.fold(String(text.prefix(3000)))
        let cardText = ["credit card", "card statement", "بطاقة ائتمان", "بطاقة الائتمان"].contains { foldedText.contains($0) }
        let inverted = disagree > agree || (agree == 0 && disagree == 0 && cardText)

        var rows: [ImportRow] = []
        var prevBalance: Double? = opening
        var checked = 0, checkable = 0
        for dr in chrono {
            let descText = dr.desc.joined(separator: " ").replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces)
            var kind: TxKind = .debit
            var value = 0.0
            if let db = dr.debit, db > 0 { kind = .debit; value = db }
            else if let cr = dr.credit, cr > 0 { kind = .credit; value = cr }
            else if let a = dr.amount {
                value = a.0
                if let mk = a.2 { kind = mk == "cr" ? .credit : .debit }
                else if negatives > 0 { kind = a.1 == negativeIsDebit ? .debit : .credit }
                else { kind = creditWords.contains(where: { Importer.fold(descText).contains($0) }) ? .credit : .debit }
            }
            var ok: Bool? = nil
            if let bal = dr.balance {
                if let prev = prevBalance {
                    checkable += 1
                    let delta = bal - prev
                    if abs(abs(delta) - value) < 0.011 {
                        kind = (delta > 0) != inverted ? .credit : .debit     // the balance settles which way the money went
                        ok = true; checked += 1
                    } else { ok = false }
                }
                prevBalance = bal
            }
            var when = dr.date, timed = dr.hasTime
            if !timed, let t = Statement.timeIn(descText), let d = Calendar.current.date(bySettingHour: t.0, minute: t.1, second: 0, of: dr.date) { when = d; timed = true }
            var row = ImportRow(date: when, hasTime: timed, amountHome: (value * 100).rounded() / 100, amount: value, kind: kind,
                                merchant: merchant(from: descText), raw: descText)
            row.bank = bank
            row.balance = dr.balance
            row.balanceOK = ok
            row.card = card(in: descText)
            if let f = dr.orig ?? foreign(in: descText) { row.currency = f.0; row.amount = f.1 }
            rows.append(row)
        }
        if !ascending { rows.reverse() }
        return ImportResult(kind: .statement, rows: rows, bank: bank, checked: checked, checkable: checkable)
    }

    /// Two header lines as one: cells that sit over each other are joined.
    static func stack(_ top: [TCell], _ bottom: [TCell]) -> [TCell] {
        var out: [TCell] = []
        var usedTop = Set<Int>()
        for c in bottom {
            if let i = top.indices.first(where: { !usedTop.contains($0) && top[$0].minX < c.maxX && c.minX < top[$0].maxX }) {
                usedTop.insert(i)
                out.append(TCell(text: top[i].text + " " + c.text, minX: min(top[i].minX, c.minX), maxX: max(top[i].maxX, c.maxX), y: c.y, page: c.page))
            } else { out.append(c) }
        }
        for i in top.indices where !usedTop.contains(i) { out.append(top[i]) }
        return out.sorted { $0.minX < $1.minX }
    }

    /// No header row (some PDFs, scans): a line that starts or ends with a date, amounts at the other end.
    static func headerless(_ lines: [[TCell]], dayFirst: Bool) -> [Draft] {
        var out: [Draft] = []
        for line in lines where line.count >= 2 {
            var cells = line
            var dt = date(cells.first!.text, dayFirst: dayFirst)
            if dt != nil { cells.removeFirst() } else if let last = cells.last, let d2 = date(last.text, dayFirst: dayFirst) { dt = d2; cells.removeLast() }
            if dt == nil {
                if !out.isEmpty, !line.contains(where: { money($0.text) != nil }) { out[out.count - 1].desc.append(line.map(\.text).joined(separator: " ")) }
                continue
            }
            if let second = cells.first, date(second.text, dayFirst: dayFirst) != nil { cells.removeFirst() }   // value date next to it
            var nums: [(Double, Bool, String?)] = []
            while let last = cells.last, let m = money(last.text) { nums.insert((m.value, m.negative, m.marker), at: 0); cells.removeLast() }
            guard !nums.isEmpty else { continue }
            var d = Draft(date: dt!.0, hasTime: dt!.1, desc: cells.map(\.text), debit: nil, credit: nil, amount: nil, balance: nil)
            if nums.count >= 2 { d.amount = nums[nums.count - 2]; d.balance = nums.last!.1 ? -nums.last!.0 : nums.last!.0 } else { d.amount = nums[0] }
            out.append(d)
        }
        return out
    }

    static let maskRE = try! NSRegularExpression(pattern: #"(?:[xX*•]{2,}[\s-]?)+(\d{4})"#)
    static let junkRE = try! NSRegularExpression(pattern: #"(?i)\b(?:pos|purchase|purchases|debit card|credit card|card|visa|mastercard|master card|ecom|e-com|online|contactless|apple pay|txn|trx|ref|no\.?)\b|(?:[xX*•]{2,}[\s-]?)+\d{4}|\b\d{1,2}[/.\-]\d{1,2}[/.\-]\d{2,4}\b|\b\d{1,2}:\d{2}(?::\d{2})?\b|\b\d{5,}\b|\b(?:eur|gbp|usd|chf|try|sek|nok|dkk|aed|sar)\s?[0-9][0-9,.]*"#)
    static let foreignRE = try! NSRegularExpression(pattern: #"(?i)\b(EUR|GBP|USD|CHF|TRY|SEK|NOK|DKK|PLN|CZK|HUF|AED|SAR|KWD|BHD|OMR|EGP|JOD|INR|THB|MYR|SGD|JPY|AUD|CAD)\s?((?:[0-9]{1,3}(?:,[0-9]{3})+|[0-9]+)(?:\.[0-9]{1,3})?)"#)

    static func card(in s: String) -> String {
        let ns = s as NSString
        guard let m = maskRE.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return "" }
        return ns.substring(with: m.range(at: 1))
    }

    static func foreign(in s: String) -> (String, Double)? {
        let ns = s as NSString
        guard let m = foreignRE.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)),
              let v = Double(ns.substring(with: m.range(at: 2)).replacingOccurrences(of: ",", with: "")), v > 0 else { return nil }
        return (ns.substring(with: m.range(at: 1)).uppercased(), v)
    }

    /// The merchant out of a statement line: without card numbers, dates, references and payment words.
    static let countries: Set<String> = ["QA", "AE", "SA", "KW", "BH", "OM", "EG", "JO", "LB", "GB", "UK", "US", "USA", "IE", "FR", "ES", "MC", "IT", "DE",
                                         "NL", "BE", "CH", "AT", "PT", "GR", "TR", "SE", "NO", "DK", "FI", "PL", "CZ", "HU", "IN", "TH", "MY", "SG", "JP", "AU", "CA", "LU"]
    static let cities: Set<String> = ["DOHA", "QATAR", "DUBAI", "LONDON", "PARIS", "MADRID", "BARCELONA", "MONACO", "CORK", "DUBLIN", "AMSTERDAM", "LUXEMBOURG",
                                      "ISTANBUL", "MILAN", "MILANO", "ROME", "ROMA", "RIYADH", "MUNICH", "BERLIN", "ZURICH", "GENEVA", "VIENNA", "PRAGUE", "NICE", "LISBON", "ATHENS"]
    static let acronyms: Set<String> = ["ATM", "QNB", "CBQ", "QIB", "KFC", "H&M", "BMW", "DHL", "UPS", "IKEA", "HSBC", "QIIB", "MCDONALDS", "CDM", "POS", "QATCH", "WOQOD", "KAHRAMAA"]

    /// "APPLE.COM/BILL CORK IE" → "Apple.com Bill"; Arabic and mixed-case names are left as written.
    static let descriptorJunk: [(String, String)] = [
        (#"[A-Z]{2}-\s?\d{6,}(?:-\s?\d{0,6})?"#, " "),                             // QA-000001040017-001000 (country + network reference)
        (#"\b[A-Z]{2}\d{2}[A-Z]{4}\d{8,}\b"#, " "),                                // IBAN
        (#"(?i)registration[_ ]?id\s*\|?\s*\d*"#, " "), (#"(?i)client\s+ref\s*:?"#, " "),
        (#"(?i)channel\s+reference\s*:?\s*\S*"#, " "), (#"(?i)\breference\s*:\s*\S*"#, " "),
        (#"(?i)\b\d[\d,]*\.\d{2}\s*(?:QAR|USD|EUR|GBP|AED|SAR|KWD|BHD|OMR)\b"#, " "), // "21.00 QAR" repeated in the line
        (#"(?i)\b(?:outward|inward|family and friends payments?|family and friends|pending|cybs)\b"#, " "),
        (#"(?i)\becom\w*\b"#, " "), (#"(?i)\b(?:trading(?: co)?|w\.?l\.?l|llc)\s*$"#, " "),
        (#"\s[.|]+(?=\s|$)"#, " ")]

    static func merchant(from desc: String) -> String {
        var src = desc
        for (p, t) in descriptorJunk { src = src.replacingOccurrences(of: p, with: t, options: .regularExpression) }
        src = src.replacingOccurrences(of: #"(?i)\b(?:trading(?: co)?|w\.?l\.?l|llc)\s*$"#, with: " ", options: .regularExpression)
        let ns = src as NSString
        var s = junkRE.stringByReplacingMatches(in: src, range: NSRange(location: 0, length: ns.length), withTemplate: " ")
        s = s.replacingOccurrences(of: #"(?i)\brate\s*[0-9.,]+"#, with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: #"[\s\-/,:*#]+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        var words = s.split(separator: " ").map(String.init)
        if words.count > 1, let last = words.last, countries.contains(last) { words.removeLast() }       // country code at the end
        if words.count > 1, let last = words.last, cities.contains(last) || last == "DOH" { words.removeLast() }   // then the city
        if let last = words.last, last.count > 5, last.hasSuffix("DOH"), last == last.uppercased() {    // "UNIVERDOH": the city glued on
            words[words.count - 1] = String(last.dropLast(3))
        }
        if words.count > 2, let last = words.last, last.count == 1 { words.removeLast() }               // "PS D"
        // ALL-CAPS words → Title Case (shop codes and acronyms stay)
        words = words.map { w in
            let letters = w.filter(\.isLetter)
            guard letters.count >= 2, letters == letters.uppercased(), letters.unicodeScalars.allSatisfy({ $0.isASCII }) else { return w }
            if acronyms.contains(w) { return w }
            if w.count <= 4, !w.lowercased().contains(where: { "aeiouy".contains($0) }) { return w }   // QNB, PS
            return w.prefix(1).uppercased() + w.dropFirst().lowercased()
        }
        s = words.joined(separator: " ")
        let cleaned = SMSParser.cleanMerchant(s)
        return cleaned.isEmpty ? String(desc.prefix(40)) : cleaned
    }
}

// MARK: - Already in the app?

enum Dedupe {
    /// One existing transaction can only cover one imported line (two coffees of 3.00 on one day stay two).
    static func mark(_ rows: inout [ImportRow], existing: [Transaction], own: Bool) {
        let cal = Calendar.current
        var used = Set<String>()
        var byKey: [String: [Transaction]] = [:]          // "debit|45.50" → transactions
        for x in existing { byKey["\(x.kind.rawValue)|\(Int((x.amountHome * 100).rounded()))", default: []].append(x) }
        let foreign = existing.filter { $0.currency != "QAR" }
        for i in rows.indices {
            let r = rows[i]
            if let id = r.keepID, existing.contains(where: { $0.id == id }) { rows[i].duplicate = true; rows[i].include = false; used.insert(id); continue }
            var pool = byKey["\(r.kind.rawValue)|\(Int((r.amountHome * 100).rounded()))"] ?? []
            // purchases abroad were converted at the day's rate: allow 3%
            pool += foreign.filter { $0.kind == r.kind && abs($0.amountHome - r.amountHome) <= r.amountHome * 0.03 }
            let rKey = SMSParser.merchantKey(r.merchant)
            let rText = Importer.fold(r.raw.isEmpty ? r.merchant : r.raw)
            var best: (Transaction, Int)? = nil
            for x in pool where !used.contains(x.id) {
                let days = abs(cal.dateComponents([.day], from: cal.startOfDay(for: x.date), to: cal.startOfDay(for: r.date)).day ?? 99)
                let sameMerchant = (!rKey.isEmpty && rKey == x.merchantKey) || (!x.merchantKey.isEmpty && rText.contains(x.merchantKey.lowercased()))
                    || Importer.fold(x.displayName) == Importer.fold(r.title ?? r.merchant)
                var score = 0
                if own {
                    guard days == 0 else { continue }
                    if r.hasTime && !x.noTime { guard abs(x.date.timeIntervalSince(r.date)) < 90 else { continue } }
                    score = sameMerchant ? 10 : (r.merchant.isEmpty && x.merchant.isEmpty ? 5 : 0)
                } else {
                    guard days <= 3 else { continue }          // statements show the posting day, a day or three later
                    // the same statement line again (overlapping statements or screenshots): the balance after it settles it
                    if x.source == .statement, let xb = x.balance, let rb = r.balance {
                        guard abs(xb - rb) < 0.005 else { continue }
                        score += 5
                    }
                    if days == 0 { score += 3 }
                    if days == 1 { score += 1 }
                    if sameMerchant { score += 3 }
                }
                if score >= 3, best == nil || score > best!.1 { best = (x, score) }
            }
            if let b = best { rows[i].duplicate = true; rows[i].include = false; used.insert(b.0.id) }
        }
    }
}

// MARK: - PDF: rebuild the table from where each character sits

enum PDFTable {

    /// glyphs: each character asked for on its own (default) · indexes: the page text with character boxes (faster, sometimes off)
    /// · pictures: the pages rendered and read like a photo (scanned statements)
    enum Mode { case glyphs, indexes, pictures }

    static func lines(_ doc: PDFDocument, mode: Mode = .glyphs) async -> (lines: [[TCell]], text: String, scanned: Bool) {
        var all: [[TCell]] = []
        var text = ""
        for p in 0..<doc.pageCount { text += (doc.page(at: p)?.string ?? "") + "\n" }
        if mode != .pictures && text.filter({ $0.isLetter || $0.isNumber }).count >= 40 {
            for p in 0..<doc.pageCount {
                guard let page = doc.page(at: p) else { continue }
                all += pageLines(page, index: p, byIndex: mode == .indexes)
            }
            return (all, text, false)
        }
        // a scanned statement: read the pictures (the Arabic pass only when the first page has Arabic)
        var arabicFound = true
        for p in 0..<doc.pageCount {
            guard let page = doc.page(at: p) else { continue }
            let b = page.bounds(for: .mediaBox)
            let img = page.thumbnail(of: CGSize(width: b.width * 2.5, height: b.height * 2.5), for: .mediaBox)
            let cells = await OCR.cells(img, arabicPass: arabicFound)
            if p == 0 { arabicFound = cells.contains { c in c.text.unicodeScalars.contains { (0x0621...0x064A).contains($0.value) } } }
            text += cells.map(\.text).joined(separator: " ") + "\n"
            for row in OCR.rows(cells) {
                all.append(row.map { TCell(text: $0.text, minX: $0.box.minX * 1000, maxX: $0.box.maxX * 1000, y: $0.box.midY * b.height, page: p) })
            }
        }
        return (all, text, true)
    }

    struct Glyph {
        var ch: String; var rect: CGRect
        var core: Bool { ch.unicodeScalars.first.map { CharacterSet.alphanumerics.contains($0) } ?? false }
        /// Arabic letters (not Arabic digits, which run left to right like any number)
        var arabic: Bool {
            ch.unicodeScalars.contains { u in
                let v = u.value
                if (0x0660...0x066D).contains(v) || (0x06F0...0x06F9).contains(v) { return false }
                return (0x0600...0x06FF).contains(v) || (0xFB50...0xFDFF).contains(v) || (0xFE70...0xFEFF).contains(v)
            }
        }
    }

    /// Set by the screenshot test to see how a page was read.
    static var lastMode = ""

    /// Every visible character with its box. `page.string` usually lines up with the character indexes;
    /// when a spot check shows it doesn't, each character is asked for on its own (slower, always right).
    static func glyphs(_ page: PDFPage, byIndex: Bool) -> [Glyph] {
        let n = page.numberOfCharacters
        guard n > 0 else { return [] }
        let ns = (page.string ?? "") as NSString
        func blank(_ x: String) -> Bool { x.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let aligned = byIndex && ns.length == n
        lastMode = aligned ? "indexes" : "glyphs"
        var out: [Glyph] = []
        out.reserveCapacity(n)
        for i in 0..<n {
            var ch = "", r = CGRect.null
            if aligned {
                let u = ns.character(at: i)
                if (0xD800...0xDFFF).contains(u) { continue }
                ch = ns.substring(with: NSRange(location: i, length: 1))
                r = page.characterBounds(at: i)
            } else if let sel = page.selection(for: NSRange(location: i, length: 1)), let t = sel.string {
                ch = t; r = sel.bounds(for: page)
            }
            if blank(ch) || r.isNull || r.isEmpty || r.width <= 0 || r.height <= 0 || r.width > 200 { continue }
            out.append(Glyph(ch: ch, rect: r))
        }
        return out
    }

    /// Words in the order they're read: a mostly-Arabic cell reads right to left (Latin and number runs keep their order);
    /// in a mostly-Latin cell only the Arabic runs turn around.
    static func logical(_ words: [String], _ isAr: [Bool]) -> [String] {
        guard isAr.contains(true) else { return words }
        let rtl = isAr.filter { $0 }.count * 2 > isAr.count
        var runs: [(ar: Bool, w: [String])] = []
        for (w, a) in zip(words, isAr) {
            if let last = runs.last, last.ar == a { runs[runs.count - 1].w.append(w) } else { runs.append((a, [w])) }
        }
        if rtl { return runs.reversed().flatMap { $0.ar ? Array($0.w.reversed()) : $0.w } }
        return runs.flatMap { $0.ar ? Array($0.w.reversed()) : $0.w }
    }

    /// Characters → lines (by how much they overlap up and down, so commas and dots stay on their line)
    /// → words and cells (by the gaps between them, measured against the line's own letter width).
    static func pageLines(_ page: PDFPage, index: Int, byIndex: Bool) -> [[TCell]] {
        var gs = glyphs(page, byIndex: byIndex)
        guard !gs.isEmpty else { return [] }
        // a giant watermark ("QIB" behind the table) would swallow every line it crosses
        let heights = gs.map(\.rect.height).sorted()
        let typical = heights[heights.count / 2]
        gs.removeAll { $0.rect.height > typical * 3.5 }
        struct Line { var lo: CGFloat; var hi: CGFloat; var hasCore: Bool; var g: [Glyph] }
        var lines: [Line] = []
        for g in gs.sorted(by: { $0.rect.midY > $1.rect.midY }) {
            var placed = false
            for k in stride(from: lines.count - 1, through: max(0, lines.count - 3), by: -1) {
                let l = lines[k]
                let overlap = min(l.hi, g.rect.maxY) - max(l.lo, g.rect.minY)
                if overlap > min(l.hi - l.lo, g.rect.height) * 0.35 {
                    lines[k].g.append(g)
                    if g.core {
                        if l.hasCore { lines[k].lo = min(l.lo, g.rect.minY); lines[k].hi = max(l.hi, g.rect.maxY) }
                        else { lines[k].lo = g.rect.minY; lines[k].hi = g.rect.maxY; lines[k].hasCore = true }
                    }
                    placed = true
                    break
                }
            }
            if !placed { lines.append(Line(lo: g.rect.minY, hi: g.rect.maxY, hasCore: g.core, g: [g])) }
        }
        lines.sort { ($0.lo + $0.hi) > ($1.lo + $1.hi) }

        return lines.map { line in
            // left to right; text drawn twice for bold comes out once
            var ws: [Glyph] = []
            for g in line.g.sorted(by: { $0.rect.minX < $1.rect.minX }) {
                if let last = ws.last, last.ch == g.ch, abs(last.rect.minX - g.rect.minX) < max(0.6, g.rect.width * 0.3) { continue }
                ws.append(g)
            }
            let widths = ws.filter(\.core).map(\.rect.width).sorted()
            let charW = widths.isEmpty ? 4 : max(1.5, widths[widths.count / 2])
            let wordGap = charW * 0.4, cellGap = max(charW * 1.6, 4.5)
            var cells: [[[Glyph]]] = []
            for g in ws {
                if let lastG = cells.last?.last?.last {
                    let gap = g.rect.minX - lastG.rect.maxX
                    if gap > cellGap { cells.append([[g]]) }
                    else if gap > wordGap { cells[cells.count - 1].append([g]) }
                    else { cells[cells.count - 1][cells[cells.count - 1].count - 1].append(g) }
                } else { cells.append([[g]]) }
            }
            let y = (line.lo + line.hi) / 2
            return cells.map { words in
                let isAr = words.map { $0.contains(where: \.arabic) }
                let texts = words.map { w -> String in
                    let ordered = w.contains(where: \.arabic) ? Array(w.reversed()) : w
                    return ordered.map(\.ch).joined().precomposedStringWithCompatibilityMapping
                }
                let all = words.flatMap { $0 }
                return TCell(text: logical(texts, isAr).joined(separator: " "), minX: all.map(\.rect.minX).min() ?? 0, maxX: all.map(\.rect.maxX).max() ?? 0, y: y, page: index)
            }
        }
    }
}

// MARK: - Excel (.xlsx): unzip and read the first sheet

enum XLSX {
    static func rows(_ data: Data) -> [[String]]? {
        let bytes = [UInt8](data)
        guard let entries = Zip.entries(bytes) else { return nil }
        let shared = entries["xl/sharedStrings.xml"].flatMap { Zip.extract(bytes, $0) }.map { SharedStrings.parse($0) } ?? []
        let sheetName = entries.keys.contains("xl/worksheets/sheet1.xml") ? "xl/worksheets/sheet1.xml"
            : entries.keys.filter { $0.hasPrefix("xl/worksheets/") && $0.hasSuffix(".xml") }.sorted().first
        guard let name = sheetName, let entry = entries[name], let xml = Zip.extract(bytes, entry) else { return nil }
        return Sheet.parse(xml, shared: shared)
    }

    enum Zip {
        struct Entry { let method: Int; let compressed: Int; let size: Int; let offset: Int }
        static func u16(_ b: [UInt8], _ i: Int) -> Int { i + 1 < b.count ? Int(b[i]) | Int(b[i + 1]) << 8 : 0 }
        static func u32(_ b: [UInt8], _ i: Int) -> Int { i + 3 < b.count ? Int(b[i]) | Int(b[i + 1]) << 8 | Int(b[i + 2]) << 16 | Int(b[i + 3]) << 24 : 0 }

        static func entries(_ b: [UInt8]) -> [String: Entry]? {
            guard b.count > 22 else { return nil }
            var eocd = -1
            var i = b.count - 22
            let stop = max(0, b.count - 65_557)
            while i >= stop { if u32(b, i) == 0x06054b50 { eocd = i; break }; i -= 1 }
            guard eocd >= 0 else { return nil }
            let count = u16(b, eocd + 10)
            var p = u32(b, eocd + 16)
            var out: [String: Entry] = [:]
            for _ in 0..<count {
                guard u32(b, p) == 0x02014b50 else { break }
                let method = u16(b, p + 10), comp = u32(b, p + 20), size = u32(b, p + 24)
                let nameLen = u16(b, p + 28), extra = u16(b, p + 30), comment = u16(b, p + 32), local = u32(b, p + 42)
                guard p + 46 + nameLen <= b.count else { break }
                let name = String(decoding: b[(p + 46)..<(p + 46 + nameLen)], as: UTF8.self)
                out[name] = Entry(method: method, compressed: comp, size: size, offset: local)
                p += 46 + nameLen + extra + comment
            }
            return out
        }

        static func extract(_ b: [UInt8], _ e: Entry) -> Data? {
            guard u32(b, e.offset) == 0x04034b50 else { return nil }
            let start = e.offset + 30 + u16(b, e.offset + 26) + u16(b, e.offset + 28)
            guard e.compressed > 0, start + e.compressed <= b.count else { return nil }
            let src = Array(b[start..<(start + e.compressed)])
            if e.method == 0 { return Data(src) }
            // the size comes from the file itself: never trust it to allocate more than a real sheet needs
            guard e.method == 8, e.size > 0, e.size <= Importer.maxUnzipped else { return nil }
            var dst = [UInt8](repeating: 0, count: e.size)
            let n = src.withUnsafeBufferPointer { s in
                dst.withUnsafeMutableBufferPointer { d in
                    compression_decode_buffer(d.baseAddress!, e.size, s.baseAddress!, e.compressed, nil, COMPRESSION_ZLIB)
                }
            }
            return n > 0 ? Data(dst.prefix(n)) : nil
        }
    }

    final class SharedStrings: NSObject, XMLParserDelegate {
        var items: [String] = []
        var cur = ""
        var inT = false
        static func parse(_ data: Data) -> [String] {
            let d = SharedStrings()
            let p = XMLParser(data: data)
            p.delegate = d
            p.parse()
            return d.items
        }
        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            if name == "si" { cur = "" } else if name == "t" { inT = true }
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) { if inT { cur += string } }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "t" { inT = false } else if name == "si" { items.append(cur) }
        }
    }

    final class Sheet: NSObject, XMLParserDelegate {
        let shared: [String]
        var rows: [[Int: String]] = []
        var row: [Int: String] = [:]
        var col = 0
        var type = ""
        var value = ""
        var inValue = false
        init(shared: [String]) { self.shared = shared }

        static func parse(_ data: Data, shared: [String]) -> [[String]] {
            let s = Sheet(shared: shared)
            let p = XMLParser(data: data)
            p.delegate = s
            p.parse()
            return s.rows.map { r in
                guard let maxCol = r.keys.max() else { return [] }
                return (0...maxCol).map { r[$0] ?? "" }
            }
        }

        static func column(_ ref: String) -> Int {
            var n = 0
            for ch in ref.uppercased() {
                guard let a = ch.asciiValue, a >= 65, a <= 90 else { break }
                n = n * 26 + Int(a - 64)
            }
            return max(0, n - 1)
        }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            switch name {
            case "row": row = [:]; col = 0
            case "c":
                if let r = attributes["r"] { col = Sheet.column(r) }
                type = attributes["t"] ?? ""
                value = ""
            case "v", "t": inValue = true
            default: break
            }
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) { if inValue { value += string } }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            switch name {
            case "v", "t": inValue = false
            case "c":
                var v = value
                if type == "s", let i = Int(value), i < shared.count { v = shared[i] }
                if !v.isEmpty { row[col] = v }
                col += 1
            case "row": rows.append(row)
            default: break
            }
        }
    }
}
