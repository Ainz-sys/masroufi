import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Trips

extension Ledger.Trip {
    static let cityAR: [String: String] = [
        "london": "لندن", "manchester": "مانشستر", "newcastle": "نيوكاسل", "gateshead": "نيوكاسل", "birmingham": "برمنغهام",
        "edinburgh": "إدنبرة", "glasgow": "غلاسكو", "liverpool": "ليفربول", "leeds": "ليدز", "oxford": "أكسفورد", "cambridge": "كامبريدج",
        "bristol": "بريستول", "heathrow": "لندن", "gatwick": "لندن", "paris": "باريس", "lyon": "ليون", "cannes": "كان",
        "madrid": "مدريد", "barcelona": "برشلونة", "malaga": "مالقا", "marbella": "ماربيا", "rome": "روما", "milan": "ميلانو",
        "milano": "ميلانو", "venice": "البندقية", "florence": "فلورنسا", "firenze": "فلورنسا", "amsterdam": "أمستردام",
        "schiphol": "أمستردام", "brussels": "بروكسل", "berlin": "برلين", "munich": "ميونخ", "frankfurt": "فرانكفورت",
        "vienna": "فيينا", "wien": "فيينا", "zurich": "زيورخ", "geneva": "جنيف", "interlaken": "إنترلاكن", "prague": "براغ",
        "budapest": "بودابست", "istanbul": "إسطنبول", "antalya": "أنطاليا", "bodrum": "بودروم", "trabzon": "طرابزون",
        "athens": "أثينا", "lisbon": "لشبونة", "porto": "بورتو", "dublin": "دبلن", "monaco": "موناكو", "dubai": "دبي",
        "abu dhabi": "أبوظبي", "riyadh": "الرياض", "jeddah": "جدة", "muscat": "مسقط", "salalah": "صلالة", "manama": "المنامة",
        "kuwait": "الكويت", "cairo": "القاهرة", "beirut": "بيروت", "amman": "عمّان", "baku": "باكو", "tbilisi": "تبليسي",
        "batumi": "باتومي", "bangkok": "بانكوك", "phuket": "بوكيت", "kuala lumpur": "كوالالمبور", "singapore": "سنغافورة",
        "bali": "بالي", "maldives": "المالديف", "tokyo": "طوكيو", "seoul": "سيول", "new york": "نيويورك", "los angeles": "لوس أنجلوس",
        "toronto": "تورونتو", "sarajevo": "سراييفو", "zanzibar": "زنجبار", "marrakech": "مراكش",
    ]
    static let country: [String: (String, String)] = [
        "GBP": ("بريطانيا", "United Kingdom"), "EUR": ("أوروبا", "Europe"), "USD": ("أمريكا", "United States"), "TRY": ("تركيا", "Türkiye"),
        "CHF": ("سويسرا", "Switzerland"), "SEK": ("السويد", "Sweden"), "NOK": ("النرويج", "Norway"), "DKK": ("الدنمارك", "Denmark"),
        "PLN": ("بولندا", "Poland"), "CZK": ("التشيك", "Czechia"), "HUF": ("المجر", "Hungary"), "RON": ("رومانيا", "Romania"),
        "ISK": ("آيسلندا", "Iceland"), "GEL": ("جورجيا", "Georgia"), "AZN": ("أذربيجان", "Azerbaijan"), "SAR": ("السعودية", "Saudi Arabia"),
        "AED": ("الإمارات", "UAE"), "KWD": ("الكويت", "Kuwait"), "BHD": ("البحرين", "Bahrain"), "OMR": ("عُمان", "Oman"),
        "JOD": ("الأردن", "Jordan"), "EGP": ("مصر", "Egypt"), "MAD": ("المغرب", "Morocco"), "INR": ("الهند", "India"),
        "PKR": ("باكستان", "Pakistan"), "THB": ("تايلند", "Thailand"), "MYR": ("ماليزيا", "Malaysia"), "IDR": ("إندونيسيا", "Indonesia"),
        "SGD": ("سنغافورة", "Singapore"), "JPY": ("اليابان", "Japan"), "CNY": ("الصين", "China"), "KRW": ("كوريا", "Korea"),
        "AUD": ("أستراليا", "Australia"), "CAD": ("كندا", "Canada"), "ZAR": ("جنوب أفريقيا", "South Africa"),
    ]

    /// "لندن" / "London", else the country of the money used ("بريطانيا"), else "رحلة برا".
    @MainActor func title(_ store: Store) -> String {
        let ar = store.lang == .ar
        if !place.isEmpty { return ar ? (Self.cityAR[place.lowercased()] ?? place) : place }
        if let c = Self.country[currency] { return ar ? c.0 : c.1 }
        return currency.isEmpty ? store.t("tripAbroad") : Currency.info(currency).name(store.lang)
    }
    @MainActor func dates(_ store: Store) -> String {
        start == end ? Fmt.short(start, store.lang) : Fmt.short(start, store.lang) + " – " + Fmt.short(end, store.lang)
    }
    var flag: String { currency.isEmpty ? "✈️" : Currency.info(currency).flag }
}

/// Spending abroad, grouped into trips by itself.
struct TripsScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var nav: Nav
    @Environment(\.palette) private var p

    var body: some View {
        let trips = Ledger.trips(store.data)
        VStack(spacing: 0) {
            NavBar(title: store.t("trips")) { BackButton() } trailing: { Color.clear.frame(width: 46, height: 46) }
            ScrollView {
                VStack(spacing: 0) {
                    if trips.isEmpty {
                        EmptyCard(icon: "plane", title: store.t("noTripsT"), text: store.t("noTripsP")).padding(.top, 8)
                    } else {
                        Text(store.t("tripsSub")).font(.alx(14)).foregroundStyle(p.label2)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(.bottom, 6)
                    }
                    ForEach(trips) { trip in
                        Button { nav.path.append(.trip(trip.id)) } label: { tripCard(trip) }
                            .buttonStyle(PressStyle())
                            .padding(.horizontal, 18).padding(.top, 12)
                    }
                }
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .background(p.bg.ignoresSafeArea())
    }

    func tripCard(_ t: Ledger.Trip) -> some View {
        HStack(spacing: 14) {
            Text(t.flag).font(.system(size: 34)).frame(width: 52, height: 52)
                .background(p.surface2, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(t.title(store)).font(.alx(17, .semibold)).foregroundStyle(p.label).lineLimit(1)
                Text(t.dates(store) + " · " + L10n.days(t.days, store.lang)).font(.alx(13.5)).foregroundStyle(p.label2).lineLimit(1)
                Text(store.t("tripTx", ["n": "\(t.txIDs.count)"])).font(.alx(12.5)).foregroundStyle(p.label3)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 2) {
                Text("\u{200E}" + Fmt.m0(t.total)).font(.alx(19, .semibold)).foregroundStyle(p.label).monospacedDigit()
                Text(store.t("cur")).font(.alx(12)).foregroundStyle(p.label2)
            }
        }
        .padding(14)
        .background(p.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct TripScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var nav: Nav
    @Environment(\.palette) private var p
    let tripID: String

    var body: some View {
        let trip = Ledger.trips(store.data).first { $0.id == tripID }
        VStack(spacing: 0) {
            NavBar(title: trip?.title(store) ?? store.t("trips")) { BackButton() } trailing: { Color.clear.frame(width: 46, height: 46) }
            if let t = trip { content(t) } else { Spacer() }
        }
        .background(p.bg.ignoresSafeArea())
    }

    func content(_ t: Ledger.Trip) -> some View {
        let ids = Set(t.txIDs)
        let txs = store.data.transactions.filter { ids.contains($0.id) }.sorted { $0.date > $1.date }
        var byCat: [String: Double] = [:]
        var byShop: [String: (String, Double, Int)] = [:]
        var byCur: [String: Double] = [:]
        for x in txs {
            byCat[x.categoryID, default: 0] += x.spentHome
            let k = x.merchantKey.isEmpty ? x.displayName : x.merchantKey
            let prev = byShop[k] ?? (x.displayName, 0, 0)
            byShop[k] = (prev.0, prev.1 + x.spentHome, prev.2 + 1)
            if x.currency != "QAR" { byCur[x.currency, default: 0] += x.amount }
        }
        let cats = byCat.sorted { $0.value > $1.value }
        let shops = byShop.values.sorted { $0.1 > $1.1 }.prefix(5)
        let days = Dictionary(grouping: txs) { Calendar.current.startOfDay(for: $0.date) }
            .map { DayGroup(id: $0.key, txs: $0.value) }.sorted { $0.id > $1.id }
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(t.flag + "  " + t.dates(store) + " · " + L10n.days(t.days, store.lang)).font(.alx(15)).foregroundStyle(p.label2)
                    BigAmount(value: t.total)
                    HStack(spacing: 8) {
                        StatusPill(kind: .ok, text: "\u{200E}" + Fmt.m0(t.total / Double(max(1, t.days))) + " " + store.t("cur") + " " + store.t("perDayS"))
                        ForEach(Array(byCur.sorted { $0.value > $1.value }.prefix(2)), id: \.key) { cur in
                            Text("\u{200E}" + Currency.format(cur.value, cur.key)).font(.alx(13, .semibold)).foregroundStyle(Tok.gold)
                                .padding(.horizontal, 10).frame(minHeight: 30)
                                .background(Tok.gold.opacity(0.14), in: Capsule())
                        }
                    }
                    .padding(.top, 6)
                }
                .padding(.horizontal, 18).padding(.top, 4)

                SectionHeader(store.t("tripCats"))
                SurfaceGroup {
                    ForEach(cats, id: \.key) { row in
                        let id = row.key, v = row.value
                        let c = store.data.category(id)
                        if id != cats.first?.key { RowDivider() }
                        HStack(spacing: 12) {
                            Icon3D(name: c.symbol, size: 32)
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(c.name(store.lang)).font(.alx(15)).foregroundStyle(p.label)
                                    Spacer()
                                    Text("\u{200E}" + Fmt.m0(v)).font(.alx(15, .semibold)).foregroundStyle(p.label).monospacedDigit()
                                }
                                ProgressBar(fraction: v / max(1, cats.first?.value ?? 1), height: 6,
                                            colors: [Color(hexString: c.color), Color(hexString: c.color)])
                            }
                        }
                        .padding(.horizontal, 16).padding(.vertical, 10)
                    }
                }

                if shops.count > 1 {
                    SectionHeader(store.t("tripTop"))
                    SurfaceGroup {
                        ForEach(Array(shops.enumerated()), id: \.offset) { item in
                            let i = item.offset, s = item.element
                            if i > 0 { RowDivider() }
                            HStack {
                                Text(s.0.isEmpty ? "—" : s.0).font(.alx(15)).foregroundStyle(p.label).lineLimit(1)
                                Text("×\(s.2)").font(.alx(12.5)).foregroundStyle(p.label3)
                                Spacer()
                                Text("\u{200E}" + Fmt.m0(s.1)).font(.alx(15, .semibold)).foregroundStyle(p.label).monospacedDigit()
                            }
                            .padding(.horizontal, 16).frame(minHeight: 50)
                        }
                    }
                }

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
            }
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
    }
}

// MARK: - Duplicates

struct DupePair: Identifiable { let a: Transaction; let b: Transaction; var id: String { a.id + "|" + b.id } }

struct DupesScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var nav: Nav
    @Environment(\.palette) private var p
    @State private var confirmAll = false

    var body: some View {
        let pairs = Ledger.duplicatePairs(store.data).map { DupePair(a: $0.0, b: $0.1) }
        VStack(spacing: 0) {
            NavBar(title: store.t("dupes")) { BackButton() } trailing: { Color.clear.frame(width: 46, height: 46) }
            ScrollView {
                VStack(spacing: 0) {
                    if pairs.isEmpty {
                        EmptyCard(icon: "check", title: store.t("dupesNone"), text: store.t("dupesNoneP")).padding(.top, 8)
                    } else {
                        Text(store.t("dupesP")).font(.alx(14)).foregroundStyle(p.label2).fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22)
                        if pairs.count > 1 {
                            SmallButton(title: store.t("dupeAll", ["n": "\(pairs.count)"])) { confirmAll = true }
                                .padding(.top, 12)
                                .confirmationDialog(store.t("dupeAllQ", ["n": "\(pairs.count)"]), isPresented: $confirmAll, titleVisibility: .visible) {
                                    Button(store.t("dupeAll", ["n": "\(pairs.count)"]), role: .destructive) {
                                        store.deleteMany(Set(pairs.map { $0.b.id }))
                                        nav.show(store.t("dupesDone", ["n": "\(pairs.count)"]))
                                    }
                                    Button(store.t("cancel"), role: .cancel) {}
                                }
                        }
                    }
                    ForEach(pairs) { pair in
                        let a = pair.a, b = pair.b
                        VStack(spacing: 0) {
                            Button { nav.path.append(.detail(a.id)) } label: { TxRow(tx: a) }.buttonStyle(PressStyle())
                            RowDivider()
                            Button { nav.path.append(.detail(b.id)) } label: { TxRow(tx: b).opacity(0.75) }.buttonStyle(PressStyle())
                            RowDivider()
                            HStack(spacing: 8) {
                                SmallButton(title: store.t("dupeDel")) {
                                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                                    store.deleteTx(b.id)
                                }
                                SmallButton(title: store.t("dupeKeep"), ghost: true) { store.keepDupe(a, b) }
                                Spacer(minLength: 0)
                            }
                            .padding(12)
                        }
                        .background(p.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .padding(.horizontal, 18).padding(.top, 14)
                    }
                }
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .background(p.bg.ignoresSafeArea())
    }
}

// MARK: - Backup

struct BackupFile: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { f in SentTransferredFile(f.url) }
    }
}

struct BackupScreen: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var nav: Nav
    @Environment(\.palette) private var p
    @State private var entries: [Backup.Entry] = []
    @State private var picking = false
    @State private var pickingFolder = false   // which kind the one file picker is open for
    @State private var pending: AppData? = nil
    @State private var confirmRestore = false
    @State private var working = false

    var body: some View {
        VStack(spacing: 0) {
            NavBar(title: store.t("backup")) { BackButton() } trailing: { Color.clear.frame(width: 46, height: 46) }
            ScrollView {
                VStack(spacing: 0) {
                    HStack(spacing: 14) {
                        Icon3D(name: "shield", size: 54, shadow: true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.t("backupLast")).font(.alx(14)).foregroundStyle(p.label2)
                            Text(store.data.lastBackup.map { dayLabel($0, store) + " · " + Fmt.time($0) } ?? store.t("backupNever"))
                                .font(.alx(19, .semibold)).foregroundStyle(p.label)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 18).padding(.top, 4)

                    SurfaceGroup {
                        SettingRow(icon: "calendar", title: store.t("backupAuto"), chevron: false) {
                            Toggle("", isOn: Binding(get: { store.data.autoBackup }, set: { v in store.update { $0.autoBackup = v } }))
                                .labelsHidden().tint(Tok.tint)
                        }
                        RowDivider()
                        Button {
                            working = true
                            let r = store.backupNow()
                            working = false
                            refresh()
                            nav.show(store.t(!r.saved ? "backupFail" : r.folder ? "backupDone" : "backupFolderBad"))
                        } label: {
                            SettingRow(icon: "cloud", title: store.t("backupNow"), chevron: false) {
                                if working { ProgressView().tint(Tok.tintInk) }
                            }
                        }
                        .buttonStyle(PressStyle())
                        RowDivider()
                        SettingRow(icon: "export", title: store.t("backupWhere"), chevron: false) {
                            Text(store.t("backupPhone")).font(.alx(13)).lineLimit(2).multilineTextAlignment(.trailing)
                        }
                        RowDivider()
                        Button { pickingFolder = true; picking = true } label: {
                            SettingRow(icon: "key", title: store.t("backupFolder")) {
                                Text(store.data.backupFolderName ?? store.t("backupPick")).lineLimit(1)
                                    .foregroundStyle(store.data.backupFolderName == nil ? Tok.tintInk : p.label2)
                            }
                        }
                        .buttonStyle(PressStyle())
                        if store.data.backupFolderName != nil {
                            RowDivider()
                            Button { _ = store.setBackupFolder(nil) } label: {
                                Text(store.t("backupFolderOff")).font(.alx(15)).foregroundStyle(p.label2)
                                    .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading).padding(.horizontal, 16)
                            }
                        }
                    }
                    .padding(.top, 16)
                    Text(store.t("backupFoot")).font(.alx(13)).foregroundStyle(p.label2).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(.top, 8)

                    SectionHeader(title: store.t("backupList")) {
                        Button { pickingFolder = false; picking = true } label: {
                            Text(store.t("restoreFile")).font(.alx(14, .medium)).foregroundStyle(Tok.tintInk).frame(minHeight: 44)
                        }
                    }
                    if entries.isEmpty {
                        EmptyCard(icon: "cloud", title: store.t("backupNever"), text: store.t("backupFoot"))
                    } else {
                        SurfaceGroup {
                            ForEach(entries) { e in
                                if e.id != entries.first?.id { RowDivider() }
                                entryRow(e)
                            }
                        }
                    }
                }
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .background(p.bg.ignoresSafeArea())
        .onAppear {
            refresh()
            if let url = nav.backupURL { nav.backupURL = nil; open(url) }
        }
        // one picker for both (two on one screen don't both open): a folder for backups, or a backup file to restore
        .fileImporter(isPresented: $picking, allowedContentTypes: pickingFolder ? [.folder] : [.json]) { r in
            guard case .success(let url) = r else { return }
            if pickingFolder {
                let ok = store.setBackupFolder(url)
                nav.show(ok ? store.t("backupFolderOK", ["f": url.lastPathComponent]) : store.t("backupFolderBad"))
            } else {
                open(url)
            }
        }
        .confirmationDialog(store.t("restoreQ"), isPresented: $confirmRestore, titleVisibility: .visible) {
            Button(store.t("restore"), role: .destructive) {
                guard let d = pending else { return }
                store.restore(d)
                pending = nil
                refresh()
                nav.show(store.t("restored", ["n": "\(store.data.transactions.count)"]))
            }
            Button(store.t("cancel"), role: .cancel) { pending = nil }
        } message: { Text(store.t("restoreMsg")) }
    }

    func refresh() { entries = Backup.list() }

    func open(_ url: URL) {
        guard let d = Backup.read(url) else { nav.show(store.t("restoreBad")); return }
        pending = d
        confirmRestore = true
    }

    func entryRow(_ e: Backup.Entry) -> some View {
        let note = e.note == "before-restore" ? store.t("backupBefore") : e.note == "before-delete" ? store.t("backupBeforeWipe") : ""
        let count = Backup.count(e).map { store.t("backupTx", ["n": "\($0)"]) } ?? ""
        return Menu {
            Button { open(e.url) } label: { Label(store.t("restore"), systemImage: "arrow.counterclockwise") }
            ShareLink(item: BackupFile(url: e.url), preview: SharePreview(e.url.lastPathComponent)) {
                Label(store.t("backupShare"), systemImage: "square.and.arrow.up")
            }
            Button(role: .destructive) { try? FileManager.default.removeItem(at: e.url); refresh() } label: {
                Label(store.t("backupDelete"), systemImage: "trash")
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "doc.zipper").font(.system(size: 20)).foregroundStyle(Tok.gold).frame(width: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(dayLabel(e.date, store) + " · " + Fmt.time(e.date)).font(.alx(15.5, .medium)).foregroundStyle(p.label)
                    Text([count, ByteCountFormatter.string(fromByteCount: Int64(e.size), countStyle: .file), note].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.alx(12.5)).foregroundStyle(p.label2).lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "ellipsis.circle").font(.system(size: 18)).foregroundStyle(p.label3)
            }
            .padding(.horizontal, 16).frame(minHeight: 60)
            .contentShape(Rectangle())
        }
    }
}
