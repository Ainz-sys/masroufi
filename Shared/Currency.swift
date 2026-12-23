import Foundation

/// Currencies you meet when travelling, with live exchange rates to the Qatari riyal.
enum Currency {
    struct Info: Identifiable, Hashable {
        let code: String
        let symbol: String
        let ar: String
        let en: String
        let flag: String
        var id: String { code }
        func name(_ lang: Lang) -> String { lang == .ar ? ar : en }
    }

    static let all: [Info] = [
        Info(code: "QAR", symbol: "ر.ق", ar: "ريال قطري", en: "Qatari riyal", flag: "🇶🇦"),
        Info(code: "EUR", symbol: "€", ar: "يورو", en: "Euro", flag: "🇪🇺"),
        Info(code: "GBP", symbol: "£", ar: "جنيه إسترليني", en: "British pound", flag: "🇬🇧"),
        Info(code: "USD", symbol: "$", ar: "دولار أمريكي", en: "US dollar", flag: "🇺🇸"),
        Info(code: "CHF", symbol: "CHF", ar: "فرنك سويسري", en: "Swiss franc", flag: "🇨🇭"),
        Info(code: "TRY", symbol: "₺", ar: "ليرة تركية", en: "Turkish lira", flag: "🇹🇷"),
        Info(code: "SEK", symbol: "SEK", ar: "كرونة سويدية", en: "Swedish krona", flag: "🇸🇪"),
        Info(code: "NOK", symbol: "NOK", ar: "كرونة نرويجية", en: "Norwegian krone", flag: "🇳🇴"),
        Info(code: "DKK", symbol: "DKK", ar: "كرونة دنماركية", en: "Danish krone", flag: "🇩🇰"),
        Info(code: "PLN", symbol: "zł", ar: "زلوتي بولندي", en: "Polish złoty", flag: "🇵🇱"),
        Info(code: "CZK", symbol: "Kč", ar: "كرونة تشيكية", en: "Czech koruna", flag: "🇨🇿"),
        Info(code: "HUF", symbol: "Ft", ar: "فورنت مجري", en: "Hungarian forint", flag: "🇭🇺"),
        Info(code: "RON", symbol: "lei", ar: "ليو روماني", en: "Romanian leu", flag: "🇷🇴"),
        Info(code: "ISK", symbol: "ISK", ar: "كرونة آيسلندية", en: "Icelandic króna", flag: "🇮🇸"),
        Info(code: "GEL", symbol: "₾", ar: "لاري جورجي", en: "Georgian lari", flag: "🇬🇪"),
        Info(code: "AZN", symbol: "₼", ar: "مانات أذربيجاني", en: "Azerbaijani manat", flag: "🇦🇿"),
        Info(code: "SAR", symbol: "ر.س", ar: "ريال سعودي", en: "Saudi riyal", flag: "🇸🇦"),
        Info(code: "AED", symbol: "د.إ", ar: "درهم إماراتي", en: "UAE dirham", flag: "🇦🇪"),
        Info(code: "KWD", symbol: "د.ك", ar: "دينار كويتي", en: "Kuwaiti dinar", flag: "🇰🇼"),
        Info(code: "BHD", symbol: "د.ب", ar: "دينار بحريني", en: "Bahraini dinar", flag: "🇧🇭"),
        Info(code: "OMR", symbol: "ر.ع", ar: "ريال عماني", en: "Omani rial", flag: "🇴🇲"),
        Info(code: "JOD", symbol: "JOD", ar: "دينار أردني", en: "Jordanian dinar", flag: "🇯🇴"),
        Info(code: "EGP", symbol: "ج.م", ar: "جنيه مصري", en: "Egyptian pound", flag: "🇪🇬"),
        Info(code: "MAD", symbol: "MAD", ar: "درهم مغربي", en: "Moroccan dirham", flag: "🇲🇦"),
        Info(code: "INR", symbol: "₹", ar: "روبية هندية", en: "Indian rupee", flag: "🇮🇳"),
        Info(code: "PKR", symbol: "PKR", ar: "روبية باكستانية", en: "Pakistani rupee", flag: "🇵🇰"),
        Info(code: "THB", symbol: "฿", ar: "بات تايلندي", en: "Thai baht", flag: "🇹🇭"),
        Info(code: "MYR", symbol: "RM", ar: "رينغيت ماليزي", en: "Malaysian ringgit", flag: "🇲🇾"),
        Info(code: "IDR", symbol: "Rp", ar: "روبية إندونيسية", en: "Indonesian rupiah", flag: "🇮🇩"),
        Info(code: "SGD", symbol: "S$", ar: "دولار سنغافوري", en: "Singapore dollar", flag: "🇸🇬"),
        Info(code: "JPY", symbol: "¥", ar: "ين ياباني", en: "Japanese yen", flag: "🇯🇵"),
        Info(code: "CNY", symbol: "CNY", ar: "يوان صيني", en: "Chinese yuan", flag: "🇨🇳"),
        Info(code: "KRW", symbol: "₩", ar: "وون كوري", en: "Korean won", flag: "🇰🇷"),
        Info(code: "AUD", symbol: "A$", ar: "دولار أسترالي", en: "Australian dollar", flag: "🇦🇺"),
        Info(code: "CAD", symbol: "C$", ar: "دولار كندي", en: "Canadian dollar", flag: "🇨🇦"),
        Info(code: "ZAR", symbol: "ZAR", ar: "راند جنوب أفريقي", en: "South African rand", flag: "🇿🇦"),
    ]

    static func info(_ code: String) -> Info {
        all.first { $0.code == code } ?? Info(code: code, symbol: code, ar: code, en: code, flag: "💱")
    }

    /// Riyals for one unit, used only until live rates are fetched (approximate, late 2026).
    static let fallback: [String: Double] = [
        "QAR": 1, "USD": 3.64, "EUR": 4.22, "GBP": 4.87, "CHF": 4.55, "TRY": 0.085, "SEK": 0.385, "NOK": 0.36, "DKK": 0.565,
        "PLN": 0.99, "CZK": 0.168, "HUF": 0.0107, "RON": 0.83, "ISK": 0.029, "GEL": 1.34, "AZN": 2.14, "SAR": 0.9707, "AED": 0.9912,
        "KWD": 11.9, "BHD": 9.68, "OMR": 9.46, "JOD": 5.13, "EGP": 0.075, "MAD": 0.39, "INR": 0.041, "PKR": 0.013, "THB": 0.11,
        "MYR": 0.86, "IDR": 0.00022, "SGD": 2.8, "JPY": 0.024, "CNY": 0.51, "KRW": 0.0026, "AUD": 2.4, "CAD": 2.6, "ZAR": 0.2,
    ]

    /// Live rates (riyals per unit), loaded from the saved data and refreshed online.
    static var live: [String: Double] = [:]

    static func rate(_ code: String) -> Double {
        if code == "QAR" { return 1 }
        if let r = live[code], r > 0 { return r }
        return fallback[code] ?? 1
    }

    /// In riyals, rounded to the fils.
    static func toQAR(_ value: Double, _ code: String) -> Double { ((value * rate(code)) * 100).rounded() / 100 }

    /// "€45.00" or "45.00 SEK"
    static func format(_ value: Double, _ code: String) -> String {
        let i = info(code)
        if code == "QAR" { return Fmt.m(value) }
        if i.symbol.count == 1 || i.symbol.hasSuffix("$") { return "\u{200E}" + i.symbol + Fmt.m(value) }
        return "\u{200E}" + Fmt.m(value) + " " + i.symbol
    }

    /// Today's rates from open.er-api.com (free, no account): riyals per one unit of each currency.
    static func fetch() async -> [String: Double]? {
        guard let url = URL(string: "https://open.er-api.com/v6/latest/QAR") else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rates = obj["rates"] as? [String: Any] else { return nil }
        var out: [String: Double] = [:]
        for c in all where c.code != "QAR" {
            if let n = rates[c.code] as? NSNumber, n.doubleValue > 0 { out[c.code] = 1 / n.doubleValue }
        }
        return out.isEmpty ? nil : out
    }
}
