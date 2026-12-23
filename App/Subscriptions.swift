import SwiftUI
import UIKit

/// Fixed monthly charges found in your transactions: a calendar of when they come, what's next, price rises.
struct SubscriptionsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var nav: Nav
    @Environment(\.palette) private var p

    var body: some View {
        let subs = Ledger.recurring(store.data)
        let active = subs.filter { !$0.stopped }
        let stopped = subs.filter(\.stopped)
        let monthly = active.reduce(0) { $0 + $1.monthly }
        if subs.isEmpty {
            EmptyCard(icon: "subscription", title: store.t("subsEmptyT"), text: store.t("subsEmptyP"))
        } else {
            summary(monthly, active)
            SectionHeader(title: store.t("upcoming")) {
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    store.update { $0.settings.remindRenewals.toggle() }
                    Task { await store.scheduleReminders() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: store.data.settings.remindRenewals ? "checkmark" : "bell.slash").font(.system(size: 11, weight: .bold))
                        Text(store.t("remindDay")).font(.alx(13.5, .medium))
                    }
                    .foregroundStyle(store.data.settings.remindRenewals ? Tok.tintInk : p.label3)
                    .frame(minHeight: 44)
                }
                .accessibilityAddTraits(store.data.settings.remindRenewals ? .isSelected : [])
            }
            SurfaceGroup {
                ForEach(active) { s in
                    if s.id != active.first?.id { RowDivider() }
                    row(s)
                }
            }
            if !stopped.isEmpty {
                SectionHeader(store.t("stoppedT"))
                SurfaceGroup {
                    ForEach(stopped) { s in
                        if s.id != stopped.first?.id { RowDivider() }
                        row(s)
                    }
                }
            }
            Text(store.t("subsHint")).font(.alx(12.5)).foregroundStyle(p.label3).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 22).padding(.top, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    func summary(_ monthly: Double, _ active: [Recurring]) -> some View {
        let m = Ledger.month(store.data)
        let cal = Calendar.current
        let due = Ledger.dueDays(active, start: m.start, end: m.end)
        let today = cal.startOfDay(for: Date())
        var days: [Date] = []
        var day = cal.startOfDay(for: m.start)
        while day < m.end { days.append(day); day = cal.date(byAdding: .day, value: 1, to: day) ?? m.end }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.t("fixedMonthly")).font(.alx(13.5)).foregroundStyle(p.label2)
                    BigAmount(value: monthly, size: 34)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(store.t("perYear")).font(.alx(13.5)).foregroundStyle(p.label2)
                    Text("\u{200E}" + Fmt.m0(monthly * 12)).font(.alx(20, .bold)).monospacedDigit().foregroundStyle(Tok.gold)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(days, id: \.self) { d in
                    let items = due[d] ?? []
                    VStack(spacing: 1) {
                        Text("\(cal.component(.day, from: d))").font(.alx(11, .medium)).foregroundStyle(d < today ? p.label3 : p.label2)
                        if let first = items.first {
                            Icon3D(name: first.icon, size: 18)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(items.isEmpty ? p.surface2.opacity(0.6) : Tok.tint.opacity(0.22)))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(d == today ? Tok.tintInk : Color.clear, lineWidth: 1.5))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(Fmt.day(d, store.lang) + (items.isEmpty ? "" : " · " + items.map(\.name).joined(separator: "، "))))
                }
            }
            .environment(\.layoutDirection, store.lang == .ar ? .rightToLeft : .leftToRight)
        }
        .padding(16)
        .background(p.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .padding(.horizontal, 18)
    }

    func dueText(_ s: Recurring) -> String {
        if s.stopped {
            let n = Calendar.current.dateComponents([.day], from: s.lastDate, to: Date()).day ?? 0
            return store.t("lastCharge", ["n": L10n.days(n, store.lang)])
        }
        let cal = Calendar.current
        let n = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: s.next)).day ?? 0
        switch n {
        case ...0: return store.t("today")
        case 1: return store.t("tomorrow")
        case 2...10: return store.t("inDays", ["n": L10n.days(n, store.lang)])
        default: return Fmt.short(s.next, store.lang)
        }
    }

    func row(_ s: Recurring) -> some View {
        Menu {
            Button { nav.txFilter = s.categoryID; nav.tab = .txs } label: { Label(store.t("showTxs"), systemImage: "list.bullet") }
            Button(role: .destructive) { store.ignoreSub(s.id); nav.show(store.t("saved")) } label: {
                Label(store.t(s.stopped ? "cancelledIt" : "notSub"), systemImage: "xmark.circle")
            }
        } label: {
            HStack(spacing: 14) {
                Icon3D(name: s.icon, size: 40, shadow: true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(s.name).font(.alx(16.5, .semibold)).foregroundStyle(p.label).lineLimit(1)
                    HStack(spacing: 6) {
                        Text(dueText(s)).font(.alx(13.5)).foregroundStyle(p.label2).lineLimit(1)
                        if s.increased {
                            badge("▲ " + store.t("upFrom", ["p": Fmt.m0(s.previous ?? 0)]), Tok.warning)
                        } else if s.variable {
                            badge(store.t("variable"), Color(hex: 0x6DB7FF))
                        } else if s.stopped {
                            badge(store.t("stoppedQ"), Tok.danger)
                        }
                    }
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\u{200E}" + (s.variable ? "≈ " + Fmt.m0(s.average) : Fmt.m(s.amount))).font(.alx(17, .semibold)).monospacedDigit()
                        .foregroundStyle(s.stopped ? p.label3 : p.label)
                    Text(store.t("cur")).font(.alx(12)).foregroundStyle(p.label3)
                }
            }
            .padding(.horizontal, 16).frame(minHeight: 70)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    func badge(_ text: String, _ color: Color) -> some View {
        Text(text).font(.alx(11, .semibold, relativeTo: .caption2)).foregroundStyle(color)
            .padding(.horizontal, 7).frame(height: 20)
            .background(Capsule().fill(color.opacity(0.15)))
            .fixedSize()
    }
}
