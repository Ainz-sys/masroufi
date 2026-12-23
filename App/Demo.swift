import UIKit
import Foundation
import PDFKit

/// Screenshot mode for the simulator (`-masroufiDemo <screen> -masroufiLang ar|en -masroufiBG wine|navy|graphite`).
/// Uses sample data in memory and never touches the real data file.
enum Demo {
    static let args = ProcessInfo.processInfo.arguments

    static func value(_ flag: String) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static var screen: String? {
        #if targetEnvironment(simulator)
        value("-masroufiDemo")
        #else
        nil     // never on a real iPhone, whatever the launch arguments say
        #endif
    }
    static var active: Bool { screen != nil }

    /// `-masroufiCardPose "flip,yaw,pitch,scale"` freezes the 3D card in one pose, to check in a screenshot that the
    /// widest poses are not cut off (flip in degrees; yaw/pitch are the drag offsets in radians).
    static var cardPose: (flip: Double, yaw: Float, pitch: Float, scale: Double)? {
        guard let v = value("-masroufiCardPose") else { return nil }
        let n = v.split(separator: ",").compactMap { Double($0) }
        guard n.count == 4 else { return nil }
        return (n[0], Float(n[1]), Float(n[2]), n[3])
    }

    static var obStep: Int {
        guard let s = screen, s.hasPrefix("ob"), let n = Int(s.dropFirst(2)) else { return 0 }
        return min(max(n, 0), 5)
    }

    static let sms = "Debit transaction of QAR 180.00 from Card ***3 at WOQOD - AL SADD PS    DOHA from Current Account 01***004402 New Balance: QAR 4,318.40 If you suspect this transaction call 44192022"

    static let uberReversal = "Reversal of Debit transaction of QAR 130.00 from Card ***3 at UBER *TRIP HELP.UBER.COM DOHA. Available Balance: QAR 4,448.40"

    static var pasteText: String? {
        switch screen {
        case "ob1": return sms
        case "add-paste": return "Purchase of QAR 64.00 at SNOONU DOHA using card ***3 on 17/11/2026 13:20\n\nCBQ: Purchase of QAR 45.50 with Card ending 1234 at TALABAT on 05-Dec-2026 21:14\n\nتم خصم مبلغ 92.25 ر.ق من بطاقتك المنتهية بـ 1234 لدى لولو هايبرماركت بتاريخ 9 ديسمبر 2026 الساعة 7:40 م\n\nDebit card ***3 used for QAR 12.00 at KARAK HOUSE\n\nYour OTP for the online purchase is 482913. Do not share it."
        default: return nil
        }
    }

    // MARK: Import samples (the screenshots run the real importer on them)

    /// A two-page bank statement PDF drawn like QNB's: header row, a description over two lines, a running balance.
    static func statementPDF() -> Data {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        func d(_ back: Int) -> String {
            let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "dd/MM/yyyy"
            return f.string(from: cal.date(byAdding: .day, value: -back, to: today) ?? today)
        }
        // (days ago, description, debit, credit) — oldest first; the WOQOD line is already in the app (today's SMS)
        let rows: [(Int, [String], Double?, Double?)] = [
            (40, ["SALARY CREDIT - OCT"], nil, 22500), (38, ["POS PURCHASE CARREFOUR CITY CENTER", "DOHA QA XXXX1234"], 312.75, nil),
            (36, ["APPLE.COM/BILL CORK IE"], 3.99, nil), (35, ["ATM WITHDRAWAL QNB WEST BAY"], 500, nil),
            (33, ["POS PURCHASE NOVO CINEMAS DOHA XXXX1234"], 135, nil), (31, ["REFUND AMAZON.AE"], nil, 89),
            (30, ["ZARA MADRID ES EUR 79.95"], 341.18, nil), (28, ["OOREDOO BILL PAYMENT"], 349, nil),
            (26, ["TALABAT DOHA XXXX1234"], 58.5, nil), (25, ["IKEA DOHA FESTIVAL CITY"], 1240, nil),
            (0, ["WOQOD AL SADD PS"], 180, nil),
        ]
        var balance = 9_480.25
        var lines: [(String, String, String, String, String, String)] = []
        for r in rows {
            balance += (r.3 ?? 0) - (r.2 ?? 0)
            let money: (Double?) -> String = { v in v.map { String(format: "%.2f", $0).replacingOccurrences(of: #"(\d)(?=(\d{3})+\.)"#, with: "$1,", options: .regularExpression) } ?? "" }
            lines.append((d(r.0), d(max(0, r.0 - 1)), r.1.joined(separator: "\n"), money(r.2), money(r.3), money(balance)))
        }
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let renderer = UIGraphicsPDFRenderer(bounds: page)
        return renderer.pdfData { ctx in
            let font = UIFont.systemFont(ofSize: 8.5), bold = UIFont.boldSystemFont(ofSize: 8.5)
            let xs: [CGFloat] = [30, 92, 154, 360, 430, 500]
            func draw(_ t: String, _ x: CGFloat, _ y: CGFloat, _ f: UIFont, right: Bool = false, width: CGFloat = 60) {
                let a: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: UIColor.black]
                let size = (t as NSString).size(withAttributes: a)
                (t as NSString).draw(at: CGPoint(x: right ? x + width - size.width : x, y: y), withAttributes: a)
            }
            func header(_ y: CGFloat) {
                for (i, h) in ["Date", "Value Date", "Description", "Debit", "Credit", "Balance"].enumerated() { draw(h, xs[i], y, bold, right: i >= 3) }
            }
            var y: CGFloat = 0
            for (i, l) in lines.enumerated() {
                if i == 0 || i == 7 {
                    ctx.beginPage()
                    draw("QNB - Qatar National Bank", 30, 30, UIFont.boldSystemFont(ofSize: 14))
                    draw("Statement of Account  ·  Current Account 0012-345678-001", 30, 52, font, width: 400)
                    draw("Opening balance  9,480.25", 30, 66, font, width: 300)
                    header(100)
                    y = 118
                }
                let desc = l.2.split(separator: "\n").map(String.init)
                draw(l.0, xs[0], y, font); draw(l.1, xs[1], y, font)
                for (k, part) in desc.enumerated() { draw(part, xs[2], y + CGFloat(k) * 11, font, width: 200) }
                draw(l.3, xs[3], y, font, right: true); draw(l.4, xs[4], y, font, right: true); draw(l.5, xs[5], y, font, right: true)
                y += CGFloat(max(1, desc.count)) * 11 + 9
                if i == 6 || i == lines.count - 1 { draw("Page \(i == 6 ? 1 : 2) of 2", 280, 800, font) }
            }
        }
    }

    /// A Masroufi export: some rows already in the app, two that aren't.
    static func ownCSV(_ d: AppData) -> String {
        var copy = d
        copy.transactions = Array(d.transactions.sorted { $0.date > $1.date }.prefix(6))
        var text = Ledger.csv(copy)
        text += "2026-10-02,18:05,مطعم البيت الشامي,مطاعم,86.00,86.0,QAR,debit,yes,4458,,QNB,sms,,BAIT AL SHAMI,\r\n"
        text += "2026-10-03,,محل الورد,هدايا,150.00,150.0,QAR,debit,yes,,,,manual,عيد ميلاد,,\r\n"
        return text
    }

    /// A shop receipt in euros, drawn and then read with the real text reader.
    static func receiptImage() -> UIImage {
        let size = CGSize(width: 600, height: 900)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.white.setFill(); UIRectFill(CGRect(origin: .zero, size: size))
            func line(_ l: String, _ r: String, _ y: CGFloat, _ f: UIFont) {
                let a: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: UIColor.black]
                (l as NSString).draw(at: CGPoint(x: 50, y: y), withAttributes: a)
                let w = (r as NSString).size(withAttributes: a).width
                (r as NSString).draw(at: CGPoint(x: 550 - w, y: y), withAttributes: a)
            }
            let big = UIFont.boldSystemFont(ofSize: 40), f = UIFont.monospacedSystemFont(ofSize: 24, weight: .regular), fb = UIFont.monospacedSystemFont(ofSize: 26, weight: .bold)
            line("CAFE DE ORIENTE", "", 50, big)
            line("Plaza de Oriente 2, Madrid", "", 110, f)
            line("Fecha 09/12/2026 13:42", "", 150, f)
            line("2x Cafe con leche", "5,40", 230, f)
            line("1x Tortilla", "7,80", 270, f)
            line("1x Agua mineral", "2,10", 310, f)
            line("Subtotal", "15,30", 380, f)
            line("IVA 10%", "1,53", 420, f)
            line("TOTAL", "16,83 €", 480, fb)
            line("VISA ****1234", "16,83", 540, f)
            line("Tel 914 55 12 34", "", 620, f)
        }
    }

    /// CI test: reads every sample statement copied into Documents/fixtures and writes what was understood to Documents/importdump.txt.
    static func runImportTest() async -> ImportResult? {
        let fm = FileManager.default
        guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let dir = docs.appendingPathComponent("fixtures")
        let files = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).sorted().filter { !$0.hasSuffix(".json") && !$0.hasSuffix(".py") }
        let dump = docs.appendingPathComponent("importdump.txt")
        let df = DateFormatter(); df.locale = Locale(identifier: "en_US_POSIX"); df.dateFormat = "yyyy-MM-dd HH:mm"
        var out = "files=\(files.count) ocr=\(OCR.supported.joined(separator: ","))\n"
        var first: ImportResult? = nil
        for f in files {
            guard let data = try? Data(contentsOf: dir.appendingPathComponent(f)) else { continue }
            let t0 = Date()
            out += "## \(f)\n"
            if f.hasPrefix("r"), f.hasSuffix(".jpg") || f.hasSuffix(".png") {          // receipts
                guard let img = UIImage(data: data) else { out += "ERROR image\n"; continue }
                let cells = await OCR.cells(img)
                for row in OCR.rows(cells) {
                    out += "  h\(Int((row.map(\.box.height).max() ?? 0) * 1000)): " + row.map { "[\($0.text)]" }.joined(separator: " ") + "\n"
                }
                let r = ReceiptReader.parse(rows: OCR.rows(cells))
                out += "RECEIPT|\(r.amount.map { String(format: "%.2f", $0) } ?? "-")|\(r.merchant)|\(r.date.map { df.string(from: $0) } ?? "-")|\(r.hasTime ? 1 : 0)|\(r.currency ?? "-")|\(r.candidates.map { String(format: "%.2f", $0) }.joined(separator: ","))|t=\(String(format: "%.2f", Date().timeIntervalSince(t0)))\n"
                try? out.write(to: dump, atomically: true, encoding: .utf8)
                continue
            }
            if f.hasSuffix(".pdf"), let doc = PDFDocument(data: data) {
                if doc.isLocked { _ = doc.unlock(withPassword: "1234") }
                let r = await PDFTable.lines(doc)
                out += "mode=\(PDFTable.lastMode) scanned=\(r.scanned) lines=\(r.lines.count) t=\(String(format: "%.2f", Date().timeIntervalSince(t0)))\n"
                for l in r.lines.prefix(45) {
                    out += "  p\(l.first?.page ?? -1) y\(Int(l.first?.y ?? 0)): " + l.map { "[\(Int($0.minX))-\(Int($0.maxX)) \($0.text)]" }.joined(separator: " ") + "\n"
                }
            }
            do {
                let t1 = Date()
                var r: ImportResult
                do { r = try await Importer.read(data, name: f, password: nil, existing: AppData()) }
                catch ImportFailure.locked {
                    out += "locked, trying the password\n"
                    r = try await Importer.read(data, name: f, password: "1234", existing: AppData())
                }
                if first == nil { first = r }
                out += "RESULT kind=\(r.kind) bank=\(r.bank) rows=\(r.rows.count) checked=\(r.checked)/\(r.checkable) scanned=\(r.scanned) via=\(r.via) t=\(String(format: "%.2f", Date().timeIntervalSince(t1)))\n"
                if r.kind == .messages { out += MessageShots.lastDebug + "\n" }
                out += rowsDump(r)
            } catch { out += "ERROR \(error)\n" }
            try? out.write(to: dump, atomically: true, encoding: .utf8)
        }
        // several screenshots at once (they overlap)
        let batchDir = dir.appendingPathComponent("batch")
        let batch = ((try? fm.contentsOfDirectory(atPath: batchDir.path)) ?? []).sorted()
        if !batch.isEmpty {
            out += "## batch\n"
            let items = batch.compactMap { f in (try? Data(contentsOf: batchDir.appendingPathComponent(f))).map { ($0, f) } }
            let t1 = Date()
            do {
                let r = try await Importer.readMany(items, password: nil, existing: AppData())
                out += "RESULT kind=\(r.kind) bank=\(r.bank) rows=\(r.rows.count) files=\(items.count) t=\(String(format: "%.2f", Date().timeIntervalSince(t1)))\n"
                out += rowsDump(r)
            } catch { out += "ERROR \(error)\n" }
        }
        // pasted text (messages forwarded together from the Messages app)
        let pasteDir = dir.appendingPathComponent("paste")
        for f in ((try? fm.contentsOfDirectory(atPath: pasteDir.path)) ?? []).sorted() {
            guard let text = try? String(contentsOf: pasteDir.appendingPathComponent(f), encoding: .utf8) else { continue }
            out += "## \(f)\n"
            let detailed = Ledger.parseManyDetailed(text)
            let found = detailed.found
            out += "RESULT kind=paste rows=\(found.count) skipped=\(detailed.skipped.count)\n"
            for (m, why) in detailed.skipped { out += "SKIP|\(why)|\(m.replacingOccurrences(of: "\n", with: " / "))\n" }
            for (p, raw) in found {
                let tx = Ledger.transaction(from: p, raw: raw, data: AppData(), now: Date(), live: false)
                out += "ROW|\(df.string(from: tx.date))|\(tx.noTime ? 0 : 1)|\(tx.kind == .credit ? "C" : "D")|\(String(format: "%.2f", tx.amountHome))|\(tx.currency) \(String(format: "%.2f", tx.amount))|\(tx.merchant)|\(raw.replacingOccurrences(of: "\n", with: " / "))|-|-|\(tx.card)|inc=1\n"
            }
            // cards, credit limits and transfers between the person's own accounts read from the same messages
            var d = AppData()
            d.transactions = found.map { Ledger.transaction(from: $0.0, raw: $0.1, data: AppData(), now: Date(), live: false) }
            Ledger.linkTransfers(&d)
            for x in d.transactions where x.isTransfer && x.kind == .debit {
                let o = d.transactions.first { $0.id == x.transferWith }
                out += "TRANSFER|\(String(format: "%.2f", x.amountHome))|\(x.poolKey)>\(o?.poolKey ?? "?")|\(x.walletKey)>\(o?.walletKey ?? "?")\n"
            }
            for w in Ledger.wallets(d) {
                out += "WALLET|\(w.id)|\(w.credit ? "credit" : w.isAccount ? "account" : "debit")|n=\(w.count)|left=\(w.limitLeft.map { String(format: "%.2f", $0) } ?? "-")\n"
            }
        }
        // backup encryption: a round trip, a wrong password, a changed byte, and a whole backup file
        let plain = Data("{\"transactions\":[],\"categories\":[]}".utf8)
        if let sealed = BackupCrypto.seal(plain, password: "correct horse 1") {
            var tampered = sealed; tampered[tampered.count - 5] ^= 0x01
            out += "CRYPTO|roundtrip=\(BackupCrypto.open(sealed, password: "correct horse 1") == plain ? 1 : 0)"
                + "|wrong=\(BackupCrypto.open(sealed, password: "correct horse 2") == nil ? 1 : 0)"
                + "|tampered=\(BackupCrypto.open(tampered, password: "correct horse 1") == nil ? 1 : 0)"
                + "|noPlain=\(sealed.range(of: Data("transactions".utf8)) == nil ? 1 : 0)\n"
        } else { out += "CRYPTO|seal=0\n" }
        if let url = try? Backup.write(Demo.data(), password: "correct horse 1") {
            let raw = (try? Data(contentsOf: url)) ?? Data()
            var ok = 0, wrong = 0
            if case .ok(let d) = Backup.read(url, password: "correct horse 1"), d.transactions.count > 0 { ok = 1 }
            if case .needsPassword = Backup.read(url, password: "nope-nope") { wrong = 1 }
            out += "BACKUPFILE|ok=\(ok)|wrong=\(wrong)|sealed=\(BackupCrypto.isSealed(raw) ? 1 : 0)|plainText=\(raw.range(of: Data("Talabat".utf8)) == nil ? 0 : 1)\n"
            try? FileManager.default.removeItem(at: url)
        }
        out += "DONE\n"
        try? out.write(to: dump, atomically: true, encoding: .utf8)
        return first
    }

    static func rowsDump(_ r: ImportResult) -> String {
        let df = DateFormatter(); df.locale = Locale(identifier: "en_US_POSIX"); df.dateFormat = "yyyy-MM-dd HH:mm"
        return r.rows.map { x in
            "ROW|\(df.string(from: x.date))|\(x.hasTime ? 1 : 0)|\(x.kind == .credit ? "C" : "D")|\(String(format: "%.2f", x.amountHome))|\(x.currency) \(String(format: "%.2f", x.amount))|\(x.merchant)|\(x.raw.replacingOccurrences(of: "|", with: "/").replacingOccurrences(of: "\n", with: " / "))|\(x.balance.map { String(format: "%.2f", $0) } ?? "-")|\(x.balanceOK.map { $0 ? "ok" : "BAD" } ?? "-")|\(x.card)|inc=\(x.include ? 1 : 0) dup=\(x.duplicate ? 1 : 0) guess=\(x.dateGuess ? 1 : 0)\n"
        }.joined()
    }

    static func data() -> AppData {
        var d = AppData()
        let s = screen ?? ""
        let ar = value("-masroufiLang") != "en"
        d.settings.language = ar ? .ar : .en
        d.settings.background = value("-masroufiBG") ?? "wine"
        d.settings.onboarded = !s.hasPrefix("ob")
        if s == "today-empty" || s.hasPrefix("ob") { return d }

        let cal = Calendar.current, now = Date(), start = cal.startOfDay(for: now)
        // a budget month that started 13 days ago, so every screen shows a month in progress
        let cycleStartDay = cal.component(.day, from: cal.date(byAdding: .day, value: -13, to: start)!)
        d.settings.salaryDay = min(28, cycleStartDay)
        d.settings.monthlyBudget = 15000
        d.settings.name = ar ? "بو فهد" : "Fahad"
        d.lastAuto = s == "guide-off" ? nil : now
        d.lastApplePay = now.addingTimeInterval(-3600)

        d.categories.insert(Category(id: "cbarber", nameAR: "حلاق وعناية", nameEN: "Barber & care", symbol: "barber", color: "#3CC6B5", monthlyBudget: 250), at: 6)
        d.categories.insert(Category(id: "cins", nameAR: "تأمين", nameEN: "Insurance", symbol: "shield", color: "#B39DFF"), at: 7)
        for i in d.categories.indices {
            switch d.categories[i].id {
            case "food": d.categories[i].monthlyBudget = 1000
            case "grocery": d.categories[i].monthlyBudget = 1800; d.categories[i].rollover = true
            default: break
            }
        }
        d.planned = [PlannedExpense(id: "demo-ins", name: ar ? "تأمين السيارة" : "Car insurance", icon: "car", yearly: 2400, month: 3, categoryID: "cins")]
        d.merchantBudgets = [MerchantBudget(id: "demo-mb", name: ar ? "توصيل (طلبات + سنونو)" : "Delivery (Talabat + Snoonu)", icon: "takeout",
                                            keys: [SMSParser.merchantKey("Talabat"), SMSParser.merchantKey("Snoonu")], amount: 300)]

        var seed: UInt64 = 7
        func rnd() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 33) / Double(1 << 31) }
        func amt(_ lo: Double, _ hi: Double) -> Double { ((lo + (hi - lo) * rnd()) * 4).rounded() / 4 }
        var txs: [Transaction] = []
        var n = 0
        func add(_ date: Date, _ amount: Double, _ merchant: String, _ cat: String, kind: TxKind = .debit, source: TxSource = .sms,
                 title: String? = nil, tags: [String]? = nil, reviewed: Bool? = nil, id: String? = nil) {
            n += 1
            txs.append(Transaction(id: id ?? "demo\(n)", date: date, amount: amount, amountHome: amount, kind: kind, merchant: merchant,
                                   merchantKey: SMSParser.merchantKey(merchant), categoryID: cat, card: "4458", bank: source == .applePay ? "Apple Pay" : "QNB",
                                   source: source, title: title, tags: tags, reviewed: reviewed))
        }
        let names: [String: String] = ar ? ["Snoonu": "سنونو", "Talabat": "طلبات", "Karak Al Doha": "كرك الضحى", "Elegance Salon": "صالون الأناقة"] : [:]
        func at(_ day: Date, _ h: Int, _ m: Int) -> Date { day.addingTimeInterval(Double(h * 3600 + m * 60)) }

        // the current budget month and the three before it
        var cy = Ledger.cycle(salaryDay: d.settings.salaryDay, ref: now)
        for back in 0..<4 {
            let k = back == 0 ? 0.92 : 1.0 + 0.06 * Double(back % 2)   // a slightly calmer month this time
            add(at(cy.start, 7, 0), 22500, "Salary", "income", kind: .credit, title: ar ? "الراتب" : "Salary")
            add(at(cy.start, 10, 0), 4500, "Rent Al Sadd", "home", title: ar ? "الإيجار" : "Rent")
            if let d3 = cal.date(byAdding: .day, value: 2, to: cy.start), d3 < now { add(at(d3, 9, 0), 349, "Ooredoo", "bills") }
            if let d5 = cal.date(byAdding: .day, value: 4, to: cy.start), d5 < now {
                add(at(d5, 1, 10), back == 0 ? 56 : 39, "Netflix", "bills", title: ar ? "نتفليكس" : "Netflix")   // the price went up this month
            }
            if let d7 = cal.date(byAdding: .day, value: 6, to: cy.start), d7 < now {
                add(at(d7, 11, 0), [316, 287, 341, 298][back], "Kahramaa", "bills", title: ar ? "كهرماء" : "Kahramaa")
            }
            if let d11 = cal.date(byAdding: .day, value: 10, to: cy.start), d11 < now {
                add(at(d11, 3, 0), 19.99, "Spotify", "bills", title: ar ? "سبوتيفاي" : "Spotify")
            }
            for i in 0..<cy.days {
                guard let day = cal.date(byAdding: .day, value: i, to: cy.start), day <= start else { break }
                let isToday = day == start
                if isToday { continue }   // today's transactions are added below
                if rnd() < 0.75 && !(back == 0 && i >= 10) { let m = rnd() < 0.5 ? "Starbucks Lusail" : "Karak Al Doha"; add(at(day, 8, Int(rnd() * 50)), amt(3, 26), m, "coffee", source: .applePay, title: names[m]) }
                if i % 2 == 0 { add(at(day, 19, 10), amt(70, 320) * k, ["Carrefour City Center", "Lulu Hypermarket", "Al Meera", "Monoprix"][Int(rnd() * 4)], "grocery") }
                if i % 3 == 1 { let m = rnd() < 0.5 ? "Talabat" : "Snoonu"; add(at(day, 13, 20), amt(35, 95) * k, m, "food", title: names[m]) }
                if i % 7 == 3 { add(at(day, 7, 15), amt(120, 180), "WOQOD Al Sadd", "fuel") }
                if i % 9 == 5 { add(at(day, 17, 40), amt(150, 460) * k, rnd() < 0.5 ? "Villaggio Mall" : "Amazon", "shopping", tags: back == 2 ? ["رحلة_صلالة"] : nil) }
                if i % 6 == 2 { add(at(day, 22, 5), amt(25, 85), "Karwa Taxi", "transport") }
                if i % 12 == 8 { add(at(day, 20, 30), amt(90, 220), "Novo Cinemas", "entertainment") }
                if i % 14 == 4 { add(at(day, 18, 0), 60, "Elegance Salon", "cbarber", source: .applePay, title: names["Elegance Salon"]) }
                if i % 10 == 6 { add(at(day, 11, 0), amt(40, 160), "Aster Pharmacy", "health") }
                // a busier delivery week right now (for the home screen's note)
                if back == 0 && i >= cy.days - 30 && cal.dateComponents([.day], from: day, to: start).day ?? 9 <= 6 && i % 3 != 1 {
                    let m = rnd() < 0.5 ? "Snoonu" : "Talabat"
                    add(at(day, 21, 0), amt(45, 90), m, "food", title: names[m])
                }
            }
            cy = Ledger.previousCycle(d, before: cy.start)
        }

        // today: three still waiting for a look, and the bank message used on the detail screen
        let elapsed = now.timeIntervalSince(start)
        func today(_ f: Double) -> Date { start.addingTimeInterval(elapsed * f) }
        var woqod = Ledger.transaction(from: SMSParser.parse(sms)!, raw: sms, data: d, now: now, live: false)
        woqod.id = "demo-woqod"
        woqod.date = today(0.3)
        txs.append(woqod)
        add(today(0.9), 64, "Snoonu", "food", title: names["Snoonu"], reviewed: false, id: "demo-snoonu")
        add(today(0.6), 3, "Karak Al Doha", "coffee", source: .applePay, title: names["Karak Al Doha"], reviewed: false)
        add(today(0.45), 60, "Elegance Salon", "cbarber", source: .applePay, title: names["Elegance Salon"], reviewed: false)
        // an Uber ride that was cancelled: the reversal comes back two minutes later and is linked to it
        add(now.addingTimeInterval(-300), 130, "Uber Trip", "transport", title: ar ? "أوبر" : "Uber", id: "demo-uber")
        d.transactions = txs
        d.merchantMap[SMSParser.merchantKey("Snoonu")] = "food"
        if let p = SMSParser.parse(uberReversal) {
            var back = Ledger.transaction(from: p, raw: uberReversal, data: d, now: now.addingTimeInterval(-180), live: true)
            back.id = "demo-uber-back"
            d.transactions.append(back)
            Ledger.linkRefund(&d, credit: d.transactions.count - 1, keyword: SMSParser.isRefundText(uberReversal))
        }
        d.refundsChecked = true

        // a weekend in London two days ago, and a trip to Madrid last month: amounts in their currency
        let gbp = [("Pret A Manger", 8.45, "food", 2), ("Harrods", 120.0, "shopping", 2), ("TfL Travel", 12.8, "transport", 1)]
        for (i, x) in gbp.enumerated() {
            let day = cal.date(byAdding: .day, value: -x.3, to: start) ?? start
            d.transactions.append(Transaction(id: "demo-gbp\(i)", date: at(day, 13 + i, 15), amount: x.1, currency: "GBP", amountHome: Currency.toQAR(x.1, "GBP"),
                                              kind: .debit, merchant: x.0, merchantKey: SMSParser.merchantKey(x.0), categoryID: x.2, card: "4458",
                                              bank: "Apple Pay", source: .applePay))
        }
        let prevStart = Ledger.previousCycle(d, before: Ledger.month(d, now: now).start).start
        for (i, x) in [("Zara Madrid", 79.95, "clothes"), ("Café de Oriente", 18.5, "coffee"), ("Iberia", 145.0, "travel")].enumerated() {
            let day = cal.date(byAdding: .day, value: 8 + i, to: prevStart) ?? prevStart
            let cat = d.categories.contains { $0.id == x.2 } ? x.2 : "shopping"
            d.transactions.append(Transaction(id: "demo-eur\(i)", date: at(day, 12, 0), amount: x.1, currency: "EUR", amountHome: Currency.toQAR(x.1, "EUR"),
                                              kind: .debit, merchant: x.0, merchantKey: SMSParser.merchantKey(x.0), categoryID: cat, card: "4458",
                                              bank: "QNB", source: .sms))
        }
        d.ratesDate = now
        if s == "add-eur" { d.settings.travelCurrency = "EUR" }

        // a QIB credit card (purchases with the limit left after each) and a payment to it from the current account,
        // read from the bank's own messages and linked as a transfer between the person's accounts
        func qib(_ text: String, _ date: Date, _ id: String) {
            guard let p = SMSParser.parse(text) else { return }
            var x = Ledger.transaction(from: p, raw: text, data: d, now: date, live: false)
            x.id = id; x.date = date; x.noTime = false
            d.transactions.append(x)
        }
        let ago = { (n: Int) in cal.date(byAdding: .day, value: -n, to: start) ?? start }
        qib("Credit Card **9126\nTransaction of QAR 245.00\nAt AMAZON.AE\nCredit Limit: QAR 4,755.00\nFor assistance 44448444", at(ago(4), 14, 10), "demo-cc1")
        qib("Credit Card **9126\nTransaction of QAR 389.00\nAt NOON.COM\nCredit Limit: QAR 4,366.00\nFor assistance 44448444", at(ago(3), 20, 5), "demo-cc2")
        qib("Debit transaction of QAR 2,000.00 from Current Account 01***004402 for Credit Card Payment\nNew Balance: QAR 2,318.40",
            at(ago(1), 9, 15), "demo-tr-out")
        qib("Credit Card **9126\nPayment of QAR 2,000.00 received. Thank you.\nCredit Limit: QAR 6,366.00\nFor assistance 44448444",
            at(ago(1), 9, 16), "demo-tr-in")
        Ledger.linkTransfers(&d)
        d.cards = [CardMeta(key: "c:9126", name: ar ? "بطاقة السفر" : "Travel card", limit: 10000)]
        // the same delivery order recorded twice (for the clean-up screen)
        for (i, mins) in [0, 1].enumerated() {
            d.transactions.append(Transaction(id: "demo-dup\(i)", date: at(ago(2), 13, 20 + mins), amount: 58.5, amountHome: 58.5, kind: .debit,
                                              merchant: "Talabat", merchantKey: SMSParser.merchantKey("Talabat"), categoryID: "food", card: "4458",
                                              bank: "QNB", source: .sms, title: names["Talabat"]))
        }
        d.lastBackup = now.addingTimeInterval(-3 * 3600)

        // goals, a challenge, and a trip with friends
        let cal2 = Calendar.current
        func ym(_ y: Int, _ m: Int) -> Date? { cal2.date(from: DateComponents(year: y, month: m, day: 15)) }
        d.goals = [
            Goal(id: "demo-goal1", name: ar ? "صلالة الصيف" : "Summer in Salalah", icon: "beach", target: 6000, saved: 4200, deadline: ym(2027, 6)),
            Goal(id: "demo-goal2", name: ar ? "صندوق الطوارئ" : "Emergency fund", icon: "shield", target: 30000, saved: 9000),
            Goal(id: "demo-goal3", name: ar ? "آيفون 18" : "iPhone 18", icon: "phone", target: 5200, saved: 1100, deadline: ym(2027, 9)),
        ]
        d.challenges = [Challenge(categoryID: "coffee", days: 7, start: cal.date(byAdding: .day, value: -3, to: start) ?? start, fine: 5)]
        let kh = SplitMember(name: ar ? "خالد" : "Khalid"), sa = SplitMember(name: ar ? "سعود" : "Saud"), na = SplitMember(name: ar ? "ناصر" : "Nasser")
        let all = [Split.me, kh.id, sa.id, na.id]
        d.splits = [Split(id: "demo-split", name: ar ? "رحلة صلالة" : "Salalah trip", icon: "beach",
                          members: [SplitMember(id: Split.me, name: ar ? "أنت" : "You"), kh, sa, na],
                          expenses: [
                            SplitExpense(title: ar ? "الفندق" : "Hotel", amount: 1100, paidBy: Split.me, among: all),
                            SplitExpense(title: ar ? "عشاء الحافة" : "Dinner at Al Haffa", amount: 205, paidBy: Split.me, among: all),
                            SplitExpense(title: ar ? "بنزين" : "Fuel", amount: 570, paidBy: kh.id, among: all),
                            SplitExpense(title: ar ? "غداء وقهوة" : "Lunch and coffee", amount: 570, paidBy: sa.id, among: all),
                            SplitExpense(title: ar ? "تذاكر الحديقة" : "Park tickets", amount: 975, paidBy: na.id, among: all),
                          ])]
        return d
    }

    @MainActor
    static func apply(nav: Nav) {
        switch screen ?? "" {
        case "txs": nav.tab = .txs
        case "txs-review": nav.tab = .txs; nav.txFilter = "@review"
        case "plan": nav.tab = .plan
        case "planned": nav.tab = .plan; nav.sheet = .planned("demo-ins")
        case "mb": nav.tab = .plan; nav.sheet = .merchantBudget("demo-mb")
        case "fixed": nav.tab = .plan; nav.sheet = .fixedPlan
        case "analytics", "analytics-trends", "analytics-cal", "insights", "insights-day", "analytics-year", "analytics-year-trends",
             "analytics-year-cal", "analytics-prev": nav.tab = .analytics
        case "settings", "settings-notif": nav.path = [.settings]
        case "review": nav.path = [.review]
        case "pick": nav.path = [.review]; nav.sheet = .pickCategory("demo-snoonu", review: true)
        case "detail": nav.path = [.detail("demo-woqod")]
        case "refund": nav.path = [.detail("demo-uber")]
        case "subs", "goals", "split": nav.tab = .plan
        case "split-detail": nav.tab = .plan; nav.path = [.split("demo-split")]
        case "goal": nav.tab = .plan; nav.sheet = .goal("demo-goal1")
        case "challenge-new": nav.tab = .plan; nav.sheet = .challenge
        case "assistant": nav.sheet = .assistant
        case "story", "story2", "story3": nav.showReview = true
        case "add-eur": nav.sheet = .add(paste: false)
        case "import", "import-pdf", "import-csv", "import-test": nav.path = [.settings]; nav.sheet = .importFile
        case "receipt-test": nav.sheet = .add(paste: false)
        case "settings-cur": nav.path = [.settings]
        case "add", "add-receipt": nav.sheet = .add(paste: false)
        case "add-paste": nav.sheet = .add(paste: true)
        case "newcat": nav.sheet = .newCategory(forTx: nil)
        case "editcat": nav.sheet = .editCategory("grocery")
        case "budget": nav.sheet = .budget
        case "guide", "guide-off": nav.path = [.guide]
        case "rename": nav.path = [.detail("demo-woqod")]; nav.sheet = .rename("demo-woqod")
        case "newcat-barber": nav.sheet = .newCategory(forTx: nil)
        case "categories": nav.path = [.categories]
        case "lock": break   // AppLock shows its cover by itself
        case "backup-pass": nav.path = [.settings, .backup]
        case "cards": nav.path = [.cards]
        case "card": nav.path = [.cards, .card("c:9126")]
        case "card-debit": nav.path = [.cards, .card("c:3")]
        case "transfer": nav.path = [.detail("demo-tr-out")]
        case "settings-data": nav.path = [.settings]
        case "dupes": nav.path = [.settings, .dupes]
        case "trips": nav.tab = .analytics; nav.path = [.trips]
        case "trip":
            nav.tab = .analytics
            var path: [Route] = [.trips]
            if let t = Ledger.trips(Store.shared.data).first { path.append(.trip(t.id)) }
            nav.path = path
        case "backup":
            // two backups to list (the simulator's own folder; the real data file is never touched in this mode)
            let now = Date()
            _ = try? Backup.write(Store.shared.data, now: now.addingTimeInterval(-3 * 3600), password: "demo-password")
            _ = try? Backup.write(Store.shared.data, now: now.addingTimeInterval(-27 * 3600), note: "before-restore", password: "demo-password")
            nav.path = [.settings, .backup]
        default: break
        }
    }
}
