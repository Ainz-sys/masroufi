import SwiftUI
import UIKit

/// Saving for things you want, the round-up jar, and challenges with a fines jar.
struct GoalsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var nav: Nav
    @Environment(\.palette) private var p

    static let ringColors: [Color] = [Color(hex: 0x5DD3A0), Color(hex: 0xB39DFF), Color(hex: 0x6DB7FF), Color(hex: 0xF7BC5C), Color(hex: 0xFF7B7B)]

    var body: some View {
        let goals = store.data.goals
        if goals.isEmpty {
            EmptyCard(icon: "gift", title: store.t("goalsEmptyT"), text: store.t("goalsEmptyP"), actions: AnyView(
                SmallButton(title: store.t("newGoal")) { nav.sheet = .goal(nil) }))
        } else {
            SurfaceGroup {
                ForEach(Array(goals.enumerated()), id: \.element.id) { i, g in
                    if i > 0 { RowDivider() }
                    Button { nav.sheet = .goal(g.id) } label: { goalRow(g, color: Self.ringColors[i % Self.ringColors.count]) }
                        .buttonStyle(PressStyle())
                }
                RowDivider()
                Button { nav.sheet = .goal(nil) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "plus").font(.system(size: 15, weight: .semibold))
                        Text(store.t("newGoal")).font(.alx(15.5, .medium))
                        Spacer()
                    }
                    .foregroundStyle(Tok.tintInk)
                    .padding(.horizontal, 16).frame(minHeight: 54).contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
            }
        }
        roundUpCard
        SectionHeader(title: store.t("challenges")) {
            Button { nav.sheet = .challenge } label: {
                Text(store.t("newChallenge")).font(.alx(14, .medium)).foregroundStyle(Tok.tintInk).frame(minHeight: 44)
            }
        }
        if store.data.challenges.isEmpty {
            Text(store.t("challengesHint")).font(.alx(14)).foregroundStyle(p.label2).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(p.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.horizontal, 18)
        }
        ForEach(store.data.challenges) { c in challengeCard(c) }
    }

    func goalRow(_ g: Goal, color: Color) -> some View {
        var sub: [String] = []
        if let dl = g.deadline { sub.append(Fmt.monthYear(dl, store.lang)) }
        if g.done { sub.append(store.t("goalDone")) } else if let n = g.monthlyNeeded() { sub.append(store.t("saveMonthly", ["n": Fmt.m0(n)])) }
        return HStack(spacing: 14) {
            ZStack {
                Circle().stroke(p.track, lineWidth: 5)
                Circle().trim(from: 0, to: g.fraction).stroke(color, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                Icon3D(name: g.icon, size: 30)
            }
            .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(g.name).font(.alx(17, .semibold)).foregroundStyle(p.label).lineLimit(1)
                if !sub.isEmpty { Text(sub.joined(separator: " · ")).font(.alx(13)).foregroundStyle(g.done ? Tok.positive : p.label2).lineLimit(1).minimumScaleFactor(0.8) }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 1) {
                Text("\u{200E}" + Fmt.m0(g.saved)).font(.alx(17, .bold)).monospacedDigit().foregroundStyle(p.label)
                Text(store.t("of") + " " + Fmt.m0(g.target)).font(.alx(12.5)).foregroundStyle(p.label3)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .frame(minHeight: 76)
        .contentShape(Rectangle())
    }

    /// Every purchase rounded up to the next 5 riyals: the change adds up, and you move it to a goal.
    var roundUpCard: some View {
        let step = store.data.settings.roundStep
        let r = Ledger.roundUp(store.data, step: step)
        let moved = store.data.roundupMoved[Ledger.cycleKey(store.data)] ?? 0
        let available = max(0, ((r.total - moved) * 100).rounded() / 100)
        let goals = store.data.goals.filter { !$0.done }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Icon3D(name: "coin", size: 44, shadow: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.t("roundUpT")).font(.alx(17, .bold)).foregroundStyle(p.label)
                    Menu {
                        ForEach([1.0, 5.0, 10.0], id: \.self) { v in
                            Button { store.update { $0.settings.roundStep = v } } label: {
                                if v == step { Label(store.t("roundTo", ["n": Fmt.m0(v)]), systemImage: "checkmark") } else { Text(store.t("roundTo", ["n": Fmt.m0(v)])) }
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text(store.t("roundUpP", ["n": Fmt.m0(step)])).font(.alx(13)).foregroundStyle(p.label2)
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(p.label3)
                        }
                    }
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\u{200E}" + Fmt.m(available)).font(.alx(24, .bold)).monospacedDigit().foregroundStyle(Tok.gold)
                    Text(store.t("thisMonthShort")).font(.alx(12)).foregroundStyle(p.label3)
                }
            }
            if available > 0 && !goals.isEmpty {
                Menu {
                    ForEach(goals) { g in
                        Button(g.name) {
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                            store.moveRoundUp(to: g.id, available)
                            nav.show(store.t("movedTo", ["g": g.name]))
                        }
                    }
                } label: {
                    Text(store.t("moveToGoal")).font(.alx(15, .semibold)).foregroundStyle(p.label)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                }
            } else if moved > 0 {
                Text(store.t("movedThisMonth", ["n": Fmt.m(moved)])).font(.alx(13)).foregroundStyle(Tok.positive)
            }
            Text(store.t("roundUpNote")).font(.alx(12)).foregroundStyle(p.label3).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background(LinearGradient(colors: [Color(hex: 0x3A2A12), Color(hex: 0x24160F)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Tok.gold.opacity(0.3), lineWidth: 1))
        .padding(.horizontal, 18)
        .padding(.top, 14)
    }

    func challengeTitle(_ c: Challenge) -> String {
        let cat = store.data.category(c.categoryID).name(store.lang)
        return c.days == 7 ? store.t("weekWithout", ["c": cat]) : store.t("daysWithout", ["n": "\(c.days)", "c": cat])
    }

    func challengeCard(_ c: Challenge) -> some View {
        let days = Ledger.challengeDays(store.data, c)
        let clean = days.filter { $0.state == 1 }.count
        let slips = days.filter { $0.state == 2 }.count
        let over = days.allSatisfy { $0.state != 0 }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(challengeTitle(c)).font(.alx(16.5, .bold)).foregroundStyle(p.label).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 6)
                Text(over ? (slips == 0 ? store.t("challengeWon") : store.t("challengeOver")) : store.t("nOfDays", ["i": "\(clean)", "n": "\(c.days)"]))
                    .font(.alx(12.5, .semibold)).foregroundStyle(over && slips == 0 ? Tok.positive : Tok.tintInk)
                    .padding(.horizontal, 10).frame(height: 26)
                    .background(Capsule().fill((over && slips == 0 ? Tok.positive : Tok.tint).opacity(0.16)))
            }
            HStack(spacing: 5) {
                ForEach(days, id: \.date) { day in
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(day.state == 1 ? Tok.tint : day.state == 2 ? Tok.danger.opacity(0.25) : p.surface2)
                        if day.state == 1 { Image(systemName: "flame.fill").font(.system(size: 14)).foregroundStyle(Color(hex: 0xFFD27A)) }
                        if day.state == 2 { Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Tok.danger) }
                    }
                    .frame(maxWidth: .infinity).frame(height: 36)
                }
            }
            .environment(\.layoutDirection, store.lang == .ar ? .rightToLeft : .leftToRight)
            if c.fine > 0 {
                HStack(alignment: .top, spacing: 10) {
                    Icon3D(name: "fine", size: 28)
                    Text(store.t("finesLine", ["f": Fmt.m0(c.fine), "t": Fmt.m0(Double(slips) * c.fine)])).font(.alx(13)).foregroundStyle(p.label2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .background(p.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contextMenu {
            Button(role: .destructive) { store.deleteChallenge(c.id) } label: { Label(store.t("deleteIt"), systemImage: "trash") }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 10)
    }
}

// MARK: - Goal editor

struct GoalSheet: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var nav: Nav
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    let goalID: String?
    @State private var name = ""
    @State private var icon = "gift"
    @State private var autoIcon = true
    @State private var targetText = ""
    @State private var addText = ""
    @State private var hasDeadline = true
    @State private var deadline = Calendar.current.date(byAdding: .month, value: 6, to: Date()) ?? Date()
    @State private var confirmDelete = false

    var existing: Goal? { goalID.flatMap { id in store.data.goals.first { $0.id == id } } }
    func num(_ s: String) -> Double? { Double(SMSParser.normalize(s).replacingOccurrences(of: ",", with: "")) }
    var valid: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && (num(targetText) ?? 0) > 0 }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                NavBar(title: store.t(existing == nil ? "newGoal" : "goalT")) {
                    TextAction(title: store.t("cancel"), color: p.label2, weight: .medium) { dismiss() }
                } trailing: { TextAction(title: store.t("save")) { save() }.disabled(!valid).opacity(valid ? 1 : 0.4) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Icon3D(name: icon, size: 64, shadow: true).frame(maxWidth: .infinity).padding(.top, 6)
                        if let g = existing {
                            ProgressBar(fraction: g.fraction).padding(.horizontal, 18).padding(.top, 14)
                            Text("\u{200E}" + Fmt.m0(g.saved) + " / " + Fmt.m0(g.target) + " " + store.t("cur"))
                                .font(.alx(14)).foregroundStyle(p.label2).padding(.horizontal, 18).padding(.top, 6)
                            FieldBox(label: store.t("addToGoal")) {
                                HStack {
                                    TextField("", text: $addText, prompt: Text("0").foregroundColor(p.label3))
                                        .font(.alx(20, .semibold)).monospacedDigit().foregroundStyle(p.label).keyboardType(.decimalPad)
                                    SmallButton(title: "+ " + store.t("add")) {
                                        guard let a = num(addText), a > 0 else { return }
                                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                                        store.addToGoal(g.id, a); addText = ""
                                    }
                                }
                            }
                        }
                        FieldBox(label: store.t("name")) {
                            TextField("", text: $name, prompt: Text(store.t("goalNamePh")).foregroundColor(p.label3)).font(.alx(16)).foregroundStyle(p.label)
                                .onChange(of: name) { _, v in
                                    guard autoIcon, let s = Category.suggestIcon(for: v) else { return }
                                    icon = s
                                }
                        }
                        FieldBox(label: store.t("goalTarget")) {
                            TextField("", text: $targetText, prompt: Text("0").foregroundColor(p.label3))
                                .font(.alx(22, .semibold)).monospacedDigit().foregroundStyle(p.label).keyboardType(.decimalPad)
                        }
                        SurfaceGroup { ToggleRow(title: store.t("hasDeadline"), isOn: $hasDeadline) }.padding(.top, 14)
                        if hasDeadline {
                            FieldBox(label: store.t("deadline")) {
                                DatePicker("", selection: $deadline, in: Date()..., displayedComponents: .date).labelsHidden().tint(Tok.tint)
                            }
                            if let t = num(targetText), t > 0 {
                                let months = max(1, Calendar.current.dateComponents([.month], from: Date(), to: deadline).month ?? 0)
                                Text(store.t("saveMonthly", ["n": Fmt.m0(max(0, t - (existing?.saved ?? 0)) / Double(months))]))
                                    .font(.alx(14, .semibold)).foregroundStyle(Tok.positive).padding(.horizontal, 22).padding(.top, 8)
                            }
                        }
                        if let e = existing {
                            SurfaceGroup {
                                Button {
                                    if confirmDelete { store.deleteGoal(e.id); dismiss() } else { withAnimation { confirmDelete = true } }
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
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(store.t("done")) { hideKeyboard() }.font(.alx(16, .semibold))
                }
            }
            .onAppear {
                guard let g = existing else { return }
                autoIcon = false
                name = g.name; icon = g.icon
                targetText = Fmt.m0(g.target).replacingOccurrences(of: ",", with: "")
                hasDeadline = g.deadline != nil
                if let dl = g.deadline { deadline = dl }
            }
        }
    }

    func save() {
        guard valid, let t = num(targetText) else { return }
        var g = existing ?? Goal(name: "", target: 0)
        g.name = name.trimmingCharacters(in: .whitespaces)
        g.icon = icon; g.target = t
        g.deadline = hasDeadline ? deadline : nil
        store.saveGoal(g)
        nav.show(store.t("saved"))
        dismiss()
    }
}

// MARK: - New challenge

struct ChallengeSheet: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var nav: Nav
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var categoryID = "food"
    @State private var days = 7
    @State private var fineText = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                NavBar(title: store.t("newChallenge")) {
                    TextAction(title: store.t("cancel"), color: p.label2, weight: .medium) { dismiss() }
                } trailing: { TextAction(title: store.t("start")) { save() } }
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(store.t("challengeWhat")).font(.alx(13)).foregroundStyle(p.label2).padding(.horizontal, 22).padding(.top, 8).padding(.bottom, 6)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                            ForEach(store.data.categories.filter { $0.id != "income" && !$0.isFixed }) { c in
                                Button { categoryID = c.id } label: {
                                    VStack(spacing: 4) {
                                        Icon3D(name: c.symbol, size: 32)
                                        Text(c.name(store.lang)).font(.alx(12.5, .medium)).foregroundStyle(p.label).lineLimit(1).minimumScaleFactor(0.7)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 74)
                                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(categoryID == c.id ? p.tintContainer : p.surface))
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(categoryID == c.id ? Tok.tint : Color.clear, lineWidth: 2))
                                }
                                .buttonStyle(PressStyle())
                                .accessibilityAddTraits(categoryID == c.id ? .isSelected : [])
                            }
                        }
                        .padding(.horizontal, 18)
                        Text(store.t("challengeDays")).font(.alx(13)).foregroundStyle(p.label2).padding(.horizontal, 22).padding(.top, 18).padding(.bottom, 6)
                        PillSegments(titles: ["3", "7", "14", "30"].map { $0 + " " + store.t("daysShort") },
                                     selection: Binding(get: { [3, 7, 14, 30].firstIndex(of: days) ?? 1 }, set: { days = [3, 7, 14, 30][$0] }))
                        FieldBox(label: store.t("fineLabel")) {
                            TextField("", text: $fineText, prompt: Text("0").foregroundColor(p.label3))
                                .font(.alx(20, .semibold)).monospacedDigit().foregroundStyle(p.label).keyboardType(.decimalPad)
                        }
                        Text(store.t("fineHint")).font(.alx(12.5)).foregroundStyle(p.label3).padding(.horizontal, 22).padding(.top, 6)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.bottom, 24)
                }
                BottomBar { PrimaryButton(title: store.t("start")) { save() } }
            }
            .background(p.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    func save() {
        let fine = Double(SMSParser.normalize(fineText).replacingOccurrences(of: ",", with: "")) ?? 0
        store.saveChallenge(Challenge(categoryID: categoryID, days: days, start: Calendar.current.startOfDay(for: Date()), fine: max(0, fine)))
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        nav.show(store.t("challengeStarted"))
        dismiss()
    }
}
