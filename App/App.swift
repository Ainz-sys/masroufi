import SwiftUI
import AppIntents
import UserNotifications
import WidgetKit

@main
struct MasroufiApp: App {
    @StateObject private var store = Store.shared
    @Environment(\.scenePhase) private var phase
    private let notificationDelegate = NotificationDelegate()

    init() { UNUserNotificationCenter.current().delegate = notificationDelegate }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
        }
        .onChange(of: phase) { _, p in
            AppLock.shared.phaseChanged(p)
            guard p == .active else { return }
            store.reload()
            store.weeklyCheck()
            store.autoBackupIfDue()
            Task { await store.refreshRates(); await store.scheduleReminders() }
        }
    }
}

/// Shows notifications while the app is open too.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
}

// MARK: - Store

@MainActor
final class Store: ObservableObject {
    static let shared = Store()
    @Published private(set) var data: AppData

    private init() {
        if Demo.active { data = Demo.data(); return }
        var d = Persistence.load()
        if Ledger.repair(&d) { Persistence.save(d) }
        Currency.live = d.rates
        data = d
    }

    var lang: Lang { data.settings.language }
    var palette: Palette { Palette.named(data.settings.background) }
    func t(_ key: String, _ vars: [String: String] = [:]) -> String { L10n.t(key, lang, vars) }
    func reload() {
        guard !Demo.active else { return }
        let disk = Persistence.load()
        if disk.rev >= data.rev { data = disk }          // never step back to an older copy (one that missed a save)
        else { Persistence.save(data) }
        Currency.live = data.rates
    }

    // MARK: Currencies

    /// Today's exchange rates (at most twice a day, or now when asked).
    func refreshRates(force: Bool = false) async {
        guard !Demo.active else { return }
        if !force, let last = data.ratesDate, Date().timeIntervalSince(last) < 12 * 3600 { return }
        guard let r = await Currency.fetch() else { return }
        Currency.live = r
        update { $0.rates = r; $0.ratesDate = Date() }
    }

    // MARK: Smart notifications

    /// A reminder the day before each subscription or bill renews (9 in the morning).
    func scheduleReminders() async {
        let center = UNUserNotificationCenter.current()
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("sub-") }
        center.removePendingNotificationRequests(withIdentifiers: old)
        guard data.settings.remindRenewals, !Demo.active else { return }
        let cal = Calendar.current
        for s in Ledger.recurring(data, includeStopped: false) where s.next.timeIntervalSinceNow < 40 * 86400 {
            guard let day = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: s.next)),
                  let fire = cal.date(bySettingHour: 9, minute: 0, second: 0, of: day), fire > Date() else { continue }
            let c = UNMutableNotificationContent()
            c.title = t("nRenewT", ["m": s.name])
            c.body = s.increased ? t("nRenewUp", ["a": Fmt.m(s.amount), "p": Fmt.m(s.previous ?? 0)])
                                 : t(s.variable ? "nRenewVar" : "nRenewB", ["a": Fmt.m(s.variable ? s.average : s.amount)])
            c.sound = .default
            c.threadIdentifier = "masroufi-subs"
            let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            try? await center.add(UNNotificationRequest(identifier: "sub-\(s.id)", content: c,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }
    }

    /// Once a week (the first time the app or the automation runs in a new week): the week in one notification.
    func weeklyCheck() {
        guard !Demo.active, data.settings.weeklySummary, data.settings.onboarded else { return }
        let cal = Calendar.current
        let now = Date()
        let c = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: now)
        let key = "\(c.yearForWeekOfYear ?? 0)-\(c.weekOfYear ?? 0)"
        if data.weeklySent == nil { update { $0.weeklySent = key }; return }   // start counting from now
        guard data.weeklySent != key else { return }
        let end = cal.startOfDay(for: now)
        let start = cal.date(byAdding: .day, value: -7, to: end) ?? end
        let prevStart = cal.date(byAdding: .day, value: -14, to: end) ?? end
        let week = data.transactions.filter { $0.counts && $0.date >= start && $0.date < end }
        update { $0.weeklySent = key }
        guard !week.isEmpty else { return }
        let spent = week.reduce(0) { $0 + $1.spentHome }
        let prev = data.transactions.filter { $0.counts && $0.date >= prevStart && $0.date < start }.reduce(0) { $0 + $1.spentHome }
        let top = Dictionary(grouping: week, by: \.categoryID).mapValues { $0.reduce(0) { $0 + $1.spentHome } }.max { $0.value < $1.value }
        var body = t("nWeekB", ["s": Fmt.m0(spent), "c": top.map { data.category($0.key).name(lang) } ?? ""])
        if prev > 0 {
            let pct = Int(((spent - prev) / prev * 100).rounded())
            if pct != 0 { body += " · " + t(pct < 0 ? "nWeekLess" : "nWeekMore", ["p": "\(abs(pct))"]) }
        }
        Notifier.send(t("nWeekT"), body)
    }

    // MARK: Goals, challenges, round-up

    func saveGoal(_ g: Goal) { update { d in if let i = d.goals.firstIndex(where: { $0.id == g.id }) { d.goals[i] = g } else { d.goals.append(g) } } }
    func deleteGoal(_ id: String) { update { $0.goals.removeAll { $0.id == id } } }
    func addToGoal(_ id: String, _ amount: Double) {
        update { d in if let i = d.goals.firstIndex(where: { $0.id == id }) { d.goals[i].saved = max(0, d.goals[i].saved + amount) } }
    }
    /// The round-up of this month goes into a goal (the person moves the money themselves).
    func moveRoundUp(to goalID: String, _ amount: Double) {
        update { d in
            if let i = d.goals.firstIndex(where: { $0.id == goalID }) { d.goals[i].saved += amount }
            let k = Ledger.cycleKey(d)
            d.roundupMoved[k, default: 0] += amount
        }
    }
    func saveChallenge(_ c: Challenge) { update { d in if let i = d.challenges.firstIndex(where: { $0.id == c.id }) { d.challenges[i] = c } else { d.challenges.append(c) } } }
    func deleteChallenge(_ id: String) { update { $0.challenges.removeAll { $0.id == id } } }

    // MARK: Subscriptions

    func ignoreSub(_ key: String) { update { if !$0.ignoredSubs.contains(key) { $0.ignoredSubs.append(key) } } }

    // MARK: Shared trips (قطّة)

    func saveSplit(_ s: Split) { update { d in if let i = d.splits.firstIndex(where: { $0.id == s.id }) { d.splits[i] = s } else { d.splits.insert(s, at: 0) } } }
    func deleteSplit(_ id: String) { update { $0.splits.removeAll { $0.id == id } } }
    func saveSplitExpense(_ e: SplitExpense, in splitID: String) {
        update { d in
            guard let i = d.splits.firstIndex(where: { $0.id == splitID }) else { return }
            if let j = d.splits[i].expenses.firstIndex(where: { $0.id == e.id }) { d.splits[i].expenses[j] = e } else { d.splits[i].expenses.append(e) }
        }
    }
    func deleteSplitExpense(_ id: String, in splitID: String) {
        update { d in if let i = d.splits.firstIndex(where: { $0.id == splitID }) { d.splits[i].expenses.removeAll { $0.id == id } } }
    }
    /// A transaction you paid, shared between everyone in the trip.
    func addToSplit(txID: String, splitID: String) {
        guard let tx = data.transactions.first(where: { $0.id == txID }), let s = data.splits.first(where: { $0.id == splitID }) else { return }
        let e = SplitExpense(title: tx.displayName.isEmpty ? data.category(tx.categoryID).name(lang) : tx.displayName,
                             amount: tx.amountHome, paidBy: Split.me, among: s.members.map(\.id), date: tx.date, txID: tx.id)
        saveSplitExpense(e, in: splitID)
    }

    /// Text for the 3D card: today's spending on the front, this cycle on the back.
    func cardInfo() -> CardInfo {
        let m = Ledger.month(data)
        let from = Ledger.trackingStart(data, cycleStart: m.start)
        let days = max(1, (Calendar.current.dateComponents([.day], from: from, to: min(Date(), m.end)).day ?? 0) + 1)
        let digits = data.transactions.sorted { $0.date > $1.date }.first { !$0.card.isEmpty }?.card ?? "••"
        return CardInfo(label: t("spentToday"), amount: Fmt.m(m.todaySpent), currency: t("cur"), digits: digits, rtl: lang == .ar,
                        backTitle1: t("thisCycle"), backValue1: Fmt.m(m.spent), backTitle2: t("dailyAvg"), backValue2: Fmt.m(m.spent / Double(days)))
    }

    func update(_ change: (inout AppData) -> Void) {
        if Demo.active { var d = data; change(&d); data = d; return }
        // the newer of the saved copy (the Shortcuts action may have added to it) and the one in memory
        let disk = Persistence.load()
        var d = disk.rev >= data.rev ? disk : data
        change(&d)
        d.rev = max(disk.rev, data.rev) + 1
        data = d
        Persistence.save(d)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func setting<T>(_ kp: WritableKeyPath<Settings, T>) -> Binding<T> {
        Binding(get: { self.data.settings[keyPath: kp] }, set: { v in self.update { $0.settings[keyPath: kp] = v } })
    }

    // Logging from the automation
    @discardableResult
    func logSMS(_ text: String) -> LogResult {
        let disk = Persistence.load()
        var d = disk.rev >= data.rev ? disk : data
        let r = Ledger.log(text: text, into: &d)
        d.lastAutoRun = Date()   // proof the automation works, even when the message wasn't a purchase
        d.rev = max(disk.rev, data.rev) + 1
        data = d
        Persistence.save(d)
        if !r.added.isEmpty {
            WidgetCenter.shared.reloadAllTimelines()
            Notifier.announce(r, data: d)
        }
        weeklyCheck()
        return r
    }

    /// Logging from the Apple Pay (Wallet) automation.
    @discardableResult
    func logApplePay(amount: String, merchant: String, card: String) -> LogResult {
        let disk = Persistence.load()
        var d = disk.rev >= data.rev ? disk : data
        let r = Ledger.logApplePay(amount: amount, merchant: merchant, card: card, into: &d)
        d.rev = max(disk.rev, data.rev) + 1
        data = d
        Persistence.save(d)
        if !r.added.isEmpty {
            WidgetCenter.shared.reloadAllTimelines()
            Notifier.announce(r, data: d)
        }
        weeklyCheck()
        return r
    }

    // Review queue
    func confirm(_ id: String) { update { d in if let i = d.transactions.firstIndex(where: { $0.id == id }) { d.transactions[i].reviewed = true } } }

    /// Confirms with a category, and (optionally) remembers it for every transaction from this merchant.
    func confirm(_ id: String, category: String, always: Bool) {
        update { d in
            guard let i = d.transactions.firstIndex(where: { $0.id == id }) else { return }
            d.transactions[i].categoryID = category
            d.transactions[i].reviewed = true
            let key = d.transactions[i].merchantKey
            if always, !key.isEmpty {
                d.merchantMap[key] = category
                for j in d.transactions.indices where d.transactions[j].merchantKey == key { d.transactions[j].categoryID = category }
            }
        }
    }

    func confirmAll() { update { d in for i in d.transactions.indices where d.transactions[i].needsReview { d.transactions[i].reviewed = true } } }

    // Tags
    func addTag(_ id: String, _ raw: String) {
        let t = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "").replacingOccurrences(of: " ", with: "_")
        guard !t.isEmpty else { return }
        update { d in
            guard let i = d.transactions.firstIndex(where: { $0.id == id }) else { return }
            var tags = d.transactions[i].tags ?? []
            if !tags.contains(t) { tags.append(t) }
            d.transactions[i].tags = tags
        }
    }

    func removeTag(_ id: String, _ t: String) {
        update { d in
            guard let i = d.transactions.firstIndex(where: { $0.id == id }) else { return }
            d.transactions[i].tags?.removeAll { $0 == t }
            if d.transactions[i].tags?.isEmpty == true { d.transactions[i].tags = nil }
        }
    }

    var allTags: [String] { Array(Set(data.transactions.flatMap { $0.tags ?? [] })).sorted() }

    // Planning
    func savePlanned(_ p: PlannedExpense) {
        update { d in if let i = d.planned.firstIndex(where: { $0.id == p.id }) { d.planned[i] = p } else { d.planned.append(p) } }
    }
    func deletePlanned(_ id: String) { update { $0.planned.removeAll { $0.id == id } } }
    func saveMerchantBudget(_ b: MerchantBudget) {
        update { d in if let i = d.merchantBudgets.firstIndex(where: { $0.id == b.id }) { d.merchantBudgets[i] = b } else { d.merchantBudgets.append(b) } }
    }
    func deleteMerchantBudget(_ id: String) { update { $0.merchantBudgets.removeAll { $0.id == id } } }

    /// The person finished setting up the automation in Shortcuts (iOS doesn't let apps check this themselves).
    func confirmAuto() { update { $0.autoConfirmed = $0.autoConfirmed ?? Date() } }

    // Transactions
    /// Older bank messages pasted in: each is dated from its own text (or `undated`), so it comes off the right month.
    func addPasted(_ text: String, undated: Date? = nil) -> Int {
        var n = 0
        update { d in
            for (p, raw) in Ledger.parseMany(text) where !d.transactions.contains(where: { $0.raw == raw.trimmingCharacters(in: .whitespacesAndNewlines) }) {
                d.transactions.append(Ledger.transaction(from: p, raw: raw, data: d, now: Date(), live: false, undated: undated)); n += 1
                if p.kind == .credit { Ledger.linkRefund(&d, credit: d.transactions.count - 1, keyword: SMSParser.isRefundText(raw)) }
            }
            Ledger.linkTransfers(&d)
        }
        return n
    }

    func addManual(amount: Double, merchant: String, categoryID: String, date: Date, kind: TxKind, source: TxSource = .manual, currency: String = "QAR") {
        let m = merchant.trimmingCharacters(in: .whitespaces)
        update { $0.transactions.append(Transaction(date: date, amount: amount, currency: currency, amountHome: Currency.toQAR(amount, currency), kind: kind,
                                                     merchant: m, merchantKey: SMSParser.merchantKey(m), categoryID: categoryID, source: source)) }
    }

    func editTx(_ id: String, _ change: @escaping (inout Transaction) -> Void) {
        update { d in if let i = d.transactions.firstIndex(where: { $0.id == id }) { change(&d.transactions[i]) } }
    }

    func setCategory(_ id: String, _ cat: String) {
        update { d in
            guard let i = d.transactions.firstIndex(where: { $0.id == id }) else { return }
            d.transactions[i].categoryID = cat
            if d.transactions[i].reviewed == false { d.transactions[i].reviewed = true }   // picking a category settles it
            let key = d.transactions[i].merchantKey
            if !key.isEmpty, d.merchantMap[key] != nil { d.merchantMap[key] = cat }
        }
    }

    /// Merchant memory: future (and existing) transactions from this merchant get this category.
    func toggleRemember(_ id: String) {
        update { d in
            guard let tx = d.transactions.first(where: { $0.id == id }), !tx.merchantKey.isEmpty else { return }
            if d.merchantMap[tx.merchantKey] == tx.categoryID { d.merchantMap[tx.merchantKey] = nil; return }
            d.merchantMap[tx.merchantKey] = tx.categoryID
            for i in d.transactions.indices where d.transactions[i].merchantKey == tx.merchantKey { d.transactions[i].categoryID = tx.categoryID }
        }
    }

    /// Deleting a purchase deletes its refunds too; deleting a refund gives the purchase its amount back.
    func deleteTx(_ id: String) {
        update { d in
            if let tx = d.transactions.first(where: { $0.id == id }), tx.isRefund { Ledger.unlinkRefund(&d, credit: id) }
            // the other side of a transfer goes back to being ordinary money in or out
            if let other = d.transactions.first(where: { $0.id == id })?.transferWith, let j = d.transactions.firstIndex(where: { $0.id == other }) {
                d.transactions[j].transfer = nil; d.transactions[j].transferWith = nil
            }
            d.transactions.removeAll { $0.id == id || $0.refundOf == id }
        }
    }

    // Refunds
    func unlinkRefund(_ creditID: String) { update { Ledger.unlinkRefund(&$0, credit: creditID) } }

    func linkRefund(_ creditID: String, to purchaseID: String) {
        update { d in
            guard let ci = d.transactions.firstIndex(where: { $0.id == creditID }), let ti = d.transactions.firstIndex(where: { $0.id == purchaseID }) else { return }
            Ledger.link(&d, credit: ci, purchase: ti)
        }
    }

    /// Renames a transaction. With `all`, every transaction from the same merchant gets the name, and new ones will too.
    /// An empty name (or the original one) goes back to the merchant from the bank message.
    func renameTx(_ id: String, to name: String, all: Bool) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        update { d in
            guard let i = d.transactions.firstIndex(where: { $0.id == id }) else { return }
            let tx = d.transactions[i]
            let title: String? = (n.isEmpty || n == tx.merchant) ? nil : n
            if all, !tx.merchantKey.isEmpty {
                d.merchantNames[tx.merchantKey] = title
                for j in d.transactions.indices where d.transactions[j].merchantKey == tx.merchantKey { d.transactions[j].title = title }
            } else {
                d.transactions[i].title = title
            }
        }
    }

    // Categories
    func saveCategory(_ c: Category) {
        update { d in
            if let i = d.categories.firstIndex(where: { $0.id == c.id }) { d.categories[i] = c }
            else { d.categories.insert(c, at: max(0, d.categories.count - 2)) }
        }
    }

    func deleteCategory(_ id: String) {
        update { d in
            d.categories.removeAll { $0.id == id && !$0.builtIn }
            for i in d.transactions.indices where d.transactions[i].categoryID == id { d.transactions[i].categoryID = "other" }
            d.merchantMap = d.merchantMap.filter { $0.value != id }
        }
    }

    /// Deletes everything that was recorded (transactions and all that was built on them: goals, plans, splits, challenges…).
    /// With `settings`, the settings too (budget, salary day, name, look) and the app starts over from the welcome screens.
    /// Every copy of the file goes, then a fresh one is written that's newer than anything in memory.
    /// Puts restored data in place of everything (Backup).
    func replaceAll(_ r: AppData) {
        data = r
        Persistence.save(r)
        Currency.live = r.rates
        WidgetCenter.shared.reloadAllTimelines()
    }

    func wipe(settings: Bool = false) {
        guard !Demo.active else { return }
        // a copy first, so a delete can be taken back from Backup
        if !data.transactions.isEmpty || !data.goals.isEmpty { backupNow(note: "before-delete") }
        var fresh = AppData()
        if settings { fresh.settings.language = data.settings.language } else { fresh.settings = data.settings }
        fresh.rates = data.rates; fresh.ratesDate = data.ratesDate
        fresh.refundsChecked = true
        fresh.backupFolder = data.backupFolder; fresh.backupFolderName = data.backupFolderName
        fresh.autoBackup = data.autoBackup; fresh.lastBackup = data.lastBackup
        if !settings { fresh.cards = data.cards }
        fresh.rev = max(Persistence.load().rev, data.rev) + 1
        Persistence.eraseFiles()
        data = fresh
        Persistence.save(fresh)
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        WidgetCenter.shared.reloadAllTimelines()
    }
}

// MARK: - Notifications

enum Notifier {
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func send(_ title: String, _ body: String) {
        let c = UNMutableNotificationContent()
        c.title = title; c.body = body; c.sound = .default; c.threadIdentifier = "masroufi"
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }

    static func alertText(_ a: BudgetAlert, _ d: AppData) -> (String, String) {
        let lang = d.settings.language
        let v = ["s": Fmt.m(a.spent), "b": Fmt.m0(a.budget), "l": Fmt.m(a.budget - a.spent), "o": Fmt.m(a.spent - a.budget),
                 "c": a.categoryID.map { d.category($0).name(lang) } ?? ""]
        switch a.kind {
        case .near: return (L10n.t("nNearT", lang), L10n.t("nNearB", lang, v))
        case .over: return (L10n.t("nOverT", lang), L10n.t("nOverB", lang, v))
        case .categoryNear: return (L10n.t("nCatNearT", lang, v), L10n.t("nCatB", lang, v))
        case .categoryOver: return (L10n.t("nCatOverT", lang, v), L10n.t("nCatB", lang, v))
        }
    }

    /// "Left this month: 10,678.50 of 15,000 QAR" (or what was spent this month when there is no budget).
    static func monthLine(_ d: AppData) -> String {
        let lang = d.settings.language, m = Ledger.month(d)
        if m.budget <= 0 { return L10n.t("nSpent", lang, ["s": Fmt.m(m.spent)]) }
        return m.remaining < 0 ? L10n.t("nOver", lang, ["o": Fmt.m(-m.remaining)]) : L10n.t("nLeft", lang, ["l": Fmt.m(m.remaining), "b": Fmt.m0(m.budget)])
    }

    static func announce(_ r: LogResult, data d: AppData) {
        guard let tx = r.added.last else { return }
        let lang = d.settings.language
        if let pid = tx.refundOf { // money back for a purchase: say so, and that it no longer counts
            let p = d.transactions.first { $0.id == pid }
            let name = (p?.displayName.isEmpty == false ? p?.displayName : nil) ?? tx.displayName
            send(L10n.t("nRefundT", lang, ["a": Fmt.m(tx.amountHome)]), L10n.t("nRefundB", lang, ["m": name]) + "\n" + monthLine(d))
            return
        }
        if tx.isTransfer { // money moved between the person's own cards: not spending, so said plainly
            guard d.settings.notifyEach else { return }
            let other = d.transactions.first { $0.id == tx.transferWith }
            let from: Transaction? = tx.kind == .debit ? tx : other
            let to: Transaction? = tx.kind == .debit ? other : tx
            func label(_ x: Transaction?) -> String {
                guard let x, !x.walletKey.isEmpty else { return "—" }
                if let n = d.cards.first(where: { $0.key == x.walletKey })?.name, !n.isEmpty { return n }
                return "••" + x.walletKey.dropFirst(2)
            }
            send(L10n.t("nTransferT", lang, ["a": Fmt.m(tx.amountHome)]), L10n.t("nTransferB", lang, ["f": label(from), "t": label(to)]))
            return
        }
        if r.unusual && d.settings.notifyUnusual { // a big amount at a new merchant, or far above usual: ask
            let name = tx.displayName.isEmpty ? d.category(tx.categoryID).name(lang) : tx.displayName
            send(L10n.t("nOddT", lang), L10n.t("nOddB", lang, ["a": Fmt.m(tx.amountHome), "m": name]))
            return
        }
        var title = L10n.t(tx.kind == .credit ? "nCredit" : "nDebit", lang, ["a": Fmt.m(tx.amountHome), "c": d.category(tx.categoryID).name(lang)])
        if tx.currency != "QAR" { title += " (" + Currency.format(tx.amount, tx.currency) + ")" }
        if tx.kind == .debit, let s = Ledger.recurring(d, includeStopped: false).first(where: { $0.id == tx.merchantKey }), s.increased,
           abs(s.amount - tx.amountHome) < 0.011 {
            title += " · " + L10n.t("nPriceUp", lang, ["p": Fmt.m(s.previous ?? 0)])
        }
        if let first = r.alerts.first {
            let (t0, b0) = alertText(first, d)
            send(t0, b0 + "\n" + title)
            for a in r.alerts.dropFirst() { let (t1, b1) = alertText(a, d); send(t1, b1) }
        } else if d.settings.notifyEach {
            send(title, (tx.displayName.isEmpty ? "" : tx.displayName + "\n") + monthLine(d))
        }
    }
}

// MARK: - Shortcuts action used by the Message automation

struct LogBankMessageIntent: AppIntent {
    static var title: LocalizedStringResource = "سجّل رسالة البنك"
    static var description = IntentDescription("يقرأ رسالة البنك ويسجّل العملية في مصروفي. Reads a bank SMS and logs the transaction.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "الرسالة")
    var message: String

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let r = Store.shared.logSMS(message)
        guard let tx = r.added.last else { return .result(value: r.status) }
        return .result(value: "logged \(Fmt.m(tx.amountHome)) QAR · \(tx.displayName)")
    }
}

/// Used by the Shortcuts automation "Transaction" (Wallet): runs the moment a card in Wallet is used with Apple Pay.
struct LogApplePayIntent: AppIntent {
    static var title: LocalizedStringResource = "سجّل دفعة Apple Pay"
    static var description = IntentDescription("يسجّل الدفعة في مصروفي لحظة ما تدفع بـ Apple Pay. Logs an Apple Pay purchase as you pay.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "المبلغ")
    var amount: String

    @Parameter(title: "التاجر")
    var merchant: String

    @Parameter(title: "البطاقة")
    var card: String?

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let r = Store.shared.logApplePay(amount: amount, merchant: merchant, card: card ?? "")
        guard let tx = r.added.last else { return .result(value: r.status) }
        return .result(value: "logged \(Fmt.m(tx.amountHome)) QAR · \(tx.displayName)")
    }
}

struct TodaySummaryIntent: AppIntent {
    static var title: LocalizedStringResource = "كم باقي من ميزانيتي؟"
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication   // never read out on a locked phone

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let line = Notifier.monthLine(Persistence.load())
        return .result(dialog: "\(line)")
    }
}

struct MasroufiShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: LogBankMessageIntent(), phrases: ["سجّل رسالة البنك في \(.applicationName)", "Log a bank message in \(.applicationName)"],
                    shortTitle: "سجّل رسالة البنك", systemImageName: "message")
        AppShortcut(intent: LogApplePayIntent(), phrases: ["سجّل دفعة Apple Pay في \(.applicationName)", "Log an Apple Pay purchase in \(.applicationName)"],
                    shortTitle: "سجّل دفعة Apple Pay", systemImageName: "wave.3.right.circle")
        AppShortcut(intent: TodaySummaryIntent(), phrases: ["كم باقي من ميزانيتي في \(.applicationName)", "What's left of my budget in \(.applicationName)"],
                    shortTitle: "كم باقي من ميزانيتي؟", systemImageName: "wallet.pass")
    }
}
