import SwiftUI
import UIKit
import UniformTypeIdentifiers
import WidgetKit
import PhotosUI

/// Import a Masroufi CSV or a bank statement (PDF, Excel, CSV): preview, skip what's already there, then add.
struct ImportSheet: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var nav: Nav
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss

    enum Stage { case start, reading, password, preview, failed }
    @State private var stage: Stage = .start
    @State private var picking = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var files: [(Data, String)] = []
    @State private var fileName = ""
    @State private var password = ""
    @State private var wrongPassword = false
    @State private var result: ImportResult? = nil
    @State private var failure = ""
    @State private var readingNow = 0          // which of several files is being read

    static var types: [UTType] {
        var t: [UTType] = [.pdf, .commaSeparatedText, .tabSeparatedText, .plainText, .spreadsheet, .image]
        if let x = UTType(filenameExtension: "xlsx") { t.append(x) }
        return t
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                NavBar(title: store.t("importT")) {
                    TextAction(title: store.t("cancel"), color: p.label2, weight: .medium) { dismiss() }
                } trailing: { Color.clear.frame(width: 44, height: 44) }
                switch stage {
                case .start: start
                case .reading: reading
                case .password: passwordView
                case .preview: if let r = result { preview(r) }
                case .failed: failed
                }
            }
            .background(p.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .fileImporter(isPresented: $picking, allowedContentTypes: Self.types, allowsMultipleSelection: true) { res in
                guard case .success(let urls) = res, !urls.isEmpty else { return }
                load(urls)
            }
            .onAppear {
                if let url = nav.importURL { nav.importURL = nil; load([url]) }
                if Demo.screen == "import-pdf" { fileName = "QNB_Statement_Dec2026.pdf"; files = [(Demo.statementPDF(), fileName)]; parse() }
                if Demo.screen == "import-csv" { fileName = "masroufi.csv"; files = [(Data(Demo.ownCSV(store.data).utf8), fileName)]; parse() }
                if Demo.screen == "import-test" {
                    fileName = "fixtures"; stage = .reading
                    Task { let r = await Demo.runImportTest(); result = r; stage = r == nil ? .failed : .preview }
                }
            }
        }
    }

    // MARK: stages

    var start: some View {
        ScrollView {
            VStack(spacing: 14) {
                Icon3D(name: "bank", size: 84, shadow: true).padding(.top, 24)
                Text(store.t("importHead")).font(.alx(20, .bold)).foregroundStyle(p.label).multilineTextAlignment(.center)
                VStack(alignment: .leading, spacing: 12) {
                    bullet("doc.richtext", store.t("importStmt"))
                    bullet("message", store.t("importSMS"))
                    bullet("tablecells", store.t("importCSV"))
                    bullet("checkmark.shield", store.t("importSafe"))
                    bullet("lock", store.t("importPrivate"))
                }
                .padding(16)
                .background(p.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.horizontal, 18)
                Text(store.t("importHow")).font(.alx(13)).foregroundStyle(p.label3).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 28)
                PrimaryButton(title: store.t("chooseFile"), systemImage: "folder") { picking = true }
                    .padding(.horizontal, 18).padding(.top, 8)
                PhotosPicker(selection: $photos, maxSelectionCount: 40, matching: .images) {
                    Label(store.t("fromPhotos"), systemImage: "photo.on.rectangle")
                        .font(.alx(16, .semibold)).foregroundStyle(p.label)
                        .frame(maxWidth: .infinity).frame(height: 52)
                        .background(p.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding(.horizontal, 18)
                .onChange(of: photos) { _, items in
                    guard !items.isEmpty else { return }
                    loadPhotos(items)
                }
            }
            .padding(.bottom, 30)
        }
    }

    func bullet(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(Tok.tintInk).frame(width: 24)
            Text(text).font(.alx(14.5)).foregroundStyle(p.label).fixedSize(horizontal: false, vertical: true)
        }
    }

    var reading: some View {
        VStack(spacing: 14) {
            Spacer()
            ProgressView().controlSize(.large).tint(Tok.tintInk)
            Text(files.count > 1 && readingNow > 0 ? store.t("importReadingN", ["i": "\(readingNow)", "n": "\(files.count)"]) : store.t("importReading", ["f": fileName]))
                .font(.alx(15)).foregroundStyle(p.label2).multilineTextAlignment(.center).padding(.horizontal, 30)
                .contentTransition(.numericText())
            Spacer()
        }
    }

    var passwordView: some View {
        VStack(spacing: 14) {
            Icon3D(name: "lock", size: 70, shadow: true).padding(.top, 30)
            Text(store.t("pdfLocked")).font(.alx(17, .semibold)).foregroundStyle(p.label)
            Text(store.t("pdfLockedP")).font(.alx(14)).foregroundStyle(p.label2).multilineTextAlignment(.center).padding(.horizontal, 30)
            SecureField("", text: $password, prompt: Text(store.t("password")).foregroundColor(p.label3))
                .font(.alx(17)).foregroundStyle(p.label).textContentType(.password).submitLabel(.go).onSubmit(parse)
                .padding(.horizontal, 16).frame(height: 52)
                .background(p.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.horizontal, 18)
            if wrongPassword { Text(store.t("wrongPassword")).font(.alx(13.5)).foregroundStyle(Tok.danger) }
            PrimaryButton(title: store.t("open"), enabled: !password.isEmpty) { parse() }.padding(.horizontal, 18)
            Spacer()
        }
    }

    var failed: some View {
        VStack(spacing: 14) {
            Icon3D(name: "other", size: 70, shadow: true).padding(.top, 30)
            Text(store.t("importFailT")).font(.alx(17, .semibold)).foregroundStyle(p.label)
            Text(failure).font(.alx(14)).foregroundStyle(p.label2).multilineTextAlignment(.center).padding(.horizontal, 30)
                .fixedSize(horizontal: false, vertical: true)
            PrimaryButton(title: store.t("chooseFile"), systemImage: "folder") { picking = true }.padding(.horizontal, 18)
            Spacer()
        }
    }

    func preview(_ r: ImportResult) -> some View {
        let lang = store.lang
        let newRows = r.newRows
        let spend = newRows.filter { $0.kind == .debit }.reduce(0) { $0 + $1.amountHome }
        let dates = r.rows.map(\.date)
        return VStack(spacing: 0) {
            ScrollView {
                LazyVStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            Icon3D(name: r.kind == .ownExport ? "export" : r.kind == .messages ? "sms" : "bank", size: 40, shadow: true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.kind == .ownExport ? store.t("ownFile")
                                     : r.kind == .messages ? (r.bank.isEmpty ? store.t("smsFile") : store.t("smsOf", ["b": r.bank]))
                                     : (r.bank.isEmpty ? store.t("stmtFile") : store.t("stmtOf", ["b": r.bank])))
                                    .font(.alx(17, .bold)).foregroundStyle(p.label)
                                if let a = dates.min(), let b = dates.max() {
                                    Text(Fmt.short(a, lang) + " – " + Fmt.short(b, lang) + " " + String(Calendar.current.component(.year, from: b)))
                                        .font(.alx(13)).foregroundStyle(p.label2)
                                }
                            }
                        }
                        HStack(spacing: 8) {
                            pill(store.t("newN", ["n": "\(newRows.count)"]), Tok.positive)
                            if r.duplicates > 0 { pill(store.t("dupN", ["n": "\(r.duplicates)"]), p.label2) }
                        }
                        if spend > 0 {
                            Text(store.t("newSpend", ["a": Fmt.m(spend)])).font(.alx(13.5)).foregroundStyle(p.label2)
                        }
                        if r.checkable > 0 {
                            let all = r.checked == r.checkable
                            Label(all ? store.t("balanceAll", ["n": "\(r.checked)"]) : store.t("balanceSome", ["n": "\(r.checkable - r.checked)"]),
                                  systemImage: all ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                                .font(.alx(13.5, .semibold)).foregroundStyle(all ? Tok.positive : Tok.warning)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if r.rows.contains(where: { $0.dateGuess && !$0.duplicate }) {
                            Label(store.t("guessWarn"), systemImage: "calendar.badge.exclamationmark").font(.alx(13)).foregroundStyle(Tok.warning)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if r.scanned && r.kind != .messages {
                            Label(store.t("scannedWarn"), systemImage: "camera.viewfinder").font(.alx(13)).foregroundStyle(Tok.warning)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text(store.t("tapToSkip")).font(.alx(12.5)).foregroundStyle(p.label3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(p.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 12)

                    ForEach(r.rows) { row in
                        Button { toggle(row.id) } label: { rowView(row) }
                            .buttonStyle(PressStyle())
                        RowDivider().padding(.horizontal, 18)
                    }
                }
                .padding(.bottom, 20)
            }
            BottomBar {
                PrimaryButton(title: newRows.isEmpty ? store.t("nothingNew") : store.t("addN2", ["n": "\(newRows.count)"]), enabled: !newRows.isEmpty) {
                    let n = store.importRows(r)
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    nav.show(store.t("imported", ["n": "\(n)"]))
                    dismiss()
                }
            }
        }
    }

    func pill(_ t: String, _ c: Color) -> some View {
        Text(t).font(.alx(13, .semibold)).foregroundStyle(c)
            .padding(.horizontal, 12).frame(height: 28)
            .background(Capsule().fill(c.opacity(0.15)))
    }

    func rowView(_ row: ImportRow) -> some View {
        let lang = store.lang
        let on = row.include
        let name = row.title ?? (row.merchant.isEmpty ? row.raw : row.merchant)
        return HStack(spacing: 12) {
            Image(systemName: on ? "checkmark.circle.fill" : (row.duplicate ? "equal.circle" : "circle"))
                .font(.system(size: 22)).foregroundStyle(on ? Tok.tint : p.label3)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.alx(15.5, .semibold)).foregroundStyle(on ? p.label : p.label3).lineLimit(1)
                HStack(spacing: 6) {
                    Text((row.dateGuess ? "؟ " : "") + Fmt.day(row.date, lang) + (row.hasTime ? " · " + Fmt.time(row.date) : ""))
                        .font(.alx(12.5)).foregroundStyle(row.dateGuess && !row.duplicate ? Tok.warning : p.label2).lineLimit(1)
                    if row.duplicate {
                        Text(store.t("alreadyIn")).font(.alx(11, .semibold)).foregroundStyle(p.label2)
                            .padding(.horizontal, 7).frame(height: 20).background(Capsule().fill(p.surface2)).fixedSize()
                    } else if row.balanceOK == false {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(Tok.warning)
                    }
                }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 0) {
                Text("\u{200E}" + (row.kind == .credit ? "+" : "") + Fmt.m(row.amountHome)).font(.alx(16, .semibold)).monospacedDigit()
                    .foregroundStyle(!on ? p.label3 : (row.kind == .credit ? Tok.positive : p.label))
                if row.currency != "QAR" {
                    Text(Currency.format(row.amount, row.currency)).font(.alx(11.5)).foregroundStyle(Tok.gold)
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    // MARK: actions

    func toggle(_ id: String) {
        guard var r = result, let i = r.rows.firstIndex(where: { $0.id == id }) else { return }   // even one we thought was already in
        UISelectionFeedbackGenerator().selectionChanged()
        r.rows[i].include.toggle()
        result = r
    }

    func load(_ urls: [URL]) {
        var got: [(Data, String)] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            // a bank statement is a few MB at most; a huge file would only run the phone out of memory
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size <= Importer.maxFile else { continue }
            if let data = try? Data(contentsOf: url), data.count <= Importer.maxFile { got.append((data, url.lastPathComponent)) }
        }
        fileName = urls.count == 1 ? urls[0].lastPathComponent : store.t("nFiles", ["n": "\(urls.count)"])
        guard !got.isEmpty else {
            failure = store.t("importCantOpen"); stage = .failed; return
        }
        files = got
        password = ""
        wrongPassword = false
        parse()
    }

    /// Screenshots of the statement from Photos, read in the order they were picked.
    func loadPhotos(_ items: [PhotosPickerItem]) {
        stage = .reading
        fileName = items.count == 1 ? store.t("aScreenshot") : store.t("nFiles", ["n": "\(items.count)"])
        Task {
            var got: [(Data, String)] = []
            for (i, item) in items.enumerated() {
                if let data = try? await item.loadTransferable(type: Data.self), data.count <= Importer.maxFile { got.append((data, "screenshot-\(i + 1).png")) }
            }
            photos = []
            guard !got.isEmpty else { failure = store.t("importCantOpen"); stage = .failed; return }
            files = got
            password = ""
            parse()
        }
    }

    func parse() {
        guard !files.isEmpty else { return }
        let triedPassword = stage == .password
        stage = .reading
        let snapshot = store.data
        let batch = files
        let pw = password.isEmpty ? nil : password
        Task {
            do {
                readingNow = 0
                let r = try await Importer.readMany(batch, password: pw, existing: snapshot) { i in readingNow = i }
                result = r
                stage = .preview
            } catch ImportFailure.locked {
                wrongPassword = triedPassword
                stage = .password
            } catch ImportFailure.noTable {
                failure = store.t("importNoTable"); stage = .failed
            } catch {
                failure = store.t("importCantOpen"); stage = .failed
            }
        }
    }
}

extension Store {
    /// Adds the chosen lines. Existing transactions are never changed or removed.
    func importRows(_ result: ImportResult) -> Int {
        var n = 0
        update { d in
            for row in result.rows where row.include {
                var cat = row.categoryID
                if cat == nil, let name = row.categoryName, !name.isEmpty {
                    if let c = d.categories.first(where: { $0.nameAR == name || $0.nameEN == name }) { cat = c.id } else {
                        let c = Category(id: "c" + String(UUID().uuidString.prefix(8)), nameAR: name, nameEN: name,
                                         symbol: Category.suggestIcon(for: name) ?? "other", color: "#A19DA8")
                        d.categories.append(c)
                        cat = c.id
                    }
                }
                let key = SMSParser.merchantKey(row.merchant)
                var category = cat ?? (row.kind == .credit ? "income" : (d.merchantMap[key] ?? SMSParser.categorize(merchant: row.merchant, context: row.raw)))
                if !d.categories.contains(where: { $0.id == category }) { category = "other" }
                let date = row.hasTime ? row.date : (Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: row.date) ?? row.date)
                var tx = Transaction(date: date, noTime: !row.hasTime, amount: row.amount, currency: row.currency, amountHome: row.amountHome,
                                     kind: row.kind, merchant: row.merchant, merchantKey: key, categoryID: category, card: row.card,
                                     account: row.account, balance: row.balance, bank: row.bank, raw: row.raw, source: row.source,
                                     excluded: row.excluded, note: row.note, title: row.title)
                if let id = row.keepID, !d.transactions.contains(where: { $0.id == id }) { tx.id = id }
                d.transactions.append(tx)
                n += 1
                if tx.kind == .credit && result.kind != .ownExport {
                    Ledger.linkRefund(&d, credit: d.transactions.count - 1, keyword: SMSParser.isRefundText(row.raw))
                }
            }
            if result.kind != .ownExport { Ledger.linkTransfers(&d) }
        }
        WidgetCenter.shared.reloadAllTimelines()
        return n
    }
}
