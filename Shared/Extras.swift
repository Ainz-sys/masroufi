import Foundation

// Subscriptions & bills, goals, the round-up jar, challenges, shared trips (قطّة) and the month review.

// MARK: - Models (saved)

struct Goal: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var name: String
    var icon: String = "gift"
    var target: Double
    var saved: Double = 0
    var deadline: Date? = nil
    var created: Date = Date()

    var fraction: Double { target > 0 ? min(1, saved / target) : 0 }
    var done: Bool { saved >= target - 0.01 }

    /// What to put aside each month to reach it on time.
    func monthlyNeeded(now: Date = Date()) -> Double? {
        guard let deadline, !done else { return nil }
        let months = max(1, Calendar.current.dateComponents([.month], from: now, to: deadline).month ?? 0)
        return (target - saved) / Double(months)
    }
}

/// "A week without delivery": no spending in one category for a number of days. A slip can cost a fine for the jar.
struct Challenge: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var categoryID: String
    var days: Int = 7
    var start: Date
    var fine: Double = 0
}

struct SplitMember: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var name: String
}

struct SplitExpense: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var title: String
    var amount: Double
    var paidBy: String
    var among: [String]
    var date: Date = Date()
    var txID: String? = nil
}

/// A trip or a dinner shared with friends: who paid what, and who owes whom.
struct Split: Codable, Identifiable, Hashable {
    static let me = "me"
    var id: String = UUID().uuidString
    var name: String
    var icon: String = "luggage"
    var members: [SplitMember]
    var expenses: [SplitExpense] = []
    var created: Date = Date()
    var settled: Bool = false

    var total: Double { expenses.reduce(0) { $0 + $1.amount } }

    func name(of id: String, lang: Lang) -> String {
        id == Split.me ? L10n.t("you", lang) : (members.first { $0.id == id }?.name ?? "?")
    }

    /// Paid minus share for each person: above zero, the others owe them.
    var balances: [String: Double] {
        var b: [String: Double] = [:]
        for m in members { b[m.id] = 0 }
        for e in expenses where e.amount > 0 && !e.among.isEmpty {
            b[e.paidBy, default: 0] += e.amount
            let share = e.amount / Double(e.among.count)
            for p in e.among { b[p, default: 0] -= share }
        }
        return b
    }

    /// My share of everything.
    var myShare: Double {
        expenses.reduce(0) { sum, e in e.among.contains(Split.me) && !e.among.isEmpty ? sum + e.amount / Double(e.among.count) : sum }
    }

    struct Transfer: Hashable { let from: String; let to: String; let amount: Double }

    /// The fewest payments that settle everyone.
    var transfers: [Transfer] {
        var debtors = balances.filter { $0.value < -0.009 }.map { ($0.key, -$0.value) }.sorted { $0.1 > $1.1 }
        var creditors = balances.filter { $0.value > 0.009 }.map { ($0.key, $0.value) }.sorted { $0.1 > $1.1 }
        var out: [Transfer] = []
        var i = 0, j = 0
        while i < debtors.count && j < creditors.count {
            let pay = min(debtors[i].1, creditors[j].1)
            if pay > 0.009 { out.append(Transfer(from: debtors[i].0, to: creditors[j].0, amount: (pay * 100).rounded() / 100)) }
            debtors[i].1 -= pay; creditors[j].1 -= pay
            if debtors[i].1 < 0.01 { i += 1 }
            if creditors[j].1 < 0.01 { j += 1 }
        }
        return out
    }
}

// MARK: - Subscriptions and bills

/// Something charged about once a month by the same merchant (found from your transactions, nothing to set up).
struct Recurring: Identifiable, Hashable {
    let id: String              // merchant key
    let name: String
    let icon: String
    let categoryID: String
    let amount: Double          // the last charge
    let previous: Double?       // the one before it
    let average: Double
    let variable: Bool          // a bill that changes (electricity, phone)
    let lastDate: Date
    let next: Date
    let count: Int
    let stopped: Bool           // nothing for two months: still subscribed?

    var increased: Bool { guard let p = previous, !variable else { return false }; return amount > p * 1.02 + 0.5 }
    var monthly: Double { variable ? average : amount }
}

extension Ledger {
    static func recurring(_ d: AppData, now: Date = Date(), includeStopped: Bool = true) -> [Recurring] {
        let cal = Calendar.current
        let since = cal.date(byAdding: .month, value: -14, to: now) ?? now
        let today = cal.startOfDay(for: now)
        let debits = d.transactions.filter { $0.kind == .debit && !$0.excluded && !$0.refundedFully && !$0.merchantKey.isEmpty && $0.date >= since }
        var out: [Recurring] = []
        for (key, txs) in Dictionary(grouping: debits, by: \.merchantKey) where !d.ignoredSubs.contains(key) {
            let list = txs.sorted { $0.date < $1.date }
            guard list.count >= 2, let last = list.last else { continue }
            // about one charge a month: no more than one extra charge in the whole period
            let months = Set(list.map { cal.dateComponents([.year, .month], from: $0.date) })
            guard months.count >= 2, list.count <= months.count + 1 else { continue }
            var gaps: [Double] = []
            for i in 1..<list.count { gaps.append(list[i].date.timeIntervalSince(list[i - 1].date) / 86400) }
            let monthly = gaps.filter { (24.0...38.0).contains($0) }.count
            guard monthly >= max(1, gaps.count - 1) else { continue }
            let amounts = list.map(\.amountHome)
            let avg = amounts.reduce(0, +) / Double(amounts.count)
            guard avg > 0 else { continue }
            let spread = amounts.map { abs($0 - avg) / avg }.max() ?? 0
            let cat = d.category(last.categoryID)
            let billLike = cat.isFixed || ["bills", "subscriptions", "home"].contains(cat.id)
            if spread > 0.35 && !billLike { continue }      // amounts all over the place: just a shop you visit monthly
            let variable = spread > 0.12 && billLike
            var next = cal.date(byAdding: .month, value: 1, to: last.date) ?? last.date
            var hops = 0
            while next < today && hops < 3 { next = cal.date(byAdding: .month, value: 1, to: next) ?? next; hops += 1 }
            let stopped = now.timeIntervalSince(last.date) > 50 * 86400
            if stopped && !includeStopped { continue }
            out.append(Recurring(id: key, name: last.displayName.isEmpty ? cat.name(d.settings.language) : last.displayName,
                                 icon: Category.suggestIcon(for: last.displayName) ?? Category.suggestIcon(for: last.merchant) ?? cat.symbol,
                                 categoryID: cat.id, amount: last.amountHome,
                                 previous: list.count >= 2 ? list[list.count - 2].amountHome : nil, average: avg,
                                 variable: variable, lastDate: last.date, next: next, count: list.count, stopped: stopped))
        }
        return out.sorted { a, b in a.stopped != b.stopped ? !a.stopped : a.next < b.next }
    }

    /// The day each subscription falls on inside a budget month.
    static func dueDays(_ subs: [Recurring], start: Date, end: Date) -> [Date: [Recurring]] {
        let cal = Calendar.current
        var out: [Date: [Recurring]] = [:]
        for s in subs where !s.stopped {
            let day = cal.component(.day, from: s.lastDate)
            for offset in -1...1 {
                guard let monthStart = cal.date(byAdding: .month, value: offset, to: start),
                      let range = cal.range(of: .day, in: .month, for: monthStart) else { continue }
                var c = cal.dateComponents([.year, .month], from: monthStart)
                c.day = min(day, range.count)
                if let date = cal.date(from: c), date >= cal.startOfDay(for: start), date < end {
                    out[cal.startOfDay(for: date), default: []].append(s)
                }
            }
        }
        return out
    }

    // MARK: Round-up jar

    /// Each purchase this month rounded up to the next `step` riyals: the difference adds up.
    static func roundUp(_ d: AppData, step: Double, now: Date = Date()) -> (total: Double, count: Int) {
        guard step > 0 else { return (0, 0) }
        let m = month(d, now: now)
        var total = 0.0, n = 0
        for t in d.transactions where t.counts && t.date >= m.start && t.date < m.end {
            let a = t.spentHome
            let up = (a / step).rounded(.up) * step - a
            if up > 0.004 { total += up; n += 1 }
        }
        return ((total * 100).rounded() / 100, n)
    }

    static func cycleKey(_ d: AppData, now: Date = Date()) -> String { key(month(d, now: now).start) }

    // MARK: Challenges

    struct ChallengeDay: Hashable { let date: Date; let state: Int }   // 0 future, 1 clean, 2 slipped

    static func challengeDays(_ d: AppData, _ c: Challenge, now: Date = Date()) -> [ChallengeDay] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: c.start)
        let today = cal.startOfDay(for: now)
        return (0..<max(1, c.days)).map { i in
            let day = cal.date(byAdding: .day, value: i, to: start) ?? start
            if day > today { return ChallengeDay(date: day, state: 0) }
            let end = cal.date(byAdding: .day, value: 1, to: day) ?? day
            let slipped = d.transactions.contains { $0.counts && $0.categoryID == c.categoryID && $0.date >= day && $0.date < end }
            return ChallengeDay(date: day, state: slipped ? 2 : 1)
        }
    }

    static func challengeFines(_ d: AppData, _ c: Challenge, now: Date = Date()) -> Double {
        Double(challengeDays(d, c, now: now).filter { $0.state == 2 }.count) * c.fine
    }

    // MARK: Month review

    struct CatAmount: Hashable, Identifiable { let id: String; let amount: Double }

    struct MonthReview {
        let start: Date
        let end: Date
        let spent: Double
        let previous: Double?
        let count: Int
        let topDay: (date: Date, amount: Double)?
        let favorite: (name: String, icon: String, visits: Int)?
        let topCategories: [CatAmount]
        let longestNoDelivery: Int
        let saved: Double            // what the goals hold now
    }

    /// The budget month that ended most recently (or the one before `ref`).
    static func review(_ d: AppData, now: Date = Date()) -> MonthReview? {
        let current = month(d, now: now)
        let cy = previousCycle(d, before: current.start)
        let txs = d.transactions.filter { $0.counts && $0.date >= cy.start && $0.date < cy.end }
        guard !txs.isEmpty else { return nil }
        let cal = Calendar.current
        let spent = txs.reduce(0) { $0 + $1.spentHome }
        let before = previousCycle(d, before: cy.start)
        let prevTx = d.transactions.filter { $0.counts && $0.date >= before.start && $0.date < before.end }
        let byDay = Dictionary(grouping: txs) { cal.startOfDay(for: $0.date) }.mapValues { $0.reduce(0) { $0 + $1.spentHome } }
        let top = byDay.max { $0.value < $1.value }
        let byMerchant = Dictionary(grouping: txs.filter { !$0.merchantKey.isEmpty }, by: \.merchantKey)
        let fav = byMerchant.max { a, b in a.value.count != b.value.count ? a.value.count < b.value.count : a.key > b.key }
        let cats = Dictionary(grouping: txs, by: \.categoryID).mapValues { $0.reduce(0) { $0 + $1.spentHome } }
            .sorted { $0.value > $1.value }.prefix(3).map { CatAmount(id: $0.key, amount: $0.value) }
        // longest run of days without food delivery / restaurants
        var longest = 0, run = 0
        var day = cal.startOfDay(for: cy.start)
        while day < cy.end {
            let end = cal.date(byAdding: .day, value: 1, to: day) ?? cy.end
            let ate = txs.contains { $0.categoryID == "food" && $0.date >= day && $0.date < end }
            run = ate ? 0 : run + 1
            longest = max(longest, run)
            day = end
        }
        let favTx: Transaction? = fav.flatMap { pair in pair.value.max(by: { a, b in a.date < b.date }) }
        return MonthReview(start: cy.start, end: cy.end, spent: spent,
                           previous: prevTx.isEmpty ? nil : prevTx.reduce(0) { $0 + $1.spentHome }, count: txs.count,
                           topDay: top.map { kv in (date: kv.key, amount: kv.value) },
                           favorite: favTx.map { t in (name: t.displayName, icon: d.category(t.categoryID).symbol, visits: fav?.value.count ?? 0) },
                           topCategories: Array(cats), longestNoDelivery: longest,
                           saved: d.goals.reduce(0) { $0 + $1.saved })
    }

    // MARK: Unusual purchase

    /// A big amount at a merchant seen for the first time, or far above what that category usually costs.
    static func isUnusual(_ d: AppData, _ tx: Transaction) -> Bool {
        guard tx.kind == .debit, tx.amountHome >= 400 else { return false }
        let others = d.transactions.filter { $0.id != tx.id && $0.counts && $0.date < tx.date }
        if !tx.merchantKey.isEmpty, !others.contains(where: { $0.merchantKey == tx.merchantKey }), tx.amountHome >= 800 { return true }
        let since = tx.date.addingTimeInterval(-90 * 86400)
        let same = others.filter { $0.categoryID == tx.categoryID && $0.date >= since }
        guard same.count >= 4 else { return false }
        let avg = same.reduce(0) { $0 + $1.spentHome } / Double(same.count)
        return tx.amountHome > avg * 4
    }
}

extension Fmt {
    /// "يونيو 2027"
    static func monthYear(_ d: Date, _ lang: Lang) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: lang == .ar ? "ar_QA@numbers=latn" : "en_GB")
        f.dateFormat = "MMMM yyyy"
        return f.string(from: d)
    }

    /// "أكتوبر"
    static func monthName(_ d: Date, _ lang: Lang) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: lang == .ar ? "ar_QA@numbers=latn" : "en_GB")
        f.dateFormat = "MMMM"
        return f.string(from: d)
    }
}
