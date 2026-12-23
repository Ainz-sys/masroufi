import SwiftUI
import UIKit

/// Last month as a short story: what you spent, your days and places, and a card to share without the numbers.
struct MonthReviewView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0
    @State private var shareImage: Image? = nil

    var body: some View {
        let lang = store.lang
        ZStack {
            LinearGradient(colors: [Color(hex: 0xE4457A), Color(hex: 0x6E1640), Color(hex: 0x4A1F7A)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            if let r = Ledger.review(store.data) {
                let month = Fmt.monthName(r.start.addingTimeInterval(15 * 86400), lang)
                VStack(spacing: 0) {
                    HStack(spacing: 5) {
                        ForEach(0..<3, id: \.self) { i in
                            Capsule().fill(Color.white.opacity(i <= page ? 0.95 : 0.3)).frame(height: 4)
                        }
                    }
                    .padding(.horizontal, 18).padding(.top, 8)
                    HStack {
                        Text(store.t("reviewOf", ["m": month])).font(.alx(18, .semibold)).foregroundStyle(.white)
                        Spacer()
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white).frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(store.t("done"))
                    }
                    .padding(.horizontal, 14)
                    TabView(selection: $page) {
                        totalPage(r, month).tag(0)
                        cardsPage(r).tag(1)
                        categoriesPage(r, month).tag(2)
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                }
                .onAppear {
                    store.update { $0.reviewSeen = Ledger.key(r.start) }
                    shareImage = renderShare(r, month)
                    if Demo.screen == "story2" { page = 1 } else if Demo.screen == "story3" { page = 2 }
                }
            } else {
                VStack(spacing: 12) {
                    Text(store.t("needHistory")).font(.alx(17)).foregroundStyle(.white).multilineTextAlignment(.center)
                    PrimaryButton(title: store.t("back")) { dismiss() }.padding(.horizontal, 40)
                }
            }
        }
        .environment(\.colorScheme, .dark)
    }

    func change(_ r: Ledger.MonthReview) -> Int? {
        guard let prev = r.previous, prev > 0 else { return nil }
        return Int(((r.spent - prev) / prev * 100).rounded())
    }

    func totalPage(_ r: Ledger.MonthReview, _ month: String) -> some View {
        let prevMonth = Fmt.monthName(r.start.addingTimeInterval(-15 * 86400), store.lang)
        return VStack(alignment: .leading, spacing: 10) {
            Spacer()
            Text(store.t("inMonthYouSpent", ["m": month])).font(.alx(22)).foregroundStyle(.white.opacity(0.85))
            Text("\u{200E}" + Fmt.m0(r.spent)).font(.alx(76, .bold)).monospacedDigit().foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.5)
            Text(store.t("qatariRiyal")).font(.alx(20)).foregroundStyle(.white.opacity(0.8))
            if let c = change(r), c != 0 {
                Text(store.t(c < 0 ? "lessThanM" : "moreThanM", ["m": prevMonth, "p": "\(abs(c))"]) + (c < 0 ? " 🎉" : ""))
                    .font(.alx(17, .semibold)).foregroundStyle(c < 0 ? Color(hex: 0xA8F0CF) : Color(hex: 0xFFD59A))
                    .padding(.horizontal, 16).frame(minHeight: 40)
                    .background(Capsule().fill(Color.black.opacity(0.22)))
                    .padding(.top, 8)
            }
            Text(store.t("txCountR", ["n": "\(r.count)"])).font(.alx(15)).foregroundStyle(.white.opacity(0.75)).padding(.top, 6)
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 26)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    func cardsPage(_ r: Ledger.MonthReview) -> some View {
        let lang = store.lang
        return VStack(spacing: 12) {
            Spacer()
            HStack(spacing: 12) {
                if let top = r.topDay {
                    tile("calendar", store.t("priciestDay"), Fmt.weekdayDay(top.date, lang), "\u{200E}" + Fmt.m0(top.amount) + " " + store.t("cur"))
                }
                if let f = r.favorite {
                    tile(f.icon, store.t("favMerchant"), f.name, store.t("visits", ["n": "\(f.visits)"]))
                }
            }
            HStack(spacing: 12) {
                tile("delivery", store.t("noDeliveryRun"), L10n.days(r.longestNoDelivery, lang), r.longestNoDelivery >= 5 ? store.t("record") + " 🏆" : "")
                if r.saved > 0 {
                    tile("coin", store.t("savedGoals"), "\u{200E}" + Fmt.m0(r.saved), store.t("cur"))
                } else if let c = r.topCategories.first {
                    tile(store.data.category(c.id).symbol, store.t("topCat"), store.data.category(c.id).name(lang), "\u{200E}" + Fmt.m0(c.amount))
                }
            }
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 18)
    }

    func tile(_ icon: String, _ title: String, _ value: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Icon3D(name: icon, size: 40, shadow: true)
            Text(title).font(.alx(13.5)).foregroundStyle(.white.opacity(0.8)).lineLimit(1).minimumScaleFactor(0.8)
            Text(value).font(.alx(22, .bold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
            Text(sub).font(.alx(13)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    func categoriesPage(_ r: Ledger.MonthReview, _ month: String) -> some View {
        let lang = store.lang
        return VStack(alignment: .leading, spacing: 14) {
            Spacer()
            Text(store.t("whereItWent")).font(.alx(26, .bold)).foregroundStyle(.white)
            ForEach(r.topCategories) { c in
                let cat = store.data.category(c.id)
                let share = r.spent > 0 ? c.amount / r.spent : 0
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Icon3D(name: cat.symbol, size: 30)
                        Text(cat.name(lang)).font(.alx(17, .semibold)).foregroundStyle(.white)
                        Spacer()
                        Text("\u{200E}\(Int((share * 100).rounded()))" + (lang == .ar ? "٪" : "%")).font(.alx(17, .bold)).foregroundStyle(.white)
                    }
                    GeometryReader { g in
                        Capsule().fill(Color.white.opacity(0.18))
                            .overlay(alignment: .leading) { Capsule().fill(Color.white).frame(width: max(8, g.size.width * share)) }
                    }
                    .frame(height: 8)
                }
            }
            Spacer()
            if let img = shareImage {
                ShareLink(item: img, preview: SharePreview(store.t("reviewOf", ["m": month]), image: img)) {
                    Text(store.t("shareReview")).font(.alx(18, .semibold)).foregroundStyle(Color(hex: 0x2A0F3A))
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(Capsule().fill(Color.white))
                }
            }
            Spacer()
        }
        .padding(.horizontal, 24)
    }

    /// A picture to share: changes and favourites, never the amounts.
    @MainActor func renderShare(_ r: Ledger.MonthReview, _ month: String) -> Image? {
        let lang = store.lang
        let card = VStack(alignment: .leading, spacing: 14) {
            Text(store.t("reviewOf", ["m": month])).font(.alx(26, .bold)).foregroundStyle(.white)
            if let c = change(r), c != 0 {
                Text(store.t(c < 0 ? "spentLessP" : "spentMoreP", ["p": "\(abs(c))"])).font(.alx(20, .semibold))
                    .foregroundStyle(c < 0 ? Color(hex: 0xA8F0CF) : Color(hex: 0xFFD59A))
            }
            if let f = r.favorite { Text(store.t("favMerchant") + ": " + f.name).font(.alx(17)).foregroundStyle(.white) }
            if let c = r.topCategories.first, r.spent > 0 {
                Text(store.t("topCat") + ": " + store.data.category(c.id).name(lang) + " \u{200E}\(Int((c.amount / r.spent * 100).rounded()))" + (lang == .ar ? "٪" : "%"))
                    .font(.alx(17)).foregroundStyle(.white)
            }
            if r.longestNoDelivery > 0 { Text(store.t("noDeliveryRun") + ": " + L10n.days(r.longestNoDelivery, lang)).font(.alx(17)).foregroundStyle(.white) }
            Spacer()
            Text(store.t("appName")).font(.alx(15, .semibold)).foregroundStyle(.white.opacity(0.7))
        }
        .padding(28)
        .frame(width: 360, height: 450, alignment: .topLeading)
        .background(LinearGradient(colors: [Color(hex: 0xE4457A), Color(hex: 0x4A1F7A)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .environment(\.layoutDirection, lang == .ar ? .rightToLeft : .leftToRight)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        guard let ui = renderer.uiImage else { return nil }
        return Image(uiImage: ui)
    }
}

extension Fmt {
    /// "الجمعة 17"
    static func weekdayDay(_ d: Date, _ lang: Lang) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: lang == .ar ? "ar_QA@numbers=latn" : "en_GB")
        f.dateFormat = "EEEE d"
        return f.string(from: d)
    }
}
