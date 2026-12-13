import Foundation

/// 日付の小道具
enum D {
    static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "ja_JP")
        c.timeZone = .current
        return c
    }()

    static let weekdays = ["日", "月", "火", "水", "木", "金", "土"]

    static func day(_ d: Date) -> Date { cal.startOfDay(for: d) }

    static func add(_ n: Int, to d: Date = .now) -> Date {
        cal.date(byAdding: .day, value: n, to: day(d)) ?? d
    }

    /// その日の 23:59
    static func endOfDay(_ d: Date) -> Date {
        cal.date(bySettingHour: 23, minute: 59, second: 0, of: d) ?? d
    }

    static func at(_ d: Date, hour: Int, minute: Int = 0) -> Date {
        cal.date(bySettingHour: hour, minute: minute, second: 0, of: d) ?? d
    }

    static func offset(_ d: Date, from now: Date = .now) -> Int {
        cal.dateComponents([.day], from: day(now), to: day(d)).day ?? 0
    }

    static func sameDay(_ a: Date, _ b: Date) -> Bool { cal.isDate(a, inSameDayAs: b) }

    static func weekday(_ d: Date) -> Int { cal.component(.weekday, from: d) }

    /// 土曜に授業があるか（設定）
    static var saturdayClasses: Bool { UserDefaults.standard.bool(forKey: "saturdayClasses") }

    /// その曜日に授業があるか（日曜は休み、土曜は設定しだい）
    static func hasClasses(_ weekday: Int) -> Bool {
        weekday != 1 && (weekday != 7 || saturdayClasses)
    }

    static func w(_ d: Date) -> String { weekdays[weekday(d) - 1] }

    static func md(_ d: Date) -> String {
        "\(cal.component(.month, from: d))/\(cal.component(.day, from: d))"
    }

    static func mdw(_ d: Date) -> String { "\(md(d))（\(w(d))）" }

    static func longDate(_ d: Date) -> String {
        "\(cal.component(.month, from: d))月\(cal.component(.day, from: d))日（\(w(d))）"
    }

    /// 0:00 からの分
    static func minutes(_ d: Date) -> Int {
        cal.component(.hour, from: d) * 60 + cal.component(.minute, from: d)
    }

    static func hm(_ m: Int) -> String { "\(m / 60):" + String(format: "%02d", m % 60) }

    /// 時刻が 23:59 以外なら「HH:MM」
    static func timeIfSet(_ d: Date) -> String? {
        let m = minutes(d)
        return m == 23 * 60 + 59 || m == 0 ? nil : hm(m)
    }

    static func dueLabel(_ d: Date?, from now: Date = .now) -> String {
        guard let d else { return "期限なし" }
        let o = offset(d, from: now)
        if o < 0 { return "\(-o)日超過" }
        if o == 0 { return "今日" }
        if o == 1 { return "明日" }
        if o < 7 { return "あと\(o)日" }
        return md(d)
    }
}

/// チャイムの時刻（設定で変更できる）
struct BellSlot: Equatable {
    var start: Int
    var end: Int
}

enum Bell {
    static let defaults: [BellSlot] = [
        .init(start: 530, end: 580), .init(start: 590, end: 640), .init(start: 650, end: 700),
        .init(start: 710, end: 760), .init(start: 810, end: 860), .init(start: 870, end: 920),
        .init(start: 930, end: 980)
    ]

    static var periodCount: Int {
        get { let v = UserDefaults.standard.integer(forKey: "periodCount"); return v == 0 ? 6 : v }
        set { UserDefaults.standard.set(newValue, forKey: "periodCount") }
    }

    static func load() -> [BellSlot] {
        guard let s = UserDefaults.standard.string(forKey: "bell") else { return defaults }
        let parsed: [BellSlot] = s.split(separator: ",").compactMap { part in
            let p = part.split(separator: "-").compactMap { Int($0) }
            return p.count == 2 ? BellSlot(start: p[0], end: p[1]) : nil
        }
        return parsed.count == defaults.count ? parsed : defaults
    }

    static func save(_ slots: [BellSlot]) {
        UserDefaults.standard.set(slots.map { "\($0.start)-\($0.end)" }.joined(separator: ","), forKey: "bell")
    }
}
