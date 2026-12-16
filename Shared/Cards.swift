import Foundation

/// The person's own touches on a card or an account: a name, whether it is a credit card, its whole limit.
struct CardMeta: Codable, Hashable {
    var key: String
    var name: String = ""
    var credit: Bool? = nil        // nil = worked out from the bank's messages
    var limit: Double? = nil       // a credit card's whole limit, when the person gives it
}

extension Transaction {
    /// Which card or account it belongs to: "c:7335" for a card, "a:0048" for an account without a card.
    var walletKey: String {
        if !card.isEmpty { return "c:" + card }
        let digits = account.filter(\.isNumber)
        return digits.isEmpty ? "" : "a:" + String(digits.suffix(4))
    }
}

extension Transaction {
    /// Whose money it is: a debit card and the account it draws from are one pot, so money moving between them
    /// is never a transfer. "acct:0048", else "card:6491" (a credit card), else "".
    var poolKey: String {
        let digits = account.filter(\.isNumber)
        if !digits.isEmpty { return "acct:" + String(digits.suffix(4)) }
        return card.isEmpty ? "" : "card:" + card
    }
}

extension Ledger {
    // MARK: Cards and accounts

    struct Wallet: Identifiable, Hashable {
        var id: String               // walletKey
        var last: String             // "7335", or an account's last four
        var isAccount: Bool
        var credit: Bool
        var name: String             // the person's name for it ("" = none)
        var bank: String
        var account: String          // the account a debit card draws from
        var limitLeft: Double?       // free limit from the latest message
        var limitAt: Date?
        var limit: Double?           // the whole limit, given by the person
        var count: Int
        var lastUsed: Date
    }

    static let creditCardRE = try! NSRegularExpression(pattern: #"credit\s*card|بطاقة\s+(?:ال)?ائتمان"#, options: [.caseInsensitive])

    /// Every card and account seen in the transactions, most used first.
    static func wallets(_ d: AppData) -> [Wallet] {
        var groups: [String: [Transaction]] = [:]
        for x in d.transactions where !x.walletKey.isEmpty { groups[x.walletKey, default: []].append(x) }
        return groups.map { key, txs in
            let meta = d.cards.first { $0.key == key }
            let isAccount = key.hasPrefix("a:")
            let credit = meta?.credit ?? (!isAccount && txs.contains { t in
                let ns = t.raw as NSString
                return creditCardRE.firstMatch(in: t.raw, range: NSRange(location: 0, length: ns.length)) != nil
            })
            let latestLimit = txs.filter { $0.limitLeft != nil }.max { $0.date < $1.date }
            let accounts = Dictionary(grouping: txs.filter { !$0.account.isEmpty }, by: \.account)
            let account = accounts.max { $0.value.count < $1.value.count }?.key ?? ""
            let bank = Dictionary(grouping: txs.filter { !$0.bank.isEmpty }, by: \.bank).max { $0.value.count < $1.value.count }?.key ?? ""
            return Wallet(id: key, last: String(key.dropFirst(2)), isAccount: isAccount, credit: credit, name: meta?.name ?? "",
                          bank: bank, account: account, limitLeft: latestLimit?.limitLeft, limitAt: latestLimit?.date,
                          limit: meta?.limit, count: txs.count, lastUsed: txs.map(\.date).max() ?? .distantPast)
        }
        .sorted { a, b in a.isAccount != b.isAccount ? !a.isAccount : (a.count != b.count ? a.count > b.count : a.id < b.id) }
    }

    struct WalletStats {
        var spent = 0.0, income = 0.0, count = 0
        var transfersIn = 0.0, transfersOut = 0.0
        var byCategory: [String: Double] = [:]
        /// The latest balance of the account behind it, from the bank's message.
        var balance: Double? = nil, balanceAt: Date? = nil
    }

    static func walletStats(_ d: AppData, _ key: String, from: Date, to: Date) -> WalletStats {
        var s = WalletStats()
        var pool = ""
        for x in d.transactions where x.walletKey == key {
            if pool.isEmpty { pool = x.poolKey }
            guard x.date >= from && x.date < to else { continue }
            s.count += 1
            if x.isTransfer { if x.kind == .credit { s.transfersIn += x.amountHome } else { s.transfersOut += x.amountHome } }
            else if x.counts { s.spent += x.spentHome; s.byCategory[x.categoryID, default: 0] += x.spentHome }
            else if x.kind == .credit && !x.excluded && !x.isRefund { s.income += x.amountHome }
        }
        // the balance is the account's, whichever of its cards the message was about
        if !pool.isEmpty, let last = d.transactions.filter({ $0.poolKey == pool && $0.balance != nil }).max(by: { $0.date < $1.date }) {
            s.balance = last.balance; s.balanceAt = last.date
        }
        return s
    }

    static func transactions(_ d: AppData, wallet key: String) -> [Transaction] {
        d.transactions.filter { $0.walletKey == key }.sorted { $0.date > $1.date }
    }

    // MARK: Transfers between the person's own cards and accounts

    static let transferRE = try! NSRegularExpression(pattern:
        #"\b(?:transfer(?:red)?|trf|card\s+payment|payment\s+(?:of|to|received|for)|repayment|own\s+account|between\s+(?:your\s+)?accounts|to\s+(?:your\s+)?(?:credit\s+)?card)\b|تحويل|حوالة|سداد|دفعة\s+(?:ل|إلى|الى)?\s*بطاق"#,
        options: [.caseInsensitive])

    static func isTransferText(_ raw: String) -> Bool {
        let ns = raw as NSString
        return transferRE.firstMatch(in: raw, range: NSRange(location: 0, length: ns.length)) != nil
    }

    /// Whether a debit and a credit look like the two sides of one transfer between the person's own cards or accounts:
    /// the same money within 3 days, from one pot to another, and worded as a transfer or a card payment
    /// (a purchase on one card and money from a friend on the other are never paired).
    static func transferPair(_ x: Transaction, _ c: Transaction) -> Bool {
        guard x.kind == .debit, c.kind == .credit, abs(c.amountHome - x.amountHome) < 0.011,
              abs(c.date.timeIntervalSince(x.date)) <= 3 * 86400 else { return false }
        let xt = isTransferText(x.raw), ct = isTransferText(c.raw)
        let cardPaid = SMSParser.isCardPaymentIn(c.raw)
        guard xt || cardPaid else { return false }
        let xp = x.poolKey, cp = c.poolKey
        if xp.isEmpty || cp.isEmpty { return xt && (ct || cardPaid) }
        return xp != cp
    }

    /// Links money leaving one of the person's cards or accounts to the same money arriving on another.
    /// Both sides then count as neither spending nor income. Returns true if anything was linked.
    @discardableResult
    static func linkTransfers(_ d: inout AppData) -> Bool {
        let free = d.transactions.indices.filter { i in
            let x = d.transactions[i]
            return x.transfer == nil && !x.isRefund && (x.refunded ?? 0) == 0 && !x.raw.isEmpty
        }
        let credits = free.filter { d.transactions[$0].kind == .credit }
        guard !credits.isEmpty else { return false }
        var used = Set<Int>()
        var changed = false
        for di in free where d.transactions[di].kind == .debit {
            let x = d.transactions[di]
            var best: (Int, TimeInterval)? = nil
            for ci in credits where !used.contains(ci) {
                let c = d.transactions[ci]
                guard transferPair(x, c) else { continue }
                let dt = abs(c.date.timeIntervalSince(x.date))
                if best == nil || dt < best!.1 { best = (ci, dt) }
            }
            if let found = best {
                used.insert(found.0)
                link(transfer: &d, di, found.0)
                changed = true
            }
        }
        return changed
    }

    static func link(transfer d: inout AppData, _ a: Int, _ b: Int) {
        d.transactions[a].transfer = true; d.transactions[a].transferWith = d.transactions[b].id
        d.transactions[b].transfer = true; d.transactions[b].transferWith = d.transactions[a].id
        d.transactions[a].reviewed = nil; d.transactions[b].reviewed = nil
    }

    /// The person marks a transaction as a transfer between their own accounts (or not). The other side,
    /// if one can be found, goes with it.
    static func setTransfer(_ d: inout AppData, id: String, _ on: Bool) {
        guard let i = d.transactions.firstIndex(where: { $0.id == id }) else { return }
        let other = d.transactions[i].transferWith.flatMap { oid in d.transactions.firstIndex { $0.id == oid } }
        if on {
            d.transactions[i].transfer = true
            d.transactions[i].reviewed = nil
            if other == nil, let j = counterpart(d, for: i) { link(transfer: &d, i, j) }
        } else {
            d.transactions[i].transfer = false; d.transactions[i].transferWith = nil
            if let j = other { d.transactions[j].transfer = false; d.transactions[j].transferWith = nil }
        }
    }

    /// The other side of a transfer: the same money going the other way within 3 days, on another card or account.
    static func counterpart(_ d: AppData, for i: Int) -> Int? {
        let x = d.transactions[i]
        return d.transactions.indices.filter { j in
            let c = d.transactions[j]
            return j != i && c.kind != x.kind && c.transfer != false && c.transferWith == nil && !c.isRefund
                && abs(c.amountHome - x.amountHome) < 0.011 && abs(c.date.timeIntervalSince(x.date)) <= 3 * 86400
                && (c.poolKey != x.poolKey || c.poolKey.isEmpty)
        }.min { abs(d.transactions[$0].date.timeIntervalSince(x.date)) < abs(d.transactions[$1].date.timeIntervalSince(x.date)) }
    }

    // MARK: Trips

    struct Trip: Identifiable, Hashable {
        var id: String { Ledger.key(start) }
        var start: Date
        var end: Date
        var place: String            // a city read from the shops ("London"), else ""
        var currency: String         // the money used most ("GBP"), "" when it was all riyals
        var txIDs: [String]
        var total: Double
        var days: Int
    }

    /// Cities and places that mean a purchase was made abroad, even when the card was charged in riyals.
    static let abroad: [String] = ["london", "manchester", "newcastle", "gateshead", "birmingham", "edinburgh", "glasgow", "liverpool", "leeds",
        "oxford", "cambridge", "bristol", "heathrow", "gatwick", "paris", "lyon", "cannes", "madrid", "barcelona", "malaga", "marbella",
        "rome", "milan", "milano", "venice", "florence", "firenze", "amsterdam", "utrecht", "rotterdam", "schiphol", "brussels",
        "berlin", "munich", "frankfurt", "vienna", "wien", "zurich", "geneva", "interlaken", "prague", "budapest", "istanbul", "antalya",
        "bodrum", "trabzon", "athens", "lisbon", "porto", "dublin", "monaco", "dubai", "abu dhabi", "riyadh", "jeddah", "muscat",
        "salalah", "manama", "kuwait", "cairo", "beirut", "amman", "baku", "tbilisi", "batumi", "bangkok", "phuket", "kuala lumpur",
        "singapore", "bali", "maldives", "tokyo", "seoul", "new york", "los angeles", "toronto", "sarajevo", "zanzibar", "marrakech"]

    static let homeRE = try! NSRegularExpression(pattern: #"\b(?:doha|qatar|lusail|wakra|al\s*khor|rayyan|pearl|msheireb|katara)\b|الدوحة|قطر|لوسيل"#, options: [.caseInsensitive])

    static func placeAbroad(_ t: Transaction) -> String? {
        let s = (t.merchant + " " + t.raw).lowercased()
        // "Paris Gallery Doha", "Dubai Duty Free … Doha": a shop in Qatar named after a city
        if homeRE.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil { return nil }
        return abroad.first { p in
            guard let r = s.range(of: p) else { return false }
            let before = r.lowerBound == s.startIndex ? " " : s[s.index(before: r.lowerBound)]
            let after = r.upperBound == s.endIndex ? " " : s[r.upperBound]
            return !before.isLetter && !after.isLetter
        }
    }

    /// Spending abroad, grouped into trips: purchases in another currency or at a shop in a city abroad,
    /// no more than 3 days apart. A trip needs two such purchases (or one in another currency).
    static func trips(_ d: AppData) -> [Trip] {
        let home = "QAR"
        let away = d.transactions.filter { $0.counts && ($0.currency != home || placeAbroad($0) != nil) }.sorted { $0.date < $1.date }
        var groups: [[Transaction]] = []
        for t in away {
            if let last = groups.last?.last, t.date.timeIntervalSince(last.date) <= 3 * 86400 { groups[groups.count - 1].append(t) }
            else { groups.append([t]) }
        }
        return groups.compactMap { g -> Trip? in
            guard g.count >= 2 || g.contains(where: { $0.currency != home }) else { return nil }
            let places = g.compactMap { placeAbroad($0) }
            let place = Dictionary(grouping: places, by: { $0 }).max { $0.value.count < $1.value.count }?.key ?? ""
            let curs = g.map(\.currency).filter { $0 != home }
            let cur = Dictionary(grouping: curs, by: { $0 }).max { $0.value.count < $1.value.count }?.key ?? ""
            let start = cal.startOfDay(for: g.first!.date), end = cal.startOfDay(for: g.last!.date)
            return Trip(start: start, end: end, place: place.capitalized, currency: cur, txIDs: g.map(\.id),
                        total: g.reduce(0) { $0 + $1.spentHome }, days: (cal.dateComponents([.day], from: start, to: end).day ?? 0) + 1)
        }
        .sorted { $0.start > $1.start }
    }

    // MARK: Duplicates

    /// Pairs that look like the same payment recorded twice: same money, same day, same shop (or no shop on one),
    /// and, when both have a time, within 5 minutes. Transfers and refunds are left alone.
    static func duplicatePairs(_ d: AppData) -> [(Transaction, Transaction)] {
        let txs = d.transactions.filter { !$0.isTransfer && !$0.isRefund && $0.transferWith == nil }
        let dismissed = Set(d.notDupes)
        let byDay = Dictionary(grouping: txs) { key($0.date) + "|" + String(Int(($0.amountHome * 100).rounded())) + "|" + $0.kind.rawValue }
        var out: [(Transaction, Transaction)] = []
        for (_, g) in byDay where g.count > 1 {
            let sorted = g.sorted { $0.addedAt < $1.addedAt }
            var taken = Set<String>()
            for (i, a) in sorted.enumerated() where !taken.contains(a.id) {
                for b in sorted[(i + 1)...] where !taken.contains(b.id) {
                    let sameShop = a.merchantKey == b.merchantKey || a.merchant.isEmpty || b.merchant.isEmpty
                        || (!a.raw.isEmpty && SMSParser.normalize(a.raw) == SMSParser.normalize(b.raw))
                    let closeInTime = a.noTime || b.noTime || abs(a.date.timeIntervalSince(b.date)) <= 300
                    let sameCard = a.walletKey == b.walletKey || a.walletKey.isEmpty || b.walletKey.isEmpty
                    if sameShop && closeInTime && sameCard && !dismissed.contains(dupeKey(a, b)) {
                        out.append((a, b)); taken.insert(a.id); taken.insert(b.id); break
                    }
                }
            }
        }
        return out.sorted { $0.0.date > $1.0.date }
    }

    static func dupeKey(_ a: Transaction, _ b: Transaction) -> String { [a.id, b.id].sorted().joined(separator: "|") }
}
