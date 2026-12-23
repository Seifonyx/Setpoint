import XCTest

/// Setpoint's own quick reading and writing of its data (Model/JSONValue.swift) gives the same as Swift's, and its day
/// arithmetic (Model/Format.swift) the same as the calendar's. No app is opened: these files are built into the tests.
final class DataReading: UITest {
    @MainActor func test() { checks {
        let texts = [
            #"{"a":1,"b":-0.5,"c":1e3,"d":12345678901234567890,"e":0.1,"f":-0,"g":2.5E-7,"h":[],"i":{},"j":null,"k":true,"l":false}"#,
            #"  [ 1 , "two" , { "three" : [ 3.25 , null ] } ]  "#,
            #"["كشري","½ cup","🍎","a\"b\\c\/d","line\nbreak\ttab\r\b\f","\u00e9\u0643","\ud83c\udf4e","\u0001"]"#,
            #""text""#, "0", "-7.25", "[[[[1]]]]", #"{"a":{"a":{"a":""}}}"#,
        ]
        func swift(_ t: String) -> JSONValue? { try? JSONDecoder().decode(JSONValue.self, from: Data(t.utf8)) }
        let wrong = texts.filter { JSONValue.parse($0) == nil || JSONValue.parse($0) != swift($0) }
        check(wrong.isEmpty, "it reads text as Swift does", wrong.joined(separator: " | "))
        let back = texts.filter { t in
            guard let v = JSONValue.parse(t), let plain = v.encoded(), let sorted = v.encoded(sorted: true) else { return true }
            return (try? JSONDecoder().decode(JSONValue.self, from: plain)) != v || (try? JSONDecoder().decode(JSONValue.self, from: sorted)) != v
        }
        check(back.isEmpty, "what it writes reads back the same", back.joined(separator: " | "))
        let broken = ["", "{", "[1,]", #"{"a"}"#, #"{"a":1,}"#, #""open"#, "1 2", "nul", #"["\x"]"#, "[1"].filter { JSONValue.parse($0) != nil }
        check(broken.isEmpty, "a broken file is refused, not half read", broken.joined(separator: " | "))
        check(JSONValue.number(.nan).encoded() == nil, "a number that isn't one is never written")
        let diary = Bundle(for: DataReading.self).url(forResource: "Demo", withExtension: "json").flatMap { try? Data(contentsOf: $0) } ?? Data()
        let whole = JSONValue.parse(diary)
        check(whole != nil && whole == (try? JSONDecoder().decode(JSONValue.self, from: diary)), "a whole diary reads the same")

        var c = Calendar(identifier: .gregorian); c.timeZone = .current
        var bad: [String] = []
        for n in stride(from: -800, to: 40_000, by: 13) { // 1967 to 2079
            guard let d = c.date(byAdding: .day, value: n, to: c.date(from: DateComponents(year: 1970, month: 1, day: 1, hour: 12))!) else { continue }
            let p = c.dateComponents([.year, .month, .day, .weekday], from: d)
            let day = String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!)
            if Day.iso(d) != day || Day.number(day) != n || Day.fromNumber(n) != day || Day.weekday(day) != p.weekday! - 1 || Day.iso(Day.date(day)) != day { bad.append(day) }
        }
        check(bad.isEmpty, "days, their numbers and weekdays match the calendar", bad.prefix(5).joined(separator: ", "))
        check(Day.add("2024-02-28", 2) == "2024-03-01" && Day.add("2027-01-01", -1) == "2026-12-31", "adding days crosses months and years")
    } }
}
