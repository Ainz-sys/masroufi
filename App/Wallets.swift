import SwiftUI
import UIKit

// MARK: - Store: cards, transfers, duplicates

extension Store {
    func setTransfer(_ id: String, _ on: Bool) { update { Ledger.setTransfer(&$0, id: id, on) } }

    func editCard(_ key: String, _ change: @escaping (inout CardMeta) -> Void) {
        update { d in
            if let i = d.cards.firstIndex(where: { $0.key == key }) { change(&d.cards[i]) }
            else { var m = CardMeta(key: key); change(&m); d.cards.append(m) }
        }
    }

    /// "بطاقة السفر", else "بطاقة ••9126" / "حساب ••1177".
    func walletLabel(_ key: String) -> String {
        if let n = data.cards.first(where: { $0.key == key })?.name.trimmingCharacters(in: .whitespaces), !n.isEmpty { return n }
        let last = String(key.dropFirst(2))
        return key.hasPrefix("a:") ? t("acctN", ["n": last]) : t("cardN", ["n": last])
    }

    func walletKind(_ w: Ledger.Wallet) -> String { t(w.isAccount ? "acctKind" : w.credit ? "creditCard" : "debitCard") }

    /// "تحويل إلى بطاقة ••9126" on the side the money left, "تحويل من …" on the side it arrived.
    func transferTitle(_ tx: Transaction) -> String {
        guard let oid = tx.transferWith, let o = data.transactions.first(where: { $0.id == oid }), !o.walletKey.isEmpty else { return t("trOwn") }
        return t(tx.kind == .credit ? "trFrom" : "trTo", ["c": walletLabel(o.walletKey)])
    }

    func keepDupe(_ a: Transaction, _ b: Transaction) {
        let k = Ledger.dupeKey(a, b)
        update { if !$0.notDupes.contains(k) { $0.notDupes.append(k) } }
    }

    func deleteMany(_ ids: Set<String>) {
        update { d in
            for i in d.transactions.indices where d.transactions[i].transferWith.map({ ids.contains($0) }) == true {
                d.transactions[i].transfer = nil; d.transactions[i].transferWith = nil
            }
            d.transactions.removeAll { ids.contains($0.id) }
        }
    }
}

// MARK: - Card face

/// A flat card in the colours of its kind: maroon debit cards, graphite-and-gold credit cards, navy accounts.
struct CardFace: View {
    @EnvironmentObject var store: Store
    let wallet: Ledger.Wallet
    var caption: String
    var amount: Double
    var compact: Bool = false

    var colors: [Color] {
        if wallet.isAccount { return [Color(hex: 0x24456E), Color(hex: 0x0C1A2E)] }
        return wallet.credit ? [Color(hex: 0x3A3842), Color(hex: 0x121117)] : [Color(hex: 0x9A2350), Color(hex: 0x3B0A1D)]
    }

    var body: some View {
        let accent = wallet.credit ? Tok.gold : Color.white
        ZStack {
            RoundedRectangle(cornerRadius: compact ? 18 : 22, style: .continuous)
                .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            // soft light across the metal
            RoundedRectangle(cornerRadius: compact ? 18 : 22, style: .continuous)
                .fill(LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0)], startPoint: .top, endPoint: .center))
            RoundedRectangle(cornerRadius: compact ? 18 : 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 8) {
                    Text(wallet.bank.isEmpty ? store.walletKind(wallet) : wallet.bank)
                        .font(.alx(compact ? 13 : 15, .semibold)).foregroundStyle(.white.opacity(0.92)).lineLimit(1)
                    Spacer(minLength: 4)
                    if wallet.isAccount {
                        Image(systemName: "building.columns.fill").font(.system(size: compact ? 14 : 17)).foregroundStyle(accent.opacity(0.85))
                    } else {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(LinearGradient(colors: [Color(hex: 0xF3DDA8), Color(hex: 0xB98E4A)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: compact ? 26 : 34, height: compact ? 19 : 25)
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.black.opacity(0.25), lineWidth: 0.5))
                    }
                }
                Spacer(minLength: 6)
                Text(caption).font(.alx(compact ? 11.5 : 13, relativeTo: .caption)).foregroundStyle(.white.opacity(0.72)).lineLimit(1)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\u{200E}" + (compact ? Fmt.m0(amount) : Fmt.m(amount))).font(.alx(compact ? 21 : 30, .semibold)).monospacedDigit()
                    Text(store.t("cur")).font(.alx(compact ? 12 : 14))
                }
                .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 6)
                HStack(spacing: 8) {
                    // the person's name for it; the kind when the bank is already on top
                    Text(!wallet.name.isEmpty ? wallet.name : wallet.bank.isEmpty ? "" : store.walletKind(wallet))
                        .font(.alx(compact ? 12 : 14, .medium)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                    Spacer(minLength: 4)
                    Text("\u{200E}•••• " + wallet.last).font(.system(size: compact ? 13 : 16, weight: .semibold, design: .monospaced))
                        .foregroundStyle(accent.opacity(0.95))
                }
            }
            .padding(compact ? 14 : 18)
        }
        .shadow(color: .black.opacity(0.35), radius: compact ? 8 : 14, x: 0, y: compact ? 5 : 9)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Home strip

/// "بطاقاتك": each card's spending this month, side by side.
struct CardsStrip: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var nav: Nav
    let wallets: [Ledger.Wallet]

    var body: some View {
        let m = Ledger.month(store.data)
        SectionHeader(title: store.t("cards")) {
            Button { nav.path.append(.cards) } label: {
                Text(store.t("nCardsMore")).font(.alx(14, .medium)).foregroundStyle(Tok.tintInk).frame(minHeight: 44)
            }
        }
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(wallets) { w in
                    let st = Ledger.walletStats(store.data, w.id, from: m.start, to: m.end)
                    Button { nav.path.append(.card(w.id)) } label: {
                        CardFace(wallet: w, caption: store.t("spentCycleS"), amount: st.spent, compact: true)
                            .frame(width: 186, height: 116)
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 6)
        }
    }
}

// MARK: - All cards

struct CardsScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var nav: Nav
    @Environment(\.palette) private var p

    var body: some View {
        let wallets = Ledger.wallets(store.data)
        let m = Ledger.month(store.data)
        let transfers = store.data.transactions.filter { $0.isTransfer && $0.kind == .debit && $0.date >= m.start && $0.date < m.end }
            .sorted { $0.date > $1.date }
        VStack(spacing: 0) {
            NavBar(title: store.t("cardsT")) { BackButton() } trailing: { Color.clear.frame(width: 46, height: 46) }
            ScrollView {
                VStack(spacing: 0) {
                    if wallets.isEmpty {
                        EmptyCard(icon: "card", title: store.t("noCardsT"), text: store.t("noCardsP")).padding(.top, 8)
                    }
                    ForEach(wallets) { w in
                        let st = Ledger.walletStats(store.data, w.id, from: m.start, to: m.end)
                        Button { nav.path.append(.card(w.id)) } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                CardFace(wallet: w, caption: store.t("spentCycleS"), amount: st.spent).frame(height: 176)
                                HStack(spacing: 10) {
                                    if w.credit, let left = w.limitLeft {
                                        miniStat(store.t("limitLeft"), Fmt.m0(left), Tok.gold)
                                    } else if let b = st.balance {
                                        miniStat(store.t("acctBal"), Fmt.m0(b), p.label)
                                    }
                                    if st.income > 0 { miniStat(store.t("inCycleS"), "+" + Fmt.m0(st.income), Tok.positive) }
                                    if st.transfersIn + st.transfersOut > 0 {
                                        miniStat(store.t("trOwn"), "⇄ " + Fmt.m0(st.transfersIn + st.transfersOut), p.label2)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 4)
                            }
                        }
                        .buttonStyle(PressStyle())
                        .padding(.horizontal, 18).padding(.top, 14)
                    }
                    if !transfers.isEmpty {
                        SectionHeader(store.t("transfersMonth"))
                        SurfaceGroup {
                            ForEach(transfers) { tx in
                                if tx.id != transfers.first?.id { RowDivider() }
                                Button { nav.path.append(.detail(tx.id)) } label: { TransferRow(tx: tx) }.buttonStyle(PressStyle())
                            }
                        }
                    }
                    Text(store.t("cardsFoot")).font(.alx(13)).foregroundStyle(p.label2).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(.top, 14)
                }
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .background(p.bg.ignoresSafeArea())
    }

    func miniStat(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.alx(11.5, relativeTo: .caption2)).foregroundStyle(p.label2).lineLimit(1)
            Text("\u{200E}" + value).font(.alx(15, .semibold)).foregroundStyle(color).lineLimit(1)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(p.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// One transfer: from which card to which, and how much.
struct TransferRow: View {
    @EnvironmentObject var store: Store
    @Environment(\.palette) private var p
    let tx: Transaction   // the side the money left

    var body: some View {
        let other = tx.transferWith.flatMap { id in store.data.transactions.first { $0.id == id } }
        HStack(spacing: 14) {
            Icon3D(name: "transfer", size: 40, shadow: true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(tx.walletKey.isEmpty ? store.t("trOwn") : store.walletLabel(tx.walletKey))
                    Image(systemName: "arrow.forward").font(.system(size: 11, weight: .bold)).foregroundStyle(p.label3)
                        .flipsForRightToLeftLayoutDirection(true)
                    Text(other.map { $0.walletKey.isEmpty ? "—" : store.walletLabel($0.walletKey) } ?? "—")
                }
                .font(.alx(15, .semibold)).foregroundStyle(p.label).lineLimit(1).minimumScaleFactor(0.8)
                Text(dayLabel(tx.date, store) + (tx.noTime ? "" : " · " + Fmt.time(tx.date)))
                    .font(.alx(13)).foregroundStyle(p.label2)
            }
            Spacer(minLength: 6)
            Text("\u{200E}" + Fmt.m(tx.amountHome)).font(.alx(16.5, .semibold)).monospacedDigit().foregroundStyle(p.label2)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - One card

struct CardScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var nav: Nav
    @Environment(\.palette) private var p
    let key: String
    @State private var name = ""
    @State private var limit = ""
    @State private var showAll = false
    @FocusState private var focus: Field?
    enum Field { case name, limit }

    var body: some View {
        let wallet = Ledger.wallets(store.data).first { $0.id == key }
        VStack(spacing: 0) {
            NavBar(title: store.walletLabel(key)) { BackButton() } trailing: { Color.clear.frame(width: 46, height: 46) }
            if let w = wallet { content(w) } else { Spacer() }
        }
        .background(p.bg.ignoresSafeArea())
        .onAppear {
            let meta = store.data.cards.first { $0.key == key }
            name = meta?.name ?? ""
            limit = meta?.limit.map { Fmt.m0($0).replacingOccurrences(of: ",", with: "") } ?? ""
        }
        .onDisappear(perform: save)
    }

    func save() {
        let n = name.trimmingCharacters(in: .whitespaces)
        let l = Double(limit.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "٫", with: "."))
        let meta = store.data.cards.first { $0.key == key }
        if (meta?.name ?? "") != n || meta?.limit != l { store.editCard(key) { $0.name = n; $0.limit = l } }
    }

    func content(_ w: Ledger.Wallet) -> some View {
        let m = Ledger.month(store.data)
        let st = Ledger.walletStats(store.data, w.id, from: m.start, to: m.end)
        let prev = Ledger.previousCycle(store.data, before: m.start)
        let last = Ledger.walletStats(store.data, w.id, from: prev.start, to: prev.end)
        let txs = Ledger.transactions(store.data, wallet: w.id)
        let shown = showAll ? txs : Array(txs.prefix(40))
        let days = Dictionary(grouping: shown) { Calendar.current.startOfDay(for: $0.date) }
            .map { DayGroup(id: $0.key, txs: $0.value.sorted { $0.date > $1.date }) }.sorted { $0.id > $1.id }
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                CardFace(wallet: w, caption: store.t("spentCycleS"), amount: st.spent)
                    .frame(height: 196).padding(.horizontal, 18).padding(.top, 4)

                HStack(spacing: 10) {
                    stat(store.t("lastCycleS"), Fmt.m0(last.spent), p.label)
                    if st.income > 0 { stat(store.t("inCycleS"), "+" + Fmt.m0(st.income), Tok.positive) }
                    else { stat(store.t("txCountS"), "\(st.count)", p.label, money: false) }
                }
                .padding(.horizontal, 18).padding(.top, 16)

                limitOrBalance(w, st)

                if st.transfersIn + st.transfersOut > 0 {
                    HStack(spacing: 10) {
                        stat(store.t("trOut"), "⇄ " + Fmt.m0(st.transfersOut), p.label2)
                        stat(store.t("trIn"), "⇄ " + Fmt.m0(st.transfersIn), p.label2)
                    }
                    .padding(.horizontal, 18).padding(.top, 10)
                }

                if !st.byCategory.isEmpty { categories(st) }

                SectionHeader(store.t("cardSettings"))
                SurfaceGroup {
                    HStack(spacing: 12) {
                        Text(store.t("cardName")).font(.alx(15.5)).foregroundStyle(p.label)
                        TextField("", text: $name, prompt: Text(store.t("cardNamePh")).foregroundColor(p.label3))
                            .font(.alx(15.5)).foregroundStyle(p.label).multilineTextAlignment(.trailing)
                            .focused($focus, equals: .name).submitLabel(.done).onSubmit(save)
                    }
                    .padding(.horizontal, 16).frame(minHeight: 56)
                    if !w.isAccount {
                        RowDivider()
                        ToggleRow(title: store.t("isCredit"), isOn: Binding(get: { w.credit }, set: { v in store.editCard(key) { $0.credit = v } }))
                    }
                    if w.credit {
                        RowDivider()
                        HStack(spacing: 12) {
                            Text(store.t("limitTotal")).font(.alx(15.5)).foregroundStyle(p.label)
                            TextField("", text: $limit, prompt: Text(store.t("limitPh")).foregroundColor(p.label3))
                                .font(.alx(15.5)).foregroundStyle(p.label).multilineTextAlignment(.trailing)
                                .keyboardType(.decimalPad).focused($focus, equals: .limit)
                            Text(store.t("cur")).font(.alx(14)).foregroundStyle(p.label2)
                        }
                        .padding(.horizontal, 16).frame(minHeight: 56)
                    }
                }
                .onChange(of: focus) { _, f in if f == nil { save() } }

                SectionHeader(store.t("cardTxs"))
                ForEach(days) { g in
                    Text(dayLabel(g.id, store)).font(.alx(13.5, .medium)).foregroundStyle(p.label2)
                        .padding(.horizontal, 22).padding(.top, 12).padding(.bottom, 6)
                    SurfaceGroup {
                        ForEach(g.txs) { tx in
                            if tx.id != g.txs.first?.id { RowDivider() }
                            Button { nav.path.append(.detail(tx.id)) } label: { TxRow(tx: tx) }.buttonStyle(PressStyle())
                        }
                    }
                }
                if !showAll && txs.count > shown.count {
                    Button { showAll = true } label: {
                        Text(store.t("showAll") + " (\(txs.count))").font(.alx(15, .semibold)).foregroundStyle(Tok.tintInk)
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .padding(.top, 6)
                }
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    func stat(_ title: String, _ value: String, _ color: Color, money: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.alx(12.5, relativeTo: .caption)).foregroundStyle(p.label2).lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\u{200E}" + value).font(.alx(19, .semibold)).foregroundStyle(color).monospacedDigit()
                if money { Text(store.t("cur")).font(.alx(12)).foregroundStyle(p.label2) }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(p.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// A credit card's free limit (and how much of the whole limit is used); a debit card's or account's balance.
    @ViewBuilder func limitOrBalance(_ w: Ledger.Wallet, _ st: Ledger.WalletStats) -> some View {
        if w.credit {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(store.t("limitLeft")).font(.alx(15)).foregroundStyle(p.label2)
                    Spacer()
                    if let left = w.limitLeft {
                        Text("\u{200E}" + Fmt.m(left)).font(.alx(20, .semibold)).foregroundStyle(Tok.gold).monospacedDigit()
                        Text(store.t("cur")).font(.alx(13)).foregroundStyle(p.label2)
                    } else {
                        Text("—").font(.alx(18, .semibold)).foregroundStyle(p.label2)
                    }
                }
                if let total = w.limit, total > 0, let left = w.limitLeft {
                    ProgressBar(fraction: (total - left) / total, colors: [Tok.gold, Tok.warning])
                    Text(store.t("limitUsed", ["u": Fmt.m0(max(0, total - left)), "t": Fmt.m0(total)]))
                        .font(.alx(13)).foregroundStyle(p.label2)
                } else if w.limitLeft != nil {
                    Text(store.t("limitHint")).font(.alx(13)).foregroundStyle(p.label3).fixedSize(horizontal: false, vertical: true)
                }
                if let at = w.limitAt {
                    Text(store.t("limitAt", ["d": Fmt.short(at, store.lang) + " " + Fmt.time(at)])).font(.alx(12.5)).foregroundStyle(p.label3)
                }
            }
            .padding(16)
            .background(p.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 18).padding(.top, 10)
        } else if let b = st.balance {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(store.t("acctBal")).font(.alx(15)).foregroundStyle(p.label2)
                    Spacer()
                    Text("\u{200E}" + Fmt.m(b)).font(.alx(20, .semibold)).foregroundStyle(p.label).monospacedDigit()
                    Text(store.t("cur")).font(.alx(13)).foregroundStyle(p.label2)
                }
                if !w.isAccount, !w.account.isEmpty {
                    Text(store.t("fromAcct", ["n": String(w.account.filter(\.isNumber).suffix(4))])).font(.alx(12.5)).foregroundStyle(p.label3)
                }
                if let at = st.balanceAt {
                    Text(store.t("balAt", ["d": Fmt.short(at, store.lang) + " " + Fmt.time(at)])).font(.alx(12.5)).foregroundStyle(p.label3)
                }
            }
            .padding(16)
            .background(p.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 18).padding(.top, 10)
        }
    }

    func categories(_ st: Ledger.WalletStats) -> some View {
        let rows = st.byCategory.sorted { $0.value > $1.value }.prefix(5)
        let top = rows.first?.value ?? 1
        return VStack(alignment: .leading, spacing: 0) {
            SectionHeader(store.t("cardCats"))
            SurfaceGroup {
                ForEach(Array(rows), id: \.key) { row in
                    let id = row.key, v = row.value
                    let c = store.data.category(id)
                    if id != rows.first?.key { RowDivider() }
                    HStack(spacing: 12) {
                        Icon3D(name: c.symbol, size: 32)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(c.name(store.lang)).font(.alx(15)).foregroundStyle(p.label)
                                Spacer()
                                Text("\u{200E}" + Fmt.m0(v)).font(.alx(15, .semibold)).foregroundStyle(p.label).monospacedDigit()
                            }
                            ProgressBar(fraction: v / top, height: 6, colors: [Color(hexString: c.color), Color(hexString: c.color)])
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                }
            }
        }
    }
}
