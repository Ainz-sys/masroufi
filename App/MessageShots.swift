import UIKit
import ImageIO

/// Screenshots of the Messages app: the bank's bubbles are read like pasted messages, several transactions per picture.
/// A message's own date wins; otherwise the time Messages prints above it ("Today 9:41 AM", "أمس ١٠:٠٥ ص").
enum MessageShots {
    struct Line { var text: String; var box: CGRect }
    static var lastDebug = ""

    /// The message bubbles in a screenshot, as rects in Vision's coordinates (0…1, origin bottom left).
    /// A bubble is a filled shape: on its rows the colour stays off the background for a long stretch,
    /// where the times and names between bubbles are only letters. nil when the background isn't one plain colour.
    static func bubbleRegions(_ cg: CGImage) -> [CGRect]? {
        let w = 420
        let h = Int(Double(cg.height) * Double(w) / Double(cg.width))
        guard h > 50 else { return nil }
        var px = [UInt8](repeating: 0, count: w * h)
        let ok = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        // the background: the colour at the screen's far edges, if it's one plain colour
        var hist = [Int](repeating: 0, count: 256)
        var samples = 0
        for y in Int(Double(h) * 0.12)..<Int(Double(h) * 0.88) {
            for x in [2, 4, w - 3, w - 5] { hist[Int(px[y * w + x])] += 1; samples += 1 }
        }
        guard let bg = hist.indices.max(by: { hist[$0] < hist[$1] }) else { return nil }
        let near = (max(0, bg - 8)...min(255, bg + 8)).reduce(0) { $0 + hist[$1] }
        guard samples > 0, Double(near) / Double(samples) > 0.8 else { return nil }
        // long runs of non-background on each row, joined to the runs touching them on the row above
        let minRun = w / 10
        struct Run { var x0: Int; var x1: Int; var y: Int; var id: Int }
        var parent: [Int] = []
        func find(_ i: Int) -> Int { var i = i; while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }; return i }
        var prevRuns: [Run] = []
        var allRuns: [Run] = []
        for y in 0..<h {
            var runs: [Run] = []
            var x = 0
            while x < w {
                if abs(Int(px[y * w + x]) - bg) > 12 {
                    let s = x
                    while x < w && abs(Int(px[y * w + x]) - bg) > 12 { x += 1 }
                    if x - s >= minRun {
                        let id = parent.count
                        parent.append(id)
                        runs.append(Run(x0: s, x1: x - 1, y: y, id: id))
                    }
                } else { x += 1 }
            }
            for r in runs {
                for p in prevRuns where p.x0 <= r.x1 && r.x0 <= p.x1 {
                    let a = find(r.id), b = find(p.id)
                    if a != b { parent[a] = b }
                }
            }
            allRuns += runs
            prevRuns = runs
        }
        var boxes: [Int: (Int, Int, Int, Int)] = [:]          // x0, x1, y0, y1 in pixels, y down
        for r in allRuns {
            let k = find(r.id)
            if let b = boxes[k] { boxes[k] = (min(b.0, r.x0), max(b.1, r.x1), min(b.2, r.y), max(b.3, r.y)) }
            else { boxes[k] = (r.x0, r.x1, r.y, r.y) }
        }
        return boxes.values.filter { $0.3 - $0.2 >= max(6, h / 120) && $0.1 - $0.0 >= w / 8 && $0.1 - $0.0 < w - 4 }.map { b in
            CGRect(x: CGFloat(b.0) / CGFloat(w), y: 1 - CGFloat(b.3 + 1) / CGFloat(h),
                   width: CGFloat(b.1 - b.0 + 1) / CGFloat(w), height: CGFloat(b.3 - b.2 + 1) / CGFloat(h))
        }
    }

    /// When the screenshot was taken, so "Today", "Yesterday" and "Thursday" mean the right days.
    static func taken(_ data: Data) -> Date? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else { return nil }
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        guard let s = (exif?[kCGImagePropertyExifDateTimeOriginal] as? String) ?? (tiff?[kCGImagePropertyTIFFDateTime] as? String) else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return f.date(from: s)
    }

    static let weekdays: [String: Int] = [
        "sunday": 1, "sun": 1, "monday": 2, "mon": 2, "tuesday": 3, "tue": 3, "tues": 3, "wednesday": 4, "wed": 4,
        "thursday": 5, "thu": 5, "thur": 5, "thurs": 5, "friday": 6, "fri": 6, "saturday": 7, "sat": 7,
        "الأحد": 1, "الاحد": 1, "الاثنين": 2, "الإثنين": 2, "الثلاثاء": 3, "الأربعاء": 4, "الاربعاء": 4, "الخميس": 5, "الجمعة": 6, "السبت": 7]
    static let timeRE = try! NSRegularExpression(pattern: #"(?<!\d)(\d{1,2})[:.](\d{2})(?!\d)\s*(am|pm|a\.m\.|p\.m\.|ص|م)?"#, options: .caseInsensitive)

    /// "Today 10:32 AM", "Yesterday 21:15", "Thursday 8:02 PM", "Thu, 10 Dec at 20:02", "اليوم ٦:١٥ م" → the moment it stands for.
    static func stamp(_ raw: String, ref: Date) -> Date? {
        let s0 = SMSParser.normalize(raw).trimmingCharacters(in: .whitespaces)
        let s = s0.lowercased()
        guard s.count <= 42 else { return nil }
        let ns = s as NSString
        guard let tm = timeRE.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        var h = Int(ns.substring(with: tm.range(at: 1))) ?? 0
        let mi = Int(ns.substring(with: tm.range(at: 2))) ?? 0
        if tm.range(at: 3).location != NSNotFound {
            let ap = ns.substring(with: tm.range(at: 3))
            let pm = ap.hasPrefix("p") || ap == "م"
            if pm && h < 12 { h += 12 }
            if !pm && h == 12 { h = 0 }
        }
        guard h < 24, mi < 60 else { return nil }
        let cal = Calendar.current
        let today = cal.startOfDay(for: ref)
        let words = s.split(whereSeparator: { !$0.isLetter }).map(String.init)
        var day: Date? = nil
        if words.contains("today") || words.contains("اليوم") { day = today }
        else if words.contains("yesterday") || words.contains("أمس") || words.contains("امس") { day = cal.date(byAdding: .day, value: -1, to: today) }
        else if let d = SMSParser.findDate(s0) { day = cal.startOfDay(for: d.0) }
        else if let wd = words.compactMap({ weekdays[$0] }).first {
            for back in 1...7 {
                if let d = cal.date(byAdding: .day, value: -back, to: today), cal.component(.weekday, from: d) == wd { day = d; break }
            }
        } else if words.isEmpty || words.allSatisfy({ ["am", "pm", "ص", "م", "text", "message", "sms", "imessage", "رسالة", "نصية"].contains($0) }) {
            day = today                       // just a time: today's
        }
        guard let dd = day else { return nil }
        return cal.date(bySettingHour: h, minute: mi, second: 0, of: dd)
    }

    /// Bubbles → transactions. nil when the picture has no bank message in it.
    /// The small grey times are read again from a 3× enlargement: "٦:١٥" is easy to misread at that size.
    static func reread(_ line: Line, in cg: CGImage) async -> String? {
        let W = CGFloat(cg.width), H = CGFloat(cg.height)
        let b = line.box
        let pad = b.height * H * 0.6
        let rect = CGRect(x: max(0, b.minX * W - pad * 2), y: max(0, (1 - b.maxY) * H - pad),
                          width: min(W, b.width * W + pad * 4), height: min(H, b.height * H + pad * 2)).integral
        guard rect.width > 4, rect.height > 4, let crop = cg.cropping(to: rect) else { return nil }
        let scale: CGFloat = 3
        let size = CGSize(width: rect.width * scale, height: rect.height * scale)
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        let big = UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            ctx.cgContext.interpolationQuality = .high
            UIImage(cgImage: crop).draw(in: CGRect(origin: .zero, size: size))
        }
        guard let bcg = big.cgImage else { return nil }
        let arabic = line.text.unicodeScalars.contains { (0x0621...0x064A).contains($0.value) || (0x0660...0x0669).contains($0.value) }
        let cells = await OCR.cells(bcg, languages: arabic ? OCR.arabic : OCR.latin)
        let t = cells.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ")
        return t.isEmpty ? nil : t
    }

    /// A bubble with Arabic in it, read again on its own and twice as large: on the whole screen the Arabic reader
    /// sometimes takes a bubble's three lines for one and garbles them.
    static func rereadBubble(_ region: CGRect, in cg: CGImage) async -> [Line]? {
        let W = CGFloat(cg.width), H = CGFloat(cg.height)
        let rect = CGRect(x: region.minX * W, y: (1 - region.maxY) * H, width: region.width * W, height: region.height * H)
            .insetBy(dx: -8, dy: -8).intersection(CGRect(x: 0, y: 0, width: W, height: H)).integral
        guard rect.width > 10, rect.height > 10, let crop = cg.cropping(to: rect) else { return nil }
        let size = CGSize(width: rect.width * 2, height: rect.height * 2)
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        let big = UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            ctx.cgContext.interpolationQuality = .high
            UIImage(cgImage: crop).draw(in: CGRect(origin: .zero, size: size))
        }
        let cells = await OCR.cells(big)
        guard !cells.isEmpty else { return nil }
        return cells.map { c in
            let b = c.box
            let minY = 1 - (rect.maxY - b.minY * rect.height) / H, maxY = 1 - (rect.maxY - b.maxY * rect.height) / H
            return Line(text: c.text, box: CGRect(x: (rect.minX + b.minX * rect.width) / W, y: minY,
                                                  width: b.width * rect.width / W, height: maxY - minY))
        }.sorted { $0.box.midY > $1.box.midY }
    }

    static func read(_ data: Data, image: UIImage, cells: [OCRCell], existing: AppData) async -> ImportResult? {
        let ref = taken(data) ?? Date()
        // one line per piece of text the reader found (bubbles are found by shape, so lines needn't be glued across)
        let lines = cells.map { Line(text: $0.text, box: $0.box) }.sorted { $0.box.midY > $1.box.midY }   // top of the screen first
        let hs = lines.map(\.box.height).sorted()
        guard !hs.isEmpty else { return nil }
        let lh = hs[hs.count / 2]
        let regions = image.cgImage.flatMap { bubbleRegions($0) } ?? []
        func inBubble(_ l: Line) -> Bool { regions.contains { $0.contains(CGPoint(x: l.box.midX, y: l.box.midY)) } }
        // the times between bubbles (never a line inside a bubble), read again larger
        var stamps: [Int: Date] = [:]
        for (i, l) in lines.enumerated() where abs(l.box.midX - 0.5) < 0.13 && l.box.width < 0.62 && !inBubble(l) && stamp(l.text, ref: ref) != nil {
            if let cg = image.cgImage, let again = await reread(l, in: cg), let st = stamp(again, ref: ref) { stamps[i] = st }
            else { stamps[i] = stamp(l.text, ref: ref) }
        }

        // lines → bubbles. Best: the bubbles' own grey shapes found in the picture, each line belonging to the shape
        // it sits in (so an Arabic line over an English one in the same bubble stays together). Without them
        // (a picture background): lines close together and in the same column.
        struct Bubble { var lines: [Line]; var stamp: Date?; var firstAfterStamp: Bool }
        var bubbles: [Bubble] = []
        var stampNow: Date? = nil
        var fresh = false
        var debug = ""
        if !regions.isEmpty {
            var owner = [Int: Int]()
            for (i, l) in lines.enumerated() where stamps[i] == nil {
                let c = CGPoint(x: l.box.midX, y: l.box.midY)
                if let r = regions.indices.filter({ regions[$0].contains(c) }).min(by: { regions[$0].width * regions[$0].height < regions[$1].width * regions[$1].height }) {
                    owner[i] = r
                }
            }
            // stamps and bubbles in screen order
            enum Event { case stamp(Date), bubble(Int) }
            var events: [(CGFloat, Event)] = stamps.map { (lines[$0.key].box.midY, Event.stamp($0.value)) }
            for r in Set(owner.values) { events.append((regions[r].maxY, Event.bubble(r))) }
            for (_, e) in events.sorted(by: { $0.0 > $1.0 }) {
                switch e {
                case .stamp(let d): stampNow = d; fresh = true
                case .bubble(let r):
                    var ls = owner.filter { $0.value == r }.map(\.key).sorted().map { lines[$0] }
                    let arabic = ls.contains { $0.text.unicodeScalars.contains { (0x0621...0x064A).contains($0.value) } }
                    if arabic, let cg = image.cgImage, let again = await rereadBubble(regions[r], in: cg) { ls = again }
                    bubbles.append(Bubble(lines: ls, stamp: stampNow, firstAfterStamp: fresh))
                    fresh = false
                }
            }
            if Demo.active {
                debug = "regions=\(regions.count)\n" + bubbles.enumerated().map { bi, b in
                    "  bubble \(bi): " + b.lines.map(\.text).joined(separator: " / ")
                }.joined(separator: "\n") + "\n" + lines.enumerated().map { i, l in
                    String(format: "  [%@] x%.2f-%.2f y%.2f-%.2f %@", stamps[i] != nil ? "T" : owner[i].map { "b\($0)" } ?? "-",
                           l.box.minX, l.box.maxX, l.box.minY, l.box.maxY, l.text)
                }.joined(separator: "\n")
            }
        } else {
            var current: [Line] = []
            func flush() {
                guard !current.isEmpty else { return }
                bubbles.append(Bubble(lines: current, stamp: stampNow, firstAfterStamp: fresh))
                fresh = false
                current = []
            }
            for (i, l) in lines.enumerated() {
                if let st = stamps[i] { flush(); stampNow = st; fresh = true; continue }
                if let last = current.last {
                    let gap = last.box.minY - l.box.maxY
                    let overlap = min(last.box.maxX, l.box.maxX) - max(last.box.minX, l.box.minX)
                    let sameColumn = abs(last.box.minX - l.box.minX) < 0.05 || abs(last.box.maxX - l.box.maxX) < 0.05
                        || overlap > 0.6 * min(last.box.width, l.box.width)
                    if gap > lh * 0.75 || !sameColumn { flush() }
                }
                current.append(l)
            }
            flush()
            if Demo.active { debug = "regions=none\n" }
        }
        lastDebug = debug

        // bubble texts → messages; the Arabic and English halves of one message (one bubble, or two bubbles
        // one right under the other) become one transaction
        struct Item { var p: ParsedSMS; var raw: String; var bubble: Int; var k: Int }
        var items: [Item] = []
        for (bi, b) in bubbles.enumerated() {
            let text = b.lines.map(\.text).joined(separator: "\n")
            for (k, item) in Ledger.parseMany(text).enumerated() {
                if let last = items.last, last.bubble == bi - 1, k == 0, bubbles[bi].stamp == bubbles[last.bubble].stamp,
                   !bubbles[bi].firstAfterStamp || bubbles[bi].stamp == nil,
                   SMSParser.sameBilingual(last.p, last.raw, item.0, item.1) {
                    let m = SMSParser.mergeBilingual((last.p, last.raw), item)
                    items[items.count - 1].p = m.0; items[items.count - 1].raw = m.1
                    continue
                }
                items.append(Item(p: item.0, raw: item.1, bubble: bi, k: k))
            }
        }

        var rows: [ImportRow] = []
        let firstStamp = bubbles.compactMap(\.stamp).first
        for it in items {
            let b = bubbles[it.bubble], k = it.k
            do {
                let (p, raw) = (it.p, it.raw)
                var date = p.date, hasTime = p.hasTime, guessed = false
                if date == nil {
                    if let st = b.stamp {
                        date = st
                        hasTime = b.firstAfterStamp && k == 0       // the time printed is the first message's own
                    } else {                                            // above the first time on the screen: day unknown
                        date = firstStamp ?? ref
                        hasTime = false
                        guessed = true
                    }
                } else if !hasTime, let st = b.stamp, let d = date, Calendar.current.isDate(d, inSameDayAs: st), b.firstAfterStamp && k == 0 {
                    date = st; hasTime = true
                }
                guard var when = date else { continue }
                if !hasTime { when = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: when) ?? when }
                var row = ImportRow(date: when, hasTime: hasTime, amountHome: p.amountHome, amount: p.amount, currency: p.currency, kind: p.kind,
                                    merchant: p.merchant, raw: raw.trimmingCharacters(in: .whitespacesAndNewlines))
                row.title = existing.merchantNames[p.merchantKey]
                row.categoryID = p.kind == .credit ? nil : SMSParser.categorize(p, merchantMap: existing.merchantMap)
                row.card = p.card; row.account = p.account; row.balance = p.balance; row.bank = p.bank
                row.source = .sms
                row.dateGuess = guessed
                row.include = !guessed
                rows.append(row)
            }
        }
        guard !rows.isEmpty else { return nil }
        Dedupe.markMessages(&rows, existing: existing.transactions)
        var res = ImportResult(kind: .messages, rows: rows, bank: rows.first(where: { !$0.bank.isEmpty })?.bank ?? "", checked: 0, checkable: 0, scanned: true)
        res.via = "messages"
        return res
    }
}

extension Dedupe {
    /// Messages against what's already in the app: the same text, or the same amount at (nearly) the same time.
    /// Two coffees of 12.00 the same afternoon stay two when their times or balances differ.
    static func markMessages(_ rows: inout [ImportRow], existing: [Transaction]) {
        let cal = Calendar.current
        var used = Set<String>()
        for i in rows.indices {
            let r = rows[i]
            let rawN = SMSParser.normalize(r.raw)
            let key = SMSParser.merchantKey(r.merchant)
            var hit: Transaction? = nil
            for x in existing where !used.contains(x.id) && x.kind == r.kind && abs(x.amountHome - r.amountHome) < 0.005 {
                if !x.raw.isEmpty && SMSParser.normalize(x.raw) == rawN { hit = x; break }
                if x.source == .sms, let xb = x.balance, let rb = r.balance, abs(xb - rb) > 0.005 { continue }
                let days = abs(cal.dateComponents([.day], from: cal.startOfDay(for: x.date), to: cal.startOfDay(for: r.date)).day ?? 99)
                let sameMerchant = !key.isEmpty && key == x.merchantKey
                if r.dateGuess {
                    if days <= 7 && sameMerchant { hit = x; break }
                    continue
                }
                if r.hasTime && !x.noTime && x.source != .statement {
                    if abs(x.date.timeIntervalSince(r.date)) <= 20 * 60 { hit = x; break }
                    continue
                }
                if days == 0 && (sameMerchant || x.merchant.isEmpty || r.merchant.isEmpty) { hit = x; break }
                if days <= 2 && sameMerchant && x.source == .statement { hit = x; break }      // statements show the posting day
                if days == 0 && x.source == .statement { hit = x; break }
            }
            if let h = hit { rows[i].duplicate = true; rows[i].include = false; used.insert(h.id) }
        }
    }
}
