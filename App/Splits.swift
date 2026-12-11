import SwiftUI
import UIKit

/// Trips and outings with friends (قطّة): everyone's spending, and who owes whom.
struct SplitsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var nav: Nav
    @Environment(\.palette) private var p

    var body: some View {
        let splits = store.data.splits
        if splits.isEmpty {
            EmptyCard(icon: "luggage", title: store.t("splitEmptyT"), text: store.t("splitEmptyP"), actions: AnyView(
                SmallButton(title: store.t("newSplit")) { nav.sheet = .split(nil) }))
        } else {
            ForEach(splits) { s in
                Button { nav.path.append(.split(s.id)) } label: { SplitCard(split: s) }
                    .buttonStyle(PressStyle())
                    .padding(.bottom, 10)
            }
            HStack {
                SmallButton(title: "+ " + store.t("newSplit"), ghost: true) { nav.sheet = .split(nil) }
                Spacer()
            }
            .padding(.horizontal, 18)
        }
        Text(store.t("splitNote")).font(.alx(12.5)).foregroundStyle(p.label3).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 22).padding(.top, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Trip name, people, total, my share, and what's mine net.
struct SplitCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.palette) private var p
    let split: Split

    static let colors: [Color] = [Color(hex: 0xE4457A), Color(hex: 0x6DB7FF), Color(hex: 0xF7BC5C), Color(hex: 0x5DD3A0), Color(hex: 0xB39DFF), Color(hex: 0xFF7B7B)]

    var body: some View {
        let net = split.balances[Split.me] ?? 0
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Icon3D(name: split.icon, size: 46, shadow: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(split.name).font(.alx(19, .bold)).foregroundStyle(p.label).lineLimit(1)
                    Text(store.t("splitMeta", ["p": "\(split.members.count)", "n": "\(split.expenses.count)"])).font(.alx(13)).foregroundStyle(p.label2)
                }
                Spacer(minLength: 6)
                Avatars(members: split.members, lang: store.lang)
            }
            HStack(alignment: .bottom) {
                figure(store.t("totalL"), split.total, p.label)
                Spacer()
                figure(store.t("yourShare"), split.myShare, p.label)
                Spacer()
                figure(store.t(net >= 0 ? "owedToYou" : "youOwe"), abs(net), net >= -0.009 ? Tok.positive : Tok.danger)
            }
            if split.settled {
                Label(store.t("settledL"), systemImage: "checkmark.seal.fill").font(.alx(13, .semibold)).foregroundStyle(Tok.positive)
            }
        }
        .padding(16)
        .background(LinearGradient(colors: [Color(hex: 0x113A36), Color(hex: 0x1A1A24)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Tok.positive.opacity(0.25), lineWidth: 1))
        .padding(.horizontal, 18)
    }

    func figure(_ title: String, _ v: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.alx(12.5)).foregroundStyle(p.label2)
            Text("\u{200E}" + Fmt.m0(v)).font(.alx(22, .bold)).monospacedDigit().foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

struct Avatars: View {
    @Environment(\.palette) private var p
    let members: [SplitMember]
    let lang: Lang
    var body: some View {
        HStack(spacing: -10) {
            ForEach(Array(members.prefix(5).enumerated()), id: \.element.id) { i, m in
                Text(String((m.id == Split.me ? L10n.t("you", lang) : m.name).prefix(1)))
                    .font(.alx(14, .bold)).foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(SplitCard.colors[i % SplitCard.colors.count]))
                    .overlay(Circle().strokeBorder(p.bg, lineWidth: 2))
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}

// MARK: - One trip

struct SplitScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var nav: Nav
    @Environment(\.palette) private var p
    let splitID: String

    var body: some View {
        if let s = store.data.splits.first(where: { $0.id == splitID }) {
            content(s)
        } else {
            VStack { NavBar(title: "") { BackButton() } trailing: { EmptyView() }; Spacer() }.background(p.bg.ignoresSafeArea())
        }
    }

    func content(_ s: Split) -> some View {
        let lang = store.lang
        let transfers = s.transfers
        let mine = transfers.filter { $0.from == Split.me || $0.to == Split.me }
        let others = transfers.filter { $0.from != Split.me && $0.to != Split.me }
        return VStack(spacing: 0) {
            NavBar(title: s.name) { BackButton() } trailing: {
                RoundButton(systemImage: "pencil", label: store.t("edit")) { nav.sheet = .split(s.id) }
            }
            ScrollView {
                VStack(spacing: 0) {
                    SplitCard(split: s).padding(.top, 4)
                    if !transfers.isEmpty {
                        SectionHeader(store.t("whoOwes"))
                        SurfaceGroup {
                            ForEach(Array((mine + others).enumerated()), id: \.offset) { i, t in
                                if i > 0 { RowDivider() }
                                transferRow(t, s, lang)
                            }
                        }
                        ShareLink(item: settleText(s, transfers)) {
                            Text(store.t("settleShare")).font(.alx(17, .semibold)).foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 54)
                                .background(Capsule().fill(Tok.tint))
                        }
                        .padding(.horizontal, 18).padding(.top, 14)
                        TextAction(title: store.t(s.settled ? "reopen" : "markSettled"), color: p.label2, weight: .medium) {
                            var c = s; c.settled.toggle(); store.saveSplit(c)
                        }
                        .padding(.top, 4)
                    }
                    SectionHeader(title: store.t("expensesT")) {
                        Button { nav.sheet = .splitExpense(s.id, nil) } label: {
                            Text("+ " + store.t("addExpense")).font(.alx(14, .medium)).foregroundStyle(Tok.tintInk).frame(minHeight: 44)
                        }
                    }
                    if s.expenses.isEmpty {
                        Text(store.t("splitNoExp")).font(.alx(14)).foregroundStyle(p.label2).padding(.horizontal, 22)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        let list = s.expenses.sorted { $0.date > $1.date }
                        SurfaceGroup {
                            ForEach(list) { e in
                                if e.id != list.first?.id { RowDivider() }
                                Button { nav.sheet = .splitExpense(s.id, e.id) } label: {
                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(e.title).font(.alx(16, .semibold)).foregroundStyle(p.label).lineLimit(1)
                                            Text(store.t("paidBy", ["n": s.name(of: e.paidBy, lang: lang)]) + " · " + Fmt.short(e.date, lang))
                                                .font(.alx(13)).foregroundStyle(p.label2).lineLimit(1)
                                        }
                                        Spacer()
                                        Text("\u{200E}" + Fmt.m(e.amount)).font(.alx(16.5, .semibold)).monospacedDigit().foregroundStyle(p.label)
                                    }
                                    .padding(.horizontal, 16).frame(minHeight: 62).contentShape(Rectangle())
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                    }
                }
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .background(p.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    func transferRow(_ t: Split.Transfer, _ s: Split, _ lang: Lang) -> some View {
        let other = t.from == Split.me ? t.to : t.from
        let owesMe = t.to == Split.me
        let involvesMe = t.from == Split.me || t.to == Split.me
        let idx = s.members.firstIndex { $0.id == other } ?? 0
        let text: String = involvesMe ? store.t(owesMe ? "owesYou" : "youOweHim")
            : store.t("owesTo", ["n": s.name(of: t.to, lang: lang)])
        return HStack(spacing: 12) {
            Text(String(s.name(of: other, lang: lang).prefix(1))).font(.alx(17, .bold)).foregroundStyle(.white)
                .frame(width: 42, height: 42).background(Circle().fill(SplitCard.colors[idx % SplitCard.colors.count]))
            VStack(alignment: .leading, spacing: 2) {
                Text(involvesMe ? s.name(of: other, lang: lang) : s.name(of: t.from, lang: lang)).font(.alx(16.5, .semibold)).foregroundStyle(p.label)
                Text(text).font(.alx(13)).foregroundStyle(p.label2)
            }
            Spacer()
            Text("\u{200E}" + Fmt.m0(t.amount)).font(.alx(18, .bold)).monospacedDigit()
                .foregroundStyle(involvesMe ? (owesMe ? Tok.positive : Tok.danger) : p.label)
        }
        .padding(.horizontal, 16).frame(minHeight: 64)
    }

    /// The message to send in the group: who pays whom.
    func settleText(_ s: Split, _ transfers: [Split.Transfer]) -> String {
        let lang = store.lang
        var lines = [store.t("settleHead", ["s": s.name, "t": Fmt.m0(s.total)])]
        for t in transfers {
            lines.append("• " + store.t("settleLine", ["a": s.name(of: t.from, lang: lang), "b": s.name(of: t.to, lang: lang), "n": Fmt.m0(t.amount)]))
        }
        lines.append(store.t("settleFoot"))
        return lines.joined(separator: "\n")
    }
}

// MARK: - New / edit trip

struct SplitSheet: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var nav: Nav
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let splitID: String?
    @State private var name = ""
    @State private var icon = "luggage"
    @State private var autoIcon = true
    @State private var members: [SplitMember] = []
    @State private var newMember = ""
    @State private var confirmDelete = false

    var existing: Split? { splitID.flatMap { id in store.data.splits.first { $0.id == id } } }
    var valid: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && members.count >= 1 }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                NavBar(title: store.t(existing == nil ? "newSplit" : "editSplit")) {
                    TextAction(title: store.t("cancel"), color: p.label2, weight: .medium) { dismiss() }
                } trailing: { TextAction(title: store.t("save")) { save() }.disabled(!valid).opacity(valid ? 1 : 0.4) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Icon3D(name: icon, size: 64, shadow: true).frame(maxWidth: .infinity).padding(.top, 6)
                        FieldBox(label: store.t("name")) {
                            TextField("", text: $name, prompt: Text(store.t("splitNamePh")).foregroundColor(p.label3)).font(.alx(16)).foregroundStyle(p.label)
                                .onChange(of: name) { _, v in
                                    guard autoIcon, let s = Category.suggestIcon(for: v) else { return }
                                    icon = s
                                }
                        }
                        SectionHeader(store.t("people"), strong: false)
                        SurfaceGroup {
                            HStack {
                                Text(store.t("you")).font(.alx(16, .semibold)).foregroundStyle(p.label)
                                Spacer()
                            }
                            .padding(.horizontal, 16).frame(minHeight: 50)
                            ForEach(members) { m in
                                RowDivider()
                                HStack {
                                    Text(m.name).font(.alx(16)).foregroundStyle(p.label)
                                    Spacer()
                                    Button { members.removeAll { $0.id == m.id } } label: {
                                        Image(systemName: "minus.circle.fill").font(.system(size: 20)).foregroundStyle(Tok.danger)
                                    }
                                    .accessibilityLabel(store.t("deleteIt"))
                                }
                                .padding(.horizontal, 16).frame(minHeight: 50)
                            }
                            RowDivider()
                            HStack(spacing: 10) {
                                TextField("", text: $newMember, prompt: Text(store.t("addPersonPh")).foregroundColor(p.label3))
                                    .font(.alx(16)).foregroundStyle(p.label).submitLabel(.done).onSubmit(addMember)
                                Button(action: addMember) {
                                    Image(systemName: "plus.circle.fill").font(.system(size: 22)).foregroundStyle(Tok.tint)
                                }
                                .disabled(newMember.trimmingCharacters(in: .whitespaces).isEmpty)
                                .accessibilityLabel(store.t("add"))
                            }
                            .padding(.horizontal, 16).frame(minHeight: 54)
                        }
                        if let e = existing {
                            SurfaceGroup {
                                Button {
                                    if confirmDelete { store.deleteSplit(e.id); nav.path.removeAll { if case .split(let id) = $0 { return id == e.id }; return false }; dismiss() }
                                    else { withAnimation { confirmDelete = true } }
                                } label: {
                                    Text(confirmDelete ? store.t("delQ") : store.t("deleteIt")).font(.alx(16)).foregroundStyle(Tok.danger).frame(maxWidth: .infinity, minHeight: 56)
                                }
                            }
                            .padding(.top, 22)
                        }
                    }
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
                BottomBar { PrimaryButton(title: store.t("save"), enabled: valid) { save() } }
            }
            .background(p.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                guard let s = existing else { return }
                autoIcon = false
                name = s.name; icon = s.icon
                members = s.members.filter { $0.id != Split.me }
            }
        }
    }

    func addMember() {
        let n = newMember.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        members.append(SplitMember(name: n))
        newMember = ""
    }

    func save() {
        addMember()
        guard valid else { return }
        var s = existing ?? Split(name: "", members: [])
        s.name = name.trimmingCharacters(in: .whitespaces)
        s.icon = icon
        s.members = [SplitMember(id: Split.me, name: store.t("you"))] + members
        let ids = Set(s.members.map(\.id))
        for i in s.expenses.indices {   // people removed from the trip leave its expenses
            s.expenses[i].among = s.expenses[i].among.filter { ids.contains($0) }
            if !ids.contains(s.expenses[i].paidBy) { s.expenses[i].paidBy = Split.me }
        }
        store.saveSplit(s)
        nav.show(store.t("saved"))
        dismiss()
    }
}

// MARK: - Expense in a trip

struct SplitExpenseSheet: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var nav: Nav
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let splitID: String
    let expenseID: String?
    @State private var title = ""
    @State private var amountText = ""
    @State private var paidBy = Split.me
    @State private var among: Set<String> = []
    @State private var loaded = false

    var split: Split? { store.data.splits.first { $0.id == splitID } }
    var existing: SplitExpense? { expenseID.flatMap { id in split?.expenses.first { $0.id == id } } }
    var amount: Double? { Double(SMSParser.normalize(amountText).replacingOccurrences(of: ",", with: "")) }
    var valid: Bool { !title.trimmingCharacters(in: .whitespaces).isEmpty && (amount ?? 0) > 0 && !among.isEmpty }

    var body: some View {
        let s = split
        let lang = store.lang
        NavigationStack {
            VStack(spacing: 0) {
                NavBar(title: store.t(existing == nil ? "addExpense" : "expenseT")) {
                    TextAction(title: store.t("cancel"), color: p.label2, weight: .medium) { dismiss() }
                } trailing: { TextAction(title: store.t("save")) { save() }.disabled(!valid).opacity(valid ? 1 : 0.4) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        FieldBox(label: store.t("whatFor")) {
                            TextField("", text: $title, prompt: Text(store.t("whatForPh")).foregroundColor(p.label3)).font(.alx(16)).foregroundStyle(p.label)
                        }
                        FieldBox(label: store.t("amount")) {
                            TextField("", text: $amountText, prompt: Text("0").foregroundColor(p.label3))
                                .font(.alx(22, .semibold)).monospacedDigit().foregroundStyle(p.label).keyboardType(.decimalPad)
                        }
                        if let s {
                            Text(store.t("whoPaid")).font(.alx(13)).foregroundStyle(p.label2).padding(.horizontal, 22).padding(.top, 16).padding(.bottom, 6)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(s.members) { m in
                                        Chip(title: s.name(of: m.id, lang: lang), selected: paidBy == m.id) { paidBy = m.id }
                                    }
                                }
                                .padding(.horizontal, 18)
                            }
                            Text(store.t("splitAmong")).font(.alx(13)).foregroundStyle(p.label2).padding(.horizontal, 22).padding(.top, 16).padding(.bottom, 6)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(s.members) { m in
                                        Chip(title: s.name(of: m.id, lang: lang), selected: among.contains(m.id)) {
                                            if among.contains(m.id) { among.remove(m.id) } else { among.insert(m.id) }
                                        }
                                    }
                                }
                                .padding(.horizontal, 18)
                            }
                            if let a = amount, a > 0, !among.isEmpty {
                                Text(store.t("eachPays", ["n": Fmt.m(a / Double(among.count))])).font(.alx(14, .semibold)).foregroundStyle(Tok.positive)
                                    .padding(.horizontal, 22).padding(.top, 12)
                            }
                        }
                        if let e = existing {
                            SurfaceGroup {
                                Button { store.deleteSplitExpense(e.id, in: splitID); dismiss() } label: {
                                    Text(store.t("deleteIt")).font(.alx(16)).foregroundStyle(Tok.danger).frame(maxWidth: .infinity, minHeight: 56)
                                }
                            }
                            .padding(.top, 22)
                        }
                    }
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
                BottomBar { PrimaryButton(title: store.t("save"), enabled: valid) { save() } }
            }
            .background(p.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                guard !loaded, let s = split else { return }
                loaded = true
                among = Set(s.members.map(\.id))
                if let e = existing {
                    title = e.title; paidBy = e.paidBy; among = Set(e.among)
                    amountText = String(format: "%.2f", e.amount).replacingOccurrences(of: ".00", with: "")
                }
            }
        }
        .presentationDetents([.large])
    }

    func save() {
        guard valid, let a = amount else { return }
        var e = existing ?? SplitExpense(title: "", amount: 0, paidBy: Split.me, among: [])
        e.title = title.trimmingCharacters(in: .whitespaces)
        e.amount = a; e.paidBy = paidBy
        e.among = (split?.members.map(\.id) ?? []).filter { among.contains($0) }
        store.saveSplitExpense(e, in: splitID)
        nav.show(store.t("saved"))
        dismiss()
    }
}
