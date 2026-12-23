import Foundation

/// Result of reading one bank SMS.
struct ParsedSMS {
    var kind: TxKind
    var amount: Double
    var currency: String
    var amountHome: Double
    var merchant: String
    var merchantKey: String
    var card: String
    var account: String
    var balance: Double?
    var date: Date?
    var hasTime: Bool
    var bank: String
    var normalized: String
    /// What was read (merchant, card, account, date, amounts) as ranges in `normalized`, for highlighting.
    var marks: [NSRange] = []
    /// A credit card's limit still free after this purchase ("Credit Limit: QAR 1,437.49").
    var limitLeft: Double? = nil
}

// MARK: - Regex helpers

private func rx(_ pattern: String, caseInsensitive: Bool = true) -> NSRegularExpression {
    // Patterns are constants written below; a failure here is a programming error.
    try! NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : [])
}

private extension NSRegularExpression {
    func first(_ s: String) -> NSTextCheckingResult? {
        firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length))
    }
    func test(_ s: String) -> Bool { first(s) != nil }
    func all(_ s: String) -> [NSTextCheckingResult] {
        matches(in: s, range: NSRange(location: 0, length: (s as NSString).length))
    }
    func replace(_ s: String, with t: String) -> String {
        stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: t)
    }
}

private func group(_ m: NSTextCheckingResult, _ i: Int, in s: String) -> String? {
    guard i < m.numberOfRanges else { return nil }
    let r = m.range(at: i)
    guard r.location != NSNotFound else { return nil }
    return (s as NSString).substring(with: r)
}

// MARK: - Parser

/// Reads English and Arabic bank messages (QNB, QIB, CBQ, Doha Bank and similar Gulf formats).
enum SMSParser {
    static let toQAR: [String: Double] = ["QAR": 1, "USD": 3.64, "SAR": 0.9707, "AED": 0.9912, "KWD": 11.85, "BHD": 9.68,
                                          "OMR": 9.46, "EUR": 3.95, "GBP": 4.62, "EGP": 0.075, "INR": 0.0435, "TRY": 0.106]

    static let curSrc = #"QAR|QR|Q\.R\.?|US\$|USD|SAR|SR|AED|EUR|GBP|KWD|BHD|OMR|EGP|INR|TRY|CHF|SEK|NOK|DKK|PLN|CZK|HUF|RON|ISK|GEL|AZN|JOD|MAD|PKR|THB|MYR|IDR|SGD|JPY|CNY|RMB|KRW|AUD|CAD|ZAR|\$|€|£|₹|₺|₾|₼|฿|₩|¥|zł|Kč|جنيه\s+(?:إ|ا)سترليني|باوند|فرنك(?:\s+سويسري)?|ليرة(?:\s+تركية)?|ر\.?\s?ق\.?|ر\.?\s?س\.?|ر\.?\s?ع\.?|د\.?\s?إ\.?|د\.?\s?ك\.?|د\.?\s?ب\.?|ج\.?\s?م\.?|ريال\s+قطري|ريال\s+سعودي|ريالات|ريال|درهم|دولار|يورو"#
    static let numSrc = #"\d{1,3}(?:,\d{3})+(?:\.\d{1,3})?|\d+(?:\.\d{1,3})?"#
    static let pairRE = rx("(?:(" + curSrc + ")\\s?(" + numSrc + "))|(?:(" + numSrc + ")\\s?(" + curSrc + ")(?![A-Za-z]))")

    static let curCodes: [(NSRegularExpression, String)] = [
        (rx(#"^(?:QAR|QR|Q\.R\.?|ر\.?\s?ق\.?|ريال(?:\s+قطري)?|ريالات?)$"#), "QAR"),
        (rx(#"^(?:SAR|SR|ر\.?\s?س\.?|ريال\s+سعودي)$"#), "SAR"),
        (rx(#"^(?:AED|د\.?\s?إ\.?|درهم)$"#), "AED"),
        (rx(#"^(?:USD|\$|US\$|دولار)$"#), "USD"),
        (rx(#"^(?:EUR|€|يورو)$"#), "EUR"),
        (rx(#"^(?:GBP|£|جنيه\s+(?:إ|ا)سترليني|باوند)$"#), "GBP"),
        (rx(#"^(?:CHF|فرنك(?:\s+سويسري)?)$"#), "CHF"),
        (rx(#"^(?:PLN|zł)$"#), "PLN"),
        (rx(#"^(?:CZK|Kč)$"#), "CZK"),
        (rx(#"^(?:GEL|₾)$"#), "GEL"),
        (rx(#"^(?:AZN|₼)$"#), "AZN"),
        (rx(#"^(?:THB|฿)$"#), "THB"),
        (rx(#"^(?:KRW|₩)$"#), "KRW"),
        (rx(#"^(?:JPY|¥)$"#), "JPY"),
        (rx(#"^(?:CNY|RMB)$"#), "CNY"),
        (rx(#"^(?:SEK|NOK|DKK|HUF|RON|ISK|JOD|MAD|PKR|MYR|IDR|SGD|AUD|CAD|ZAR)$"#), "="),
        (rx(#"^(?:KWD|د\.?\s?ك\.?)$"#), "KWD"),
        (rx(#"^(?:BHD|د\.?\s?ب\.?)$"#), "BHD"),
        (rx(#"^(?:OMR|ر\.?\s?ع\.?)$"#), "OMR"),
        (rx(#"^(?:EGP|ج\.?\s?م\.?)$"#), "EGP"),
        (rx(#"^(?:INR|₹)$"#), "INR"),
        (rx(#"^(?:TRY|₺|ليرة(?:\s+تركية)?)$"#), "TRY"),
    ]

    static let skipRE = rx(#"\b(?:otp|one[\s-]?time\s+(?:password|passcode|pin)|verification\s+code|activation\s+code|do\s+not\s+share|never\s+share)\b|رمز\s+(?:التحقق|التفعيل|الدخول|سري)|كلمة\s+(?:المرور|السر)\s+لمرة|لا\s+تشارك"#)
    static let declinedRE = rx(#"\b(?:declined|unsuccessful|failed|rejected|insufficient|not\s+(?:been\s+)?(?:processed|completed|approved)|could\s+not)\b|مرفوض|رفض|لم\s+تتم|لم\s+يتم|غير\s+ناجح|فشل|رصيد\s+غير\s+كاف"#)
    static let paymentInRE = rx(#"\bpayment\b[^\n]{0,60}?\breceived\b|\breceived\b[^\n]{0,30}?\bpayment\b|thank\s+you\s+for\s+(?:your\s+)?payment|تم\s+استلام\s+(?:دفعة|سداد|مبلغ\s+السداد)"#)
    static let cardWordRE = rx(#"\bcard\b|بطاق"#)
    /// "Payment of QAR 500 received for Credit Card **9126": money arriving on a card from the person's account.
    static func isCardPaymentIn(_ s: String) -> Bool { paymentInRE.test(s) && cardWordRE.test(s) }
    static let creditRE = rx(#"\b(?:credited|credit(?!\s*card)(?:ed)?\s+(?:of|to|in|transaction)|deposit(?:ed)?|received|salary|refund(?:ed)?|reversal|reversed|cash\s*back|inward|transfer\s+from|added\s+to)\b|إيداع|ايداع|أودع|اودع|تمت?\s+إضافة|اضافة\s+مبلغ|راتب|استرداد|استرجاع|مرتجع|حوالة\s+واردة|تحويل\s+وارد|دائن"#)
    static let debitRE = rx(#"\b(?:debit(?:ed)?|purchase[sd]?|spent|paid|payment|withdrawn|withdrawal|atm|pos|used\s+(?:for|at)|charged|transfer(?:red)?\s+to|sent\s+to|outward|deducted)\b|شراء|مشتريات|خصم|سحب|دفع|سداد|مدين|حوالة\s+صادرة|تحويل\s+صادر|استخدام\s+بطاقت|تم\s+استخدام"#)
    static let promoRE = rx(#"\b(?:offer|promo|discount|win|enjoy|get\s+\d+%|cashback\s+up\s+to|apply\s+now|click|visit)\b|عرض|خصم\s+\d+\s?%|اربح|استمتع|سارع"#)
    static let reversalRE = rx(#"\b(?:refund(?:ed)?|reversal|reversed|chargeback)\b|استرداد|استرجاع|مسترد|مرتجع|عكس\s+(?:عملية|مبلغ|العملية)|عملية\s+عكسية"#)
    static let strongRE = rx(#"\b(?:debited|credited|purchase\s+of|was\s+used|transaction\s+of|withdrawal\s+of|transferred|deposited|paid|spent)\b|تم\s+(?:خصم|إيداع|ايداع|سحب|تحويل|استخدام|شراء|دفع)|عملية\s+شراء|بمبلغ"#)
    static let atRE = rx(#"\b(?:at|@)\s"#)
    static let ladaRE = rx("لدى|عند")
    static let debitTxRE = rx(#"\bdebit\s+(?:transaction|card\s+transaction|purchase)"#)
    static let balBeforeRE = rx(#"(?:new\s+balance|avl\.?\s*bal(?:ance)?|available\s+(?:balance|limit|amount)|available|current\s+balance|closing\s+balance|ledger\s+balance|bal(?:ance)?|الرصيد(?:\s+(?:المتاح|المتوفر|الحالي|الجديد|المتبقي))?|رصيدك(?:\s+(?:المتاح|الحالي))?|المتاح|رصيد)\s*(?:is|:|=|-|هو)?\s*$"#)
    static let limitBeforeRE = rx(#"(?:limit|الحد)\s*(?:is|:)?\s*$"#)

    static let stopEN = #"(?:current\s+account|savings?\s+account|to\s+(?:current|saving|your|card|account|a/c)\b|on|from|using|with|via|dated?|for|credit\s+limit|limit\b|new\s+balance|avl|available|bal(?:ance)?\b|ref|reference|if\s+you|card|account|acct|a/c|thank|call|txn|\d{1,2}[/.-]\d{1,2}[/.-]\d{2,4}|qar\b|qr\b|usd\b|at\s+\d)"#
    static let merchantEN: [NSRegularExpression] = [
        rx(#"\b(?:at|@)\s+(.+?)(?=\s+"# + stopEN + #"|[.,;:!]\s|[;!]|$)"#),
        rx(#"\b(?:paid\s+to|payment\s+to|transfer(?:red)?\s+to|sent\s+to|to)\s+(.+?)(?=\s+"# + stopEN + #"|[.,;:!]\s|[;!]|$)"#),
        rx(#"\b(?:transfer\s+from|received\s+from|from)\s+(?!card|account|acct|a/c|your)(.+?)(?=\s+"# + stopEN + #"|[.,;:!]\s|[;!]|$)"#),
    ]
    static let stopAR = #"(?:بتاريخ|في\s+\d|بمبلغ|بقيمة|الرصيد|رصيد|المتاح|باستخدام|بواسطة|من\s+(?:حساب|بطاقة)|على\s+(?:حساب|بطاقة)|رقم|للاستفسار|يوم|الساعة|\d{1,2}[/.-]\d{1,2})"#
    static let merchantAR: [NSRegularExpression] = [
        rx(#"(?:لدى|عند|من\s+متجر|في\s+متجر|التاجر)\s*:?\s*(.+?)(?=\s+"# + stopAR + #"|[،,.؛]|$)"#),
        rx(#"(?:إلى|الى|لصالح)\s+(?!حساب|بطاقة)(.+?)(?=\s+"# + stopAR + #"|[،,.؛]|$)"#),
        rx(#"(?:في|من)\s+(?!حساب|بطاقة|رصيد|تاريخ|يوم)([A-Za-z][^،,.؛]*?)(?=\s+"# + stopAR + #"|[،,.؛]|$)"#),
    ]
    static let latin3RE = rx("[A-Za-z]{3}")
    static let latinRE = rx("[A-Za-z]")
    // "CORNER BARBERS" and "The Grand Hotel" are shops; "the card…", "your account…" aren't
    static let badStartRE = rx(#"^(?:(?:your|you|card|account|acct|qar)\b|the\s+(?:card|account|amount|transaction|bank)\b|\d)"#)
    static let atmRE = rx(#"\batm\b|سحب\s+نقدي|صراف|cash\s*withdrawal"#)
    static let cardRE = rx(#"(?:card|بطاقة|بطاقتك)[^0-9*xX•]{0,24}(?:ending\s+(?:with\s+)?|no\.?\s*|المنتهية\s*(?:ب|بـ)?\s*|رقم\s*)?[*xX•.]*\s?(\d{1,4})\b"#)
    static let accountRE = rx(#"(?:account|acct|a/c|حساب|حسابك)[^0-9*xX]{0,24}[0-9*xX]*?(\d{3,4})\b"#)
    static let banks: [(NSRegularExpression, String)] = [
        (rx(#"\bQNB\b|قطر\s+الوطني"#), "QNB"), (rx(#"\bQIIB\b|الدولي\s+الإسلامي"#), "QIIB"), (rx(#"\bQIB\b|قطر\s+الإسلامي|\b4419\s?2022\b|\b4444\s?8444\b"#), "QIB"),
        (rx(#"\bCBQ\b|commercial\s*bank|التجاري"#), "CBQ"), (rx(#"doha\s*bank|بنك\s+الدوحة"#), "Doha Bank"), (rx("dukhan|دخان"), "Dukhan Bank"),
        (rx(#"al\s*rayan|الريان"#), "Masraf Al Rayan"), (rx(#"\bahli\b|الأهلي"#), "Ahli Bank"),
    ]
    static let trailRE = rx(#"(?:\s+(?:doha|qatar|qat|qa|w\.?l\.?l\.?|l\.?l\.?c\.?|co\.?|est\.?|ltd\.?|wll))+\s*$"#)
    static let dateRE = rx(#"(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4})(?:[\s,T]+(?:at\s+)?(\d{1,2}):(\d{2})(?::(\d{2}))?\s*(am|pm|ص|م)?)?"#)
    static let isoDateRE = rx(#"(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})(?:[\sT,]+(?:at\s+)?(\d{1,2}):(\d{2})(?::\d{2})?\s*(am|pm|ص|م)?)?"#)
    /// "12-Dec-2026", "12 Dec 26", "12DEC2026", "12 ديسمبر 2026" (+ optional time)
    static let monthNameRE = rx(#"\b(\d{1,2})[\s\-/.]?(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?|يناير|فبراير|مارس|ابريل|أبريل|إبريل|مايو|يونيو|يوليو|اغسطس|أغسطس|سبتمبر|اكتوبر|أكتوبر|نوفمبر|ديسمبر)(?![a-z؀-ۿ])\.?[\s\-/.,]*(\d{4}|\d{2}(?!\d|:))?(?:[\s,T]*(?:at\s+|الساعة\s+)?(\d{1,2}):(\d{2})(?::\d{2})?\s*(am|pm|ص|م)?)?"#)
    /// "Dec 12, 2026 10:30"
    static let monthFirstRE = rx(#"\b(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)(?![a-z])\.?\s+(\d{1,2}),?\s+(\d{4})(?:[\s,T]+(?:at\s+)?(\d{1,2}):(\d{2})(?::\d{2})?\s*(am|pm)?)?"#)
    static let monthNumbers: [String: Int] = ["jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "jun": 6, "jul": 7, "aug": 8, "sep": 9, "oct": 10, "nov": 11, "dec": 12,
        "يناير": 1, "فبراير": 2, "مارس": 3, "ابريل": 4, "أبريل": 4, "إبريل": 4, "مايو": 5, "يونيو": 6, "يوليو": 7, "اغسطس": 8, "أغسطس": 8,
        "سبتمبر": 9, "اكتوبر": 10, "أكتوبر": 10, "نوفمبر": 11, "ديسمبر": 12]
    static let splitRE = rx(#"\b(?:Debit|Credit|Purchase|Dear\s+Customer|Your\s+(?:card|account)|تم\s|عزيزي|عميلنا)\b"#)
    static let blankLineRE = rx(#"\n\s*\n"#)
    static let spacesRE = rx(#"\s+"#)

    // MARK: Normalisation

    private static let digits: [Character: Character] = [
        "٠": "0", "١": "1", "٢": "2", "٣": "3", "٤": "4", "٥": "5", "٦": "6", "٧": "7", "٨": "8", "٩": "9",
        "۰": "0", "۱": "1", "۲": "2", "۳": "3", "۴": "4", "۵": "5", "۶": "6", "۷": "7", "۸": "8", "۹": "9",
        "٫": ".", "٬": ",",
    ]

    static func normalize(_ s: String) -> String {
        var out = ""
        for ch in s { out.append(digits[ch] ?? ch) }
        let scalars = out.unicodeScalars.filter { u in
            let v = u.value
            return !((0x200E...0x200F).contains(v) || (0x202A...0x202E).contains(v) || (0x2066...0x2069).contains(v))
        }
        out = String(String.UnicodeScalarView(scalars))
        return spacesRE.replace(out, with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Amount and currency from a short text such as "QAR 64.00", "64 ر.ق" or "$12.50" (the Wallet automation's Amount).
    static func parseAmount(_ raw: String) -> (value: Double, currency: String, home: Double)? {
        let s = normalize(raw).replacingOccurrences(of: "$", with: "USD ").replacingOccurrences(of: "€", with: "EUR ").replacingOccurrences(of: "£", with: "GBP ")
        if let m = pairRE.first(s) {
            let curTok = group(m, 1, in: s) ?? group(m, 4, in: s) ?? ""
            let numTok = group(m, 2, in: s) ?? group(m, 3, in: s) ?? ""
            if let cur = currencyCode(curTok), let v = Double(numTok.replacingOccurrences(of: ",", with: "")), sane(v) {
                return (v, cur, Currency.toQAR(v, cur))
            }
        }
        let numRE = rx(#"[0-9][0-9,]*(?:\.[0-9]+)?"#)
        guard let m = numRE.first(s), let v = Double((s as NSString).substring(with: m.range).replacingOccurrences(of: ",", with: "")), sane(v) else { return nil }
        return (v, "QAR", v)
    }

    /// An amount worth keeping: above zero, a real number, and below 100 million (a longer run of digits is a reference, not money).
    static func sane(_ v: Double) -> Bool { v.isFinite && v > 0 && v < 100_000_000 }

    static func currencyCode(_ token: String) -> String? {
        let t = token.trimmingCharacters(in: .whitespaces)
        for (r, code) in curCodes where r.test(t) { return code == "=" ? t.uppercased() : code }
        return nil
    }

    static func cleanMerchant(_ input: String) -> String {
        var m = input.trimmingCharacters(in: CharacterSet(charactersIn: " :–-\t"))
        m = rx(#"\s{2,}"#).replace(m, with: " ")
        m = rx(#"\s*\+\d[\d\s-]{5,}\d"#).replace(m, with: "")      // billing phone numbers, e.g. "Twitch +14254770700"
        m = rx(#"\s+\d{7,}"#).replace(m, with: "")                    // long reference numbers
        m = trailRE.replace(m, with: "")
        m = rx(#"\s+-\s+"#).replace(m, with: " · ")
        m = m.replacingOccurrences(of: "*", with: " ")
        m = spacesRE.replace(m, with: " ").trimmingCharacters(in: .whitespaces)
        // "The Grand Hotel York York" → one York; "WOQOD · Al Wakra PS B" → no stray letter at the end
        var ws = m.split(separator: " ").map(String.init)
        ws = ws.enumerated().filter { i, w in i == 0 || w.lowercased() != ws[i - 1].lowercased() }.map(\.element)
        if ws.count > 2, let last = ws.last, last.count == 1, last.first?.isLetter == true { ws.removeLast() }
        m = ws.joined(separator: " ")
        guard latinRE.test(m) else { return m }
        let keepUpper: Set<String> = ["AL", "EL", "THE", "AND", "OF", "CITY", "MALL"]
        let words = m.split(separator: " ").map { w -> String in
            let s = String(w)
            if s == "·" || s.rangeOfCharacter(from: .decimalDigits) != nil { return s }
            if s.count >= 2, s.count <= 5, s == s.uppercased(), s.allSatisfy({ $0.isUppercase || $0 == "&" || $0 == "." }), !keepUpper.contains(s) { return s }
            return s.prefix(1).uppercased() + s.dropFirst().lowercased()
        }
        let joined = words.joined(separator: " ")
        return joined.count > 40 ? String(joined.prefix(40)) + "…" : joined
    }

    static func merchantKey(_ m: String) -> String {
        let up = rx(#"[^A-Z0-9؀-ۿ ]+"#, caseInsensitive: false).replace(m.uppercased(), with: " ")
        let t = up.split(separator: " ").map(String.init)
        guard let first = t.first else { return "" }
        let prefixes: Set<String> = ["AL", "EL", "THE", "ABU", "BIN", "DAR", "BAIT", "BEIT", "LA", "LE"]
        if prefixes.contains(first), t.count > 1 { return first + " " + t[1] }
        return first
    }

    /// The date written in a message, and whether it has a time. Day-first like banks in Qatar ("12/12/2026"),
    /// year-first ("2026-12-12"), or with the month's name ("12-Dec-26", "12 ديسمبر 2026", "Dec 12, 2026").
    static func findDate(_ s: String) -> (Date, Bool)? {
        var y = 0, mo = 0, d = 0, h = 0, mi = 0, hasTime = false
        func time(_ m: NSTextCheckingResult, _ hi: Int, _ mii: Int, _ api: Int) {
            guard let hh = group(m, hi, in: s), let h2 = Int(hh), let m2 = Int(group(m, mii, in: s) ?? "") else { return }
            h = h2; mi = m2; hasTime = true
            let ap = (group(m, api, in: s) ?? "").lowercased()
            if (ap == "pm" || ap == "م") && h < 12 { h += 12 }
            if (ap == "am" || ap == "ص") && h == 12 { h = 0 }
        }
        if let m = isoDateRE.first(s), (Int(group(m, 1, in: s) ?? "") ?? 0) > 1900 {
            y = Int(group(m, 1, in: s) ?? "") ?? 0
            mo = Int(group(m, 2, in: s) ?? "") ?? 0
            d = Int(group(m, 3, in: s) ?? "") ?? 0
            time(m, 4, 5, 6)
        } else if let m = monthNameRE.first(s), let name = group(m, 2, in: s)?.lowercased(),
                  let n = monthNumbers[String(name.prefix(3))] ?? monthNumbers[name] {
            d = Int(group(m, 1, in: s) ?? "") ?? 0
            mo = n
            if let yy = Int(group(m, 3, in: s) ?? "") { y = yy < 100 ? yy + 2000 : yy } else {
                // no year written: this year, or last year when that day hasn't come yet
                let now = Date(), cal = Calendar.current
                y = cal.component(.year, from: now)
                if let guess = cal.date(from: DateComponents(year: y, month: mo, day: d)), guess > now.addingTimeInterval(86400) { y -= 1 }
            }
            time(m, 4, 5, 6)
        } else if let m = monthFirstRE.first(s), let name = group(m, 1, in: s)?.lowercased(), let n = monthNumbers[String(name.prefix(3))] {
            mo = n
            d = Int(group(m, 2, in: s) ?? "") ?? 0
            y = Int(group(m, 3, in: s) ?? "") ?? 0
            time(m, 4, 5, 6)
        } else if let m = dateRE.first(s) {
            d = Int(group(m, 1, in: s) ?? "") ?? 0
            mo = Int(group(m, 2, in: s) ?? "") ?? 0
            y = Int(group(m, 3, in: s) ?? "") ?? 0
            if y < 100 { y += 2000 }
            if mo > 12 && d <= 12 { swap(&d, &mo) }
            if let hh = group(m, 4, in: s), let h2 = Int(hh), let m2 = Int(group(m, 5, in: s) ?? "") {
                h = h2; mi = m2; hasTime = true
                let ap = (group(m, 7, in: s) ?? "").lowercased()
                if (ap == "pm" || ap == "م") && h < 12 { h += 12 }
                if (ap == "am" || ap == "ص") && h == 12 { h = 0 }
            }
        } else { return nil }
        guard (1...12).contains(mo), (1...31).contains(d) else { return nil }
        let comps = DateComponents(year: y, month: mo, day: d, hour: h, minute: mi)
        guard let date = Calendar.current.date(from: comps) else { return nil }
        return (date, hasTime)
    }

    /// Parses one SMS. Returns nil when it is not a completed money movement (OTP, declined, promo, balance only…).
    static func parse(_ raw: String, home: String = "QAR") -> ParsedSMS? {
        let s = normalize(raw)
        guard s.count >= 12, !skipRE.test(s), !declinedRE.test(s) else { return nil }
        let ns = s as NSString

        struct Pair { var cur: String; var val: Double; var at: Int; var end: Int; var isBal: Bool; var isLimit: Bool }
        var pairs: [Pair] = []
        for m in pairRE.all(s) {
            let curTok = group(m, 1, in: s) ?? group(m, 4, in: s) ?? ""
            let numTok = group(m, 2, in: s) ?? group(m, 3, in: s) ?? ""
            guard let cur = currencyCode(curTok), let val = Double(numTok.replacingOccurrences(of: ",", with: "")), sane(val) else { continue }
            let start = max(0, m.range.location - 32)
            let before = ns.substring(with: NSRange(location: start, length: m.range.location - start))
            pairs.append(Pair(cur: cur, val: val, at: m.range.location, end: m.range.location + m.range.length,
                              isBal: balBeforeRE.test(before), isLimit: limitBeforeRE.test(before)))
        }
        let txPairs = pairs.filter { !$0.isBal && !$0.isLimit }
        guard let main = txPairs.first else { return nil }

        let creditM = creditRE.first(s), debitM = debitRE.first(s)
        if promoRE.test(s) && !strongRE.test(s) { return nil }
        if creditM == nil && debitM == nil && !atRE.test(s) && !ladaRE.test(s) { return nil }

        let homePair = txPairs.first { $0.cur == home }
        let amountHome: Double
        if main.cur == home { amountHome = main.val }
        else if let hp = homePair { amountHome = hp.val }
        else { amountHome = Currency.toQAR(main.val, main.cur) }

        var kind: TxKind = .debit
        if let c = creditM, debitM == nil || c.range.location < debitM!.range.location { kind = .credit }
        if debitTxRE.test(s) { kind = .debit }
        else if paymentInRE.test(s) && cardWordRE.test(s) { kind = .credit }   // "Payment of QAR 500 received for Credit Card": money arriving on the card
        if reversalRE.test(s) { kind = .credit }   // "…transaction of QAR 130 at UBER has been reversed": money coming back

        var merchant = ""
        var merchantRange: NSRange? = nil
        let pools: [(String, Int)] = [(ns.substring(from: main.end), main.end), (s, 0)]
        outer: for (pool, offset) in pools {
            let lists = latin3RE.test(pool) ? [merchantEN, merchantAR] : [merchantAR, merchantEN]
            for list in lists {
                for r in list {
                    if let mm = r.first(pool), let g = group(mm, 1, in: pool) {
                        let t = g.trimmingCharacters(in: .whitespaces)
                        if !badStartRE.test(t) && t.count >= 2 {
                            merchant = g
                            let r = mm.range(at: 1)
                            let lead = (g as NSString).length - (g.replacingOccurrences(of: #"^\s+"#, with: "", options: .regularExpression) as NSString).length
                            let body = (t as NSString).length
                            merchantRange = NSRange(location: offset + r.location + lead, length: body)
                            break outer
                        }
                    }
                }
            }
        }
        if merchant.isEmpty && atmRE.test(s) { merchant = "ATM" }
        merchant = cleanMerchant(merchant)

        let cardM = cardRE.first(s), accountM = accountRE.first(s)
        let card = cardM.flatMap { group($0, 1, in: s) } ?? ""
        let account = accountM.flatMap { group($0, 1, in: s) } ?? ""
        let balance = pairs.first { $0.isBal }?.val
        let date = findDate(s)
        var bank = ""
        for (r, name) in banks where r.test(s) { bank = name; break }
        var marks: [NSRange] = pairs.map { NSRange(location: $0.at, length: $0.end - $0.at) }
        if let r = merchantRange { marks.append(r) }
        if let m = cardM { marks.append(m.range) }
        if let m = accountM { marks.append(m.range) }
        if let m = isoDateRE.first(s) ?? monthNameRE.first(s) ?? monthFirstRE.first(s) ?? dateRE.first(s) { marks.append(m.range) }

        return ParsedSMS(kind: kind, amount: main.val, currency: main.cur, amountHome: (amountHome * 100).rounded() / 100,
                         merchant: merchant, merchantKey: merchantKey(merchant), card: card, account: account,
                         balance: balance, date: date?.0, hasTime: date?.1 ?? false, bank: bank, normalized: s,
                         marks: marks.sorted { $0.location < $1.location },
                         limitLeft: pairs.first(where: { $0.isLimit && $0.cur == home })?.val)
    }

    /// Splits pasted text that may contain several messages.
    static func splitMessages(_ text: String) -> [String] { splitMessagesIndexed(text).map(\.0) }

    /// Each message with the number of the block (between blank lines) it came from.
    /// Messages forwarded together from the Messages app arrive one per line, not between blank lines:
    /// a block holding several amounts is also cut where its lines start again the way its first line starts,
    /// or else at each line that brings a new amount.
    static func splitMessagesIndexed(_ text: String) -> [(String, Int)] { splitMessagesDetailed(text).map { ($0.0, $0.1) } }

    /// Cuts a text where splitRE says a new message starts.
    static func cutAtStarts(_ block: String) -> [String] {
        let ns = block as NSString
        var out: [String] = []
        var prev = 0
        for st in splitRE.all(block).map({ $0.range.location }) where st > prev {
            out.append(ns.substring(with: NSRange(location: prev, length: st - prev)))
            prev = st
        }
        out.append(ns.substring(from: prev))
        return out
    }

    /// Each message, the block it came from, and whether it is surely a whole message (cut at its own date line).
    static func splitMessagesDetailed(_ text: String) -> [(String, Int, Bool)] {
        let chunks = blankLineRE.replace(text, with: "\u{1E}").components(separatedBy: "\u{1E}")
        var out: [(String, Int, Bool)] = []
        for (ci, c) in chunks.enumerated() {
            for (block, whole) in splitByLines(c) {
                if whole {
                    // two messages can still share a piece when one of them has no date line of its own:
                    // cut where a message starts, keeping lines without an amount (limit, date) with their message
                    let pieces = cutAtStarts(block)
                    if pieces.filter({ txAmountCount($0) >= 1 }).count >= 2 {
                        var merged: [String] = []
                        for pc in pieces {
                            if merged.isEmpty || (txAmountCount(pc) >= 1 && txAmountCount(merged[merged.count - 1]) >= 1) { merged.append(pc) }
                            else { merged[merged.count - 1] += "\n" + pc }
                        }
                        out += merged.map { ($0, ci, true) }
                    } else {
                        out.append((block, ci, true))
                    }
                    continue
                }
                out += cutAtStarts(block).map { ($0, ci, false) }
            }
        }
        return out.map { ($0.0.trimmingCharacters(in: .whitespacesAndNewlines), $0.1, $0.2) }.filter { $0.0.count > 12 }
    }

    /// Why a message gave no transaction (shown under the pasted messages, so none goes missing unseen).
    static func whyNot(_ raw: String) -> String {
        let s = normalize(raw)
        if skipRE.test(s) { return "skipOTP" }
        if declinedRE.test(s) { return "skipDeclined" }
        if pairRE.all(s).isEmpty { return "skipNoAmount" }
        if txAmountCount(raw) == 0 { return "skipBalance" }
        if promoRE.test(s) && !strongRE.test(s) { return "skipPromo" }
        return "skipUnknown"
    }

    /// How many money amounts in a text are the transaction's (not a balance or a limit).
    static func txAmountCount(_ s: String) -> Int {
        let n = normalize(s), ns = n as NSString
        return pairRE.all(n).filter { m in
            let start = max(0, m.range.location - 32)
            let before = ns.substring(with: NSRange(location: start, length: m.range.location - start))
            return !balBeforeRE.test(before) && !limitBeforeRE.test(before)
        }.count
    }

    /// A line that is only a date and time ("01/12/26 12:39"): many banks (QIB…) end every message with one.
    static let dateLineRE = rx(#"^\s*\d{1,2}[/.\-]\d{1,2}[/.\-]\d{2,4}(?:[\sT,]+\d{1,2}:\d{2}(?::\d{2})?\s*(?:am|pm|ص|م)?)?\s*$"#)
    /// A heading a sorting tool may put between months ("ديسمبر 2026", "December 2026 (45)").
    static let monthHeaderRE = rx(#"^[\s\-–—•#*=|]*(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?|يناير|فبراير|مارس|أبريل|ابريل|مايو|يونيو|يوليو|أغسطس|اغسطس|سبتمبر|أكتوبر|اكتوبر|نوفمبر|ديسمبر|كانون|شباط|آذار|نيسان|أيار|حزيران|تموز|آب|أيلول|تشرين)\s*\d{0,4}[\s\-–—•#*=|()\d]*(?:رسالة|رسائل|messages?)?[\s()\d]*$"#)

    /// Pieces of a block, each with whether it is surely one whole message (then it isn't cut further).
    static func splitByLines(_ chunk: String) -> [(String, Bool)] {
        let lines = chunk.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !monthHeaderRE.test(normalize($0)) }
        guard lines.count > 1, txAmountCount(chunk) > 1 else { return [(lines.joined(separator: "\n"), false)] }
        // 0. every message carries its date on a line of its own: cut there (after it, or before it when dates come first)
        let isDate = lines.map { dateLineRE.test(normalize($0)) }
        if isDate.filter({ $0 }).count >= 2 {
            var parts: [[String]] = []
            if isDate[0] {
                for (l, d) in zip(lines, isDate) { if d || parts.isEmpty { parts.append([l]) } else { parts[parts.count - 1].append(l) } }
            } else {
                var cur: [String] = []
                for (l, d) in zip(lines, isDate) {
                    cur.append(l)
                    if d { parts.append(cur); cur = [] }
                }
                if !cur.isEmpty {
                    if txAmountCount(cur.joined(separator: " ")) > 0 || parts.isEmpty { parts.append(cur) } else { parts[parts.count - 1] += cur }
                }
            }
            if parts.count > 1, parts.filter({ txAmountCount($0.joined(separator: " ")) >= 1 }).count >= 2 {
                return parts.map { ($0.joined(separator: "\n"), true) }
            }
        }
        func firstWord(_ l: String) -> String { String(l.split(separator: " ").first ?? "").lowercased() }
        // a piece only counts as a message of its own with an amount and a word saying money went out or came in
        // ("Amount: EUR 14.95" over "Amount in QAR: 58.73" is one message, not two)
        func standalone(_ t: String) -> Bool {
            let n = normalize(t)
            return txAmountCount(t) >= 1 && (debitRE.test(n) || creditRE.test(n))
        }
        // 1. every message starts like the first one ("QIB:", "Dear Customer", "تم ...")
        let head = firstWord(lines[0])
        if head.count >= 2 {
            var parts: [[String]] = []
            for l in lines { if firstWord(l) == head || parts.isEmpty { parts.append([l]) } else { parts[parts.count - 1].append(l) } }
            if parts.count > 1, parts.allSatisfy({ standalone($0.joined(separator: " ")) }) {
                return parts.map { ($0.joined(separator: "\n"), false) }
            }
        }
        // 2. one message per line
        if lines.allSatisfy(standalone) { return lines.map { ($0, false) } }
        return [(lines.joined(separator: "\n"), false)]
    }

    static func isArabicText(_ s: String) -> Bool {
        var ar = 0, la = 0
        for u in s.unicodeScalars {
            if (0x0621...0x064A).contains(u.value) { ar += 1 } else if (u.value >= 0x41 && u.value <= 0x5A) || (u.value >= 0x61 && u.value <= 0x7A) { la += 1 }
        }
        return ar > la
    }

    /// The Arabic and the English half of one bilingual message: same money, one in each language, not days apart.
    static func sameBilingual(_ a: ParsedSMS, _ ra: String, _ b: ParsedSMS, _ rb: String) -> Bool {
        guard a.kind == b.kind, a.currency == b.currency, abs(a.amount - b.amount) < 0.005, isArabicText(ra) != isArabicText(rb) else { return false }
        if let da = a.date, let db = b.date, !Calendar.current.isDate(da, inSameDayAs: db) { return false }
        return true
    }

    /// One transaction from both halves: the details either half has, the full text of both.
    static func mergeBilingual(_ x: (ParsedSMS, String), _ y: (ParsedSMS, String)) -> (ParsedSMS, String) {
        let (a, ra) = x, (b, rb) = y
        // the half that names the shop (the English one when both do: it carries the card's own spelling)
        let pickA = a.merchant.isEmpty ? false : (b.merchant.isEmpty ? true : !isArabicText(ra))
        var p = pickA ? a : b
        let other = pickA ? b : a
        if p.date == nil || (!p.hasTime && other.hasTime && other.date != nil) { p.date = other.date ?? p.date; p.hasTime = other.hasTime }
        if p.card.isEmpty { p.card = other.card }
        if p.account.isEmpty { p.account = other.account }
        if p.balance == nil { p.balance = other.balance }
        if p.bank.isEmpty { p.bank = other.bank }
        let raw = ra.trimmingCharacters(in: .whitespacesAndNewlines) + "\n" + rb.trimmingCharacters(in: .whitespacesAndNewlines)
        p.normalized = normalize(raw)
        p.marks = parse(raw)?.marks ?? []
        return (p, raw)
    }

    // MARK: Categories

    static let rules: [(String, NSRegularExpression)] = [
        ("fuel", rx(#"WOQOD|QATAR\s*FUEL|PETROL|FUEL|GAS\s*STATION|\bPS\b|وقود|بترول|محطة"#)),
        ("grocery", rx(#"CARREFOUR|LULU|MEERA|MONOPRIX|SPINNEYS|FAMILY\s*FOOD|SAFARI|GRAND\s*HYPER|ANSAR|QUALITY|HYPER|SUPERMARKET|MARKET|GROCERY|BAQALA|TALABAT\s*MART|بقالة|سوق|هايبر"#)),
        ("coffee", rx(#"STARBUCKS|COSTA|TIM\s*HORTONS|CARIBOU|%|ARABICA|CAFE|COFFEE|KARAK|BLACK\s*CUP|قهوة|كافيه|كرك"#)),
        ("food", rx(#"TALABAT|SNOONU|DELIVEROO|RAFEEQ|CARRIAGE|MCDONALD|KFC|BURGER|PIZZA|SHAWARMA|SHAWERMA|RESTAURANT|\bREST\b|GRILL|KITCHEN|BAKERY|SUBWAY|HARDEE|SUSHI|مطعم|مطاعم|مشويات|شاورما|طلبات"#)),
        ("transport", rx(#"UBER|CAREEM|KARWA|METRO|QATAR\s*RAIL|BOLT|PARKING|MOWASALAT|TAXI|LIMO|مواصلات|كروة|تاكسي"#)),
        ("bills", rx(#"OOREDOO|VODAFONE|KAHRAMAA|QATAR\s*COOL|BILL|TELECOM|INTERNET|فاتورة|كهرماء|اوريدو|أوريدو|فودافون"#)),
        ("health", rx(#"PHARMACY|PHARMA|CLINIC|HOSPITAL|\bHMC\b|MEDICAL|DENTAL|ASTER|صيدلية|عيادة|مستشفى"#)),
        ("travel", rx(#"QATAR\s*AIRWAYS|AIRWAYS|AIRLINE|BOOKING\.COM|AGODA|EXPEDIA|HOTEL|AIRBNB|FLYDUBAI|FLYNAS|سفر|فندق|طيران"#)),
        ("entertainment", rx(#"NETFLIX|SPOTIFY|TWITCH|DISCORD|DISNEY|PRIME\s*VIDEO|APPLE\s*MUSIC|\bTOD\b|BEIN|\bOSN\b|SHAHID|YOUTUBE|PLAYSTATION|STEAM|XBOX|CINEMA|NOVO|\bVOX\b|APPLE\.COM|ITUNES|GOOGLE\s*\*|ANGHAMI|ترفيه|سينما"#)),
        ("shopping", rx(#"AMAZON|ALIEXPRESS|TEMU|NOON|SHEIN|NAMSHI|IKEA|H\s*&\s*M|ZARA|CENTREPOINT|\bMAX\b|MALL|VILLAGGIO|LANDMARK|APPLE\s*STORE|VIRGIN|JARIR|تسوق|مول"#)),
        ("education", rx(#"SCHOOL|UNIVERSITY|ACADEMY|COLLEGE|COURSE|UDEMY|COURSERA|مدرسة|جامعة|أكاديمية"#)),
        ("cash", rx(#"^ATM$|\bATM\b|CASH\s*WITHDRAWAL|سحب\s+نقدي|صراف"#)),
        ("transfer", rx(#"TRANSFER|FAWRAN|IBAN|تحويل|حوالة|فوران"#)),
    ]

    static func categorize(_ p: ParsedSMS, merchantMap: [String: String]) -> String {
        if !p.merchantKey.isEmpty, let c = merchantMap[p.merchantKey] { return c }
        if p.kind == .credit { return "income" }
        if atmRE.test(p.normalized) { return "cash" }
        return categorize(merchant: p.merchant, context: p.normalized)
    }

    static func categorize(merchant: String, context: String = "") -> String {
        for (id, r) in rules where r.test(merchant) { return id }
        let hay = merchant + " " + context
        for (id, r) in rules where id != "fuel" && r.test(hay) { return id }
        return "other"
    }
}
