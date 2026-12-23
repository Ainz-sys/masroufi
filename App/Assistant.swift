import SwiftUI
import UIKit

// MARK: - The assistant: answers from your own numbers, on the phone, in three tones.

/// One answer: a sentence, optional figures (label → value), optional little bars, optional amount to log.
struct AssistantReply: Hashable {
    var text: String
    var rows: [Row] = []
    var bars: [Double] = []
    var logAmount: Double? = nil
    struct Row: Hashable { let label: String; let value: String; let warn: Bool }
}

enum AssistantEngine {
    /// 0 plain, 1 honest (صارحني), 2 hype (حمّسني)
    static func answer(_ raw: String, tone: Int, d: AppData, now: Date = Date()) -> AssistantReply {
        let lang = d.settings.language
        func t(_ k: String, _ v: [String: String] = [:]) -> String { L10n.t(k, lang, v) }
        let q = SMSParser.normalize(raw).lowercased()
        let has: ([String]) -> Bool = { words in words.contains { q.contains($0) } }
        let number = firstNumber(q)
        let m = Ledger.month(d, now: now)

        // "Can I buy … for 899?"
        if let x = number, has(["اقدر", "أقدر", "اشتري", "أشتري", "اشتر", "can i", "afford", "buy", "اخذ", "آخذ"]) {
            let daysLeft = max(1, m.daysLeft)
            let left = m.budget > 0 ? m.remaining : 0
            let before = left / Double(daysLeft), after = (left - x) / Double(daysLeft)
            var r = AssistantReply(text: "")
            if m.budget <= 0 {
                r.text = t("aNoBudget")
            } else if after >= before * 0.6 && after > 0 {
                r.text = t(["aYes0", "aYes1", "aYes2"][tone])
            } else if after > 0 {
                r.text = t(["aTight0", "aTight1", "aTight2"][tone])
            } else {
                r.text = t(["aNo0", "aNo1", "aNo2"][tone], ["o": Fmt.m0(-(left - x))])
            }
            if m.budget > 0 {
                r.rows.append(.init(label: t("aPerDay"), value: t("aFromTo", ["a": Fmt.m0(before), "b": Fmt.m0(max(0, after))]), warn: after < before * 0.6))
            }
            if let g = d.goals.filter({ !$0.done && $0.monthlyNeeded(now: now) != nil }).first, let need = g.monthlyNeeded(now: now), need > 0 {
                let weeks = Int((x / need * 4.3).rounded(.up))
                r.rows.append(.init(label: t("aGoal", ["g": g.name]), value: weeks <= 1 ? t("aWeek") : t(weeks > 10 ? "aWeeks11" : "aWeeks", ["n": "\(weeks)"]), warn: true))
            }
            r.logAmount = x
            return r
        }

        // "How much did I spend on karak / food?"
        if has(["كم صرفت", "صرفت على", "how much", "spent on", "spend on", "مصروفي على"]) {
            let target = q.replacingOccurrences(of: "كم صرفت على", with: "").replacingOccurrences(of: "كم صرفت", with: "")
                .replacingOccurrences(of: "how much did i spend on", with: "").replacingOccurrences(of: "how much", with: "")
                .replacingOccurrences(of: "spent on", with: "").replacingOccurrences(of: "؟", with: "").replacingOccurrences(of: "?", with: "")
                .replacingOccurrences(of: "هالشهر", with: "").replacingOccurrences(of: "this month", with: "")
                .trimmingCharacters(in: .whitespaces)
            let folded = Category.arabicFold(target)
            var cat: Category? = nil
            if folded.count >= 2 {
                cat = d.categories.first(where: { c in
                    let n = Category.arabicFold(c.name(lang).lowercased())
                    return n.contains(folded) || folded.contains(n) || c.nameEN.lowercased().contains(folded)
                })
            }
            let inCycle = d.transactions.filter { $0.counts && $0.date >= m.start && $0.date < m.end }
            let prev = Ledger.previousCycle(d, before: m.start)
            let inPrev = d.transactions.filter { $0.counts && $0.date >= prev.start && $0.date < prev.end }
            let match: (Transaction) -> Bool = { tx in
                if let c = cat { return tx.categoryID == c.id }
                guard folded.count >= 2 else { return true }
                return Category.arabicFold(tx.displayName.lowercased()).contains(folded) || tx.merchant.lowercased().contains(folded)
            }
            let now1 = inCycle.filter(match), was = inPrev.filter(match)
            guard !now1.isEmpty || !was.isEmpty else { return AssistantReply(text: t("aNothing", ["x": target])) }
            let a = now1.reduce(0) { $0 + $1.spentHome }, b = was.reduce(0) { $0 + $1.spentHome }
            let name = cat?.name(lang) ?? target
            var r = AssistantReply(text: t("aSpentOn", ["x": name, "a": Fmt.m0(a), "n": "\(now1.count)"]))
            if b > 0 {
                let pct = Int(((a - b) / b * 100).rounded())
                r.text += " " + t(pct > 5 ? ["aUp0", "aUp1", "aUp2"][tone] : pct < -5 ? ["aDown0", "aDown1", "aDown2"][tone] : "aSame", ["p": "\(abs(pct))"])
                r.rows.append(.init(label: t("lastMonthL"), value: "\u{200E}" + Fmt.m0(b), warn: false))
            }
            return r
        }

        // "Be honest about this week"
        if has(["الاسبوع", "الأسبوع", "هالاسبوع", "هالأسبوع", "week", "صارحني"]) {
            let cal = Calendar.current
            let today = cal.startOfDay(for: now)
            var bars: [Double] = []
            for i in (0..<7).reversed() {
                let day = cal.date(byAdding: .day, value: -i, to: today) ?? today
                let end = cal.date(byAdding: .day, value: 1, to: day) ?? day
                bars.append(d.transactions.filter { $0.counts && $0.date >= day && $0.date < end }.reduce(0) { $0 + $1.spentHome })
            }
            let start = cal.date(byAdding: .day, value: -6, to: today) ?? today
            let week = d.transactions.filter { $0.counts && $0.date >= start }
            let food = week.filter { $0.categoryID == "food" }.count
            var r = AssistantReply(text: t("aWeekTotal", ["a": Fmt.m0(bars.reduce(0, +))]), bars: bars)
            if food >= 4 { r.text += " " + t(["aFood0", "aFood1", "aFood2"][tone], ["n": "\(food)"]) }
            if let ins = Ledger.insight(d, now: now) {
                r.text += " " + t("insightLine", ["c": d.category(ins.categoryID).name(lang), "p": "\(ins.pct)"]) + "."
            } else if let best = Ledger.categoryChanges(d, lang: lang, now: now).last, best.pct < -5 {
                r.text += " " + t(["aGood0", "aGood1", "aGood2"][tone], ["c": best.name, "p": "\(abs(best.pct))"])
            }
            return r
        }

        // "Where can I save?"
        if has(["اوفر", "أوفر", "وفر", "توفير", "save", "saving"]) {
            let ups = Ledger.categoryChanges(d, lang: lang, now: now).filter { $0.pct > 10 && Ledger.group(of: $0.id, in: d) == .flex }.prefix(2)
            let spent = Ledger.spentByCategory(d, from: m.start, to: m.end)
            guard !ups.isEmpty || !spent.isEmpty else { return AssistantReply(text: t("aNoData")) }
            var r = AssistantReply(text: t(["aSave0", "aSave1", "aSave2"][tone]))
            if ups.isEmpty, let top = spent.filter({ Ledger.group(of: $0.key, in: d) == .flex }).max(by: { $0.value < $1.value }) {
                r.rows.append(.init(label: d.category(top.key).name(lang), value: t("aHalf", ["n": Fmt.m0(top.value / 2)]), warn: false))
            }
            for c in ups {
                let v = spent[c.id] ?? 0
                r.rows.append(.init(label: c.name + " (+\(c.pct)" + (lang == .ar ? "٪)" : "%)"), value: t("aHalf", ["n": Fmt.m0(v / 2)]), warn: true))
            }
            if let s = Ledger.recurring(d, now: now).first(where: { $0.stopped || $0.increased }) {
                r.rows.append(.init(label: s.name, value: s.stopped ? t("stoppedQ") : t("upFrom", ["p": Fmt.m0(s.previous ?? 0)]), warn: true))
            }
            return r
        }

        // "Compare with last month"
        if has(["قارن", "مقارنة", "الشهر الماضي", "compare", "last month"]) {
            let changes = Ledger.categoryChanges(d, lang: lang, now: now)
            guard !changes.isEmpty else { return AssistantReply(text: t("needHistory")) }
            var r = AssistantReply(text: t("aCompare"))
            for c in changes.prefix(4) {
                r.rows.append(.init(label: c.name, value: "\u{200E}" + (c.pct > 0 ? "+" : "") + "\(c.pct)" + (lang == .ar ? "٪" : "%"), warn: c.pct > 0))
            }
            return r
        }

        // Subscriptions
        if has(["اشتراك", "اشتراكات", "فواتير", "subscription", "bills"]) {
            let subs = Ledger.recurring(d, now: now).filter { !$0.stopped }
            guard !subs.isEmpty else { return AssistantReply(text: t("subsEmptyP")) }
            var r = AssistantReply(text: t("aSubs", ["n": "\(subs.count)", "a": Fmt.m0(subs.reduce(0) { $0 + $1.monthly })]))
            for s in subs.prefix(4) { r.rows.append(.init(label: s.name, value: "\u{200E}" + Fmt.m(s.amount), warn: s.increased)) }
            return r
        }

        // Goals
        if has(["هدف", "اهداف", "أهداف", "goal"]) {
            guard !d.goals.isEmpty else { return AssistantReply(text: t("goalsEmptyP")) }
            var r = AssistantReply(text: t(["aGoals0", "aGoals1", "aGoals2"][tone]))
            for g in d.goals.prefix(4) {
                r.rows.append(.init(label: g.name, value: "\u{200E}" + Fmt.m0(g.saved) + " / " + Fmt.m0(g.target), warn: false))
            }
            return r
        }

        // How much is left
        if has(["باقي", "كم بقى", "متبقي", "left", "remaining", "budget", "ميزانية"]) {
            guard m.budget > 0 else { return AssistantReply(text: t("aNoBudget")) }
            var r = AssistantReply(text: m.remaining >= 0 ? t(["aLeft0", "aLeft1", "aLeft2"][tone], ["l": Fmt.m0(m.remaining), "d": Fmt.m0(m.perDay)])
                                                         : t("aOver", ["o": Fmt.m0(-m.remaining)]))
            r.rows.append(.init(label: t("toPayday", ["n": L10n.days(max(0, m.daysLeft - 1), lang)]), value: "", warn: false))
            return r
        }

        return AssistantReply(text: t("aHelp"))
    }

    static func firstNumber(_ s: String) -> Double? {
        let re = try? NSRegularExpression(pattern: #"[0-9][0-9,]*(?:\.[0-9]+)?"#)
        let ns = s as NSString
        guard let m = re?.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return Double(ns.substring(with: m.range).replacingOccurrences(of: ",", with: ""))
    }
}

// MARK: - Screen

struct AssistantButton: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var nav: Nav
    var body: some View {
        Button { nav.sheet = .assistant } label: {
            Image(systemName: "sparkles").font(.system(size: 19, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(Circle().fill(LinearGradient(colors: [Color(hex: 0x6B3A8F), Color(hex: 0x3A1D4F)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                .overlay(Circle().strokeBorder(Color(hex: 0xB39DFF).opacity(0.45), lineWidth: 1))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(store.t("assistant"))
    }
}

struct AssistantScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var nav: Nav
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    struct Message: Identifiable, Hashable { let id = UUID(); let mine: Bool; let text: String; var reply: AssistantReply? = nil }
    @State private var messages: [Message] = []
    @State private var text = ""
    @State private var tone = 0
    @FocusState private var focused: Bool

    var suggestions: [String] { ["sg1", "sg2", "sg3", "sg4", "sg5"].map { store.t($0) } }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "sparkles").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(LinearGradient(colors: [Color(hex: 0x6B3A8F), Color(hex: 0x3A1D4F)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.t("assistant")).font(.alx(22, .bold)).foregroundStyle(p.label)
                    Text(store.t("assistantSub")).font(.alx(12.5)).foregroundStyle(p.label2)
                }
                Spacer()
                RoundButton(systemImage: "xmark", label: store.t("done")) { dismiss() }
            }
            .padding(.horizontal, 18).padding(.top, 14)
            PillSegments(titles: [store.t("toneNormal"), store.t("toneHonest"), store.t("toneHype")], selection: $tone)
                .padding(.top, 12)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 12) {
                        if messages.isEmpty {
                            VStack(spacing: 8) {
                                Icon3D(name: "robot", size: 70, shadow: true)
                                Text(store.t("assistantHello")).font(.alx(15)).foregroundStyle(p.label2).multilineTextAlignment(.center)
                            }
                            .padding(.top, 40).padding(.horizontal, 30)
                        }
                        ForEach(messages) { m in bubble(m).id(m.id) }
                    }
                    .padding(.horizontal, 18).padding(.vertical, 14)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: messages.count) { _, _ in
                    if let last = messages.last { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(suggestions, id: \.self) { s in Chip(title: s, selected: false) { ask(s) } }
                }
                .padding(.horizontal, 18)
            }
            .padding(.bottom, 8)
            HStack(spacing: 10) {
                TextField("", text: $text, prompt: Text(store.t("askPh")).foregroundColor(p.label3))
                    .font(.alx(16)).foregroundStyle(p.label)
                    .focused($focused).submitLabel(.send).onSubmit { ask(text) }
                Button { ask(text) } label: {
                    Image(systemName: "arrow.up").font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44).background(Circle().fill(Tok.tint))
                }
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                .opacity(text.trimmingCharacters(in: .whitespaces).isEmpty ? 0.5 : 1)
                .accessibilityLabel(store.t("send"))
            }
            .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 6)
            .background(p.surface, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .padding(.horizontal, 18).padding(.bottom, 10)
        }
        .background(p.bg.ignoresSafeArea())
        .onAppear {
            guard messages.isEmpty, Demo.screen == "assistant" else { return }
            tone = 2; ask(store.t("sg1Demo"))
            tone = 1; ask(store.t("sg2"))
        }
    }

    func ask(_ q: String) {
        let s = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        text = ""
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let r = AssistantEngine.answer(s, tone: tone, d: store.data)
        messages.append(Message(mine: true, text: s))
        messages.append(Message(mine: false, text: r.text, reply: r))
    }

    @ViewBuilder func bubble(_ m: Message) -> some View {
        if m.mine {
            HStack {   // your question on the trailing side, the answer on the leading side
                Spacer(minLength: 50)
                Text(m.text).font(.alx(16, .medium)).foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .background(Tok.tint, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
        } else {
            HStack {
                VStack(alignment: .leading, spacing: 12) {
                    Text(m.text).font(.alx(16)).foregroundStyle(p.label).fixedSize(horizontal: false, vertical: true)
                    if let r = m.reply, !r.rows.isEmpty {
                        VStack(spacing: 8) {
                            ForEach(r.rows, id: \.self) { row in
                                HStack {
                                    Text(row.label).font(.alx(14)).foregroundStyle(p.label2).lineLimit(2)
                                    Spacer(minLength: 8)
                                    Text(row.value).font(.alx(14.5, .semibold)).monospacedDigit().foregroundStyle(row.warn ? Tok.warning : p.label)
                                }
                            }
                        }
                        .padding(12)
                        .background(p.surface2, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    if let r = m.reply, !r.bars.isEmpty {
                        let top = max(1, r.bars.max() ?? 1)
                        HStack(alignment: .bottom, spacing: 6) {
                            ForEach(Array(r.bars.enumerated()), id: \.offset) { _, v in
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(v > 0 ? Color(hex: 0xFF7B7B) : p.surface2)
                                    .frame(height: max(8, CGFloat(v / top) * 70))
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .frame(height: 70, alignment: .bottom)
                        .environment(\.layoutDirection, store.lang == .ar ? .rightToLeft : .leftToRight)
                    }
                    if let r = m.reply, let a = r.logAmount {
                        SmallButton(title: store.t("logIt", ["a": Fmt.m0(a)]), ghost: true) {
                            nav.pendingAmount = a
                            nav.sheet = .add(paste: false)
                        }
                    }
                }
                .padding(14)
                .background(p.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
                Spacer(minLength: 30)
            }
        }
    }
}
