import Foundation

/// Days are written like the web app writes them: "2026-11-08", in local time.
enum Day {
    /// The everyday calendar in local time, whatever calendar the iPhone shows (Islamic, Buddhist…): the days are written
    /// the same on every phone. Made once: making one takes longer than everything else here.
    static let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = .autoupdatingCurrent; return c }()

    static func iso(_ d: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return text(c.year ?? 2000, c.month ?? 1, c.day ?? 1)
    }
    static func date(_ day: String) -> Date {
        guard let (y, m, d) = parts(day) else { return Date() }
        return calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12)) ?? Date()
    }
    static func add(_ day: String, _ days: Int) -> String {
        parts(day) == nil ? today : fromNumber(number(day) + days)
    }
    static var today: String { iso(Date()) }
    /// Days since 1 January 1970 for a "2026-11-08" day, as the web app counts them. Plain arithmetic (years counted
    /// from March, so the leap day comes last): the charts ask for hundreds at a time.
    static func number(_ day: String) -> Int {
        guard let (y0, m, d) = parts(day) else { return 0 }
        let y = m <= 2 ? y0 - 1 : y0, era = (y >= 0 ? y : y - 399) / 400, ofEra = y - era * 400
        let ofYear = (153 * (m > 2 ? m - 3 : m + 9) + 2) / 5 + d - 1
        return era * 146_097 + ofEra * 365 + ofEra / 4 - ofEra / 100 + ofYear - 719_468
    }
    /// The day a number stands for (number, the other way round).
    static func fromNumber(_ n: Int) -> String {
        let z = n + 719_468, era = (z >= 0 ? z : z - 146_096) / 146_097, ofEra = z - era * 146_097
        let yearOfEra = (ofEra - ofEra / 1460 + ofEra / 36_524 - ofEra / 146_096) / 365
        let ofYear = ofEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100), mp = (5 * ofYear + 2) / 153
        let m = mp < 10 ? mp + 3 : mp - 9
        return text(yearOfEra + era * 400 + (m <= 2 ? 1 : 0), m, ofYear - (153 * mp + 2) / 5 + 1)
    }
    /// 0 = Sunday … 6 = Saturday, as the web app counts weekdays.
    static func weekday(_ day: String) -> Int { ((number(day) + 4) % 7 + 7) % 7 }

    /// "2026-11-08" → 2026, 11, 8.
    private static func parts(_ day: String) -> (Int, Int, Int)? {
        var out = (0, 0, 0), at = 0, digits = 0
        for c in day.utf8 {
            if c == 0x2D { guard digits > 0, at < 2 else { return nil }; at += 1; digits = 0; continue }
            guard c >= 0x30, c <= 0x39, digits < 6 else { return nil }
            let v = Int(c - 0x30); digits += 1
            switch at { case 0: out.0 = out.0 * 10 + v; case 1: out.1 = out.1 * 10 + v; default: out.2 = out.2 * 10 + v }
        }
        return at == 2 && digits > 0 ? out : nil
    }
    private static func text(_ y: Int, _ m: Int, _ d: Int) -> String {
        let year = String(y), zeros = String(repeating: "0", count: max(0, 4 - year.count))
        let month: String = m < 10 ? "0\(m)" : "\(m)", day: String = d < 10 ? "0\(d)" : "\(d)"
        return "\(zeros)\(year)-\(month)-\(day)"
    }
}

enum Fmt {
    static func kcal(_ v: Double) -> String { Int(v.rounded()).formatted(.number) }
    static func grams(_ v: Double) -> String { Int(v.rounded()).formatted(.number) }
    static func weight(_ kg: Double, unit: String) -> String {
        (unit == "lb" ? kg * 2.20462 : kg).formatted(.number.precision(.fractionLength(1)))
    }
    static func ml(_ v: Double) -> String {
        v >= 1000 ? (v / 1000).formatted(.number.precision(.fractionLength(0...2))) + " " + String(localized: "L")
            : Int(v).formatted(.number) + " " + String(localized: "ml")
    }
    static func amount(_ qty: Double, _ unit: String) -> String {
        (unit == "g" || unit == "ml" ? qty.formatted(.number.precision(.fractionLength(0...1))) : fraction(qty)) + " " + unit
    }
    /// ½, 1½, ¼, ¾, ⅓, ⅔: how people say amounts.
    static func fraction(_ q: Double) -> String {
        let w = (q + 1e-9).rounded(.down), f = q - w
        for (v, s) in [(0.25, "¼"), (1.0 / 3, "⅓"), (0.5, "½"), (2.0 / 3, "⅔"), (0.75, "¾")] where abs(f - v) < 0.02 {
            return (w > 0 ? Int(w).formatted() : "") + s
        }
        return q.formatted(.number.precision(.fractionLength(0...2)))
    }
}
