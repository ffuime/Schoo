import Foundation
import SwiftData
import SwiftUI

// MARK: - 科目

@Model
final class Subject {
    var name: String = ""
    var short: String = ""
    var colorHex: String = "7C5CF0"
    var order: Int = 0
    var room: String = ""
    var teacher: String = ""
    /// いつもの持ち物（改行区切り）。時間割にある日の持ち物の候補になる
    var bring: String = ""
    /// 教科（例：国語 > 論理国語・古典探究）。空なら「その他」
    var group: String = ""
    @Relationship(deleteRule: .nullify, inverse: \TaskItem.subject) var tasks: [TaskItem]? = []
    @Relationship(deleteRule: .nullify, inverse: \Memo.subject) var memos: [Memo]? = []
    @Relationship(deleteRule: .nullify, inverse: \ExamEntry.subject) var examEntries: [ExamEntry]? = []
    @Relationship(deleteRule: .nullify, inverse: \Period.subject) var periods: [Period]? = []

    init(name: String, short: String = "", colorHex: String, order: Int, room: String = "", teacher: String = "") {
        self.name = name
        self.short = short
        self.colorHex = colorHex
        self.order = order
        self.room = room
        self.teacher = teacher
    }
}

extension Subject {
    /// よく使う教科
    static let standardGroups = ["国語", "数学", "英語", "理科", "地理歴史", "公民", "保健体育", "芸術", "家庭", "情報", "総合・その他"]

    var groupLabel: String { group.isEmpty ? "その他" : group }

    /// 教科ごとにまとめる（教科の並びは、その教科の最初の科目の順）
    static func grouped(_ subjects: [Subject]) -> [(group: String, subjects: [Subject])] {
        var order: [String] = []
        var map: [String: [Subject]] = [:]
        for s in subjects {
            let g = s.groupLabel
            if map[g] == nil { order.append(g) }
            map[g, default: []].append(s)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    var color: Color { Color(hex: colorHex) }
    var label: String { short.isEmpty ? name : short }
    var openTasks: [TaskItem] {
        (tasks ?? []).filter { $0.isOpen && !$0.trashed }.sorted(by: TaskItem.byDue)
    }
    var bringList: [String] {
        bring.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

// MARK: - 時間割のコマ

@Model
final class Period {
    /// Calendar の曜日（1 = 日曜 … 7 = 土曜）
    var weekday: Int = 2
    /// 何限目か（1 から）
    var index: Int = 1
    var subject: Subject?

    init(weekday: Int, index: Int, subject: Subject?) {
        self.weekday = weekday
        self.index = index
        self.subject = subject
    }
}

// MARK: - 課題・ToDo

enum TaskKind: String, CaseIterable, Identifiable {
    case task, todo
    var id: String { rawValue }
    var label: String { self == .task ? "課題" : "ToDo" }
}

enum TaskStatus: String, CaseIterable, Identifiable {
    case todo, doing, done, returned
    var id: String { rawValue }
    var label: String {
        switch self {
        case .todo: return "未着手"
        case .doing: return "作業中"
        case .done: return "提出済み"
        case .returned: return "返却済み"
        }
    }
}

@Model
final class TaskItem {
    var uid: UUID = UUID()
    var title: String = ""
    var kindRaw: String = "task"
    var statusRaw: String = "todo"
    var due: Date?
    var estMinutes: Int = 30
    var how: String = ""
    var place: String = ""
    var memo: String = ""
    var repeatRule: String = ""
    var createdAt: Date = Date()
    var submittedAt: Date?
    var score: Double?
    var fullScore: Double = 100
    var trashed: Bool = false
    @Attribute(.externalStorage) var imageData: Data?
    var subject: Subject?
    @Relationship(deleteRule: .cascade, inverse: \SubTask.task) var subtasks: [SubTask]? = []

    init(title: String, kind: TaskKind = .task, subject: Subject?, due: Date?, est: Int = 30) {
        self.title = title
        self.kindRaw = kind.rawValue
        self.subject = subject
        self.due = due
        self.estMinutes = est
    }
}

/// 繰り返し
enum RepeatRule: String, CaseIterable, Identifiable {
    case none = "", daily = "毎日", weekdays = "平日", weekly = "毎週", biweekly = "隔週"
    var id: String { rawValue }
    var label: String { self == .none ? "しない" : rawValue }

    /// 次の期限
    func next(after d: Date) -> Date? {
        switch self {
        case .none: return nil
        case .daily: return D.cal.date(byAdding: .day, value: 1, to: d)
        case .weekly: return D.cal.date(byAdding: .day, value: 7, to: d)
        case .biweekly: return D.cal.date(byAdding: .day, value: 14, to: d)
        case .weekdays:
            var x = D.cal.date(byAdding: .day, value: 1, to: d) ?? d
            while D.weekday(x) == 1 || D.weekday(x) == 7 { x = D.cal.date(byAdding: .day, value: 1, to: x) ?? x }
            return x
        }
    }
}

extension TaskItem {
    static let hows = ["紙で提出", "Classroom", "ノート", "口頭・その他"]

    var kind: TaskKind {
        get { TaskKind(rawValue: kindRaw) ?? .task }
        set { kindRaw = newValue.rawValue }
    }

    var status: TaskStatus {
        get { TaskStatus(rawValue: statusRaw) ?? .todo }
        set {
            statusRaw = newValue.rawValue
            switch newValue {
            case .todo, .doing: submittedAt = nil
            case .done, .returned: if submittedAt == nil { submittedAt = Date() }
            }
        }
    }

    var isOpen: Bool { status == .todo || status == .doing }

    var rule: RepeatRule {
        get { RepeatRule(rawValue: repeatRule) ?? (repeatRule.isEmpty ? .none : .weekly) }
        set { repeatRule = newValue.rawValue }
    }

    var sortedSubtasks: [SubTask] { (subtasks ?? []).sorted { $0.order < $1.order } }

    var subtaskProgress: (done: Int, total: Int) {
        let s = subtasks ?? []
        return (s.filter(\.done).count, s.count)
    }

    /// 期限から何日後か（今日 = 0、過ぎていれば負）
    func dueOffset(from now: Date = .now) -> Int? {
        guard let due else { return nil }
        return D.offset(due, from: now)
    }

    var submittedOnTime: Bool {
        guard let due, let submittedAt else { return true }
        return D.day(submittedAt) <= D.day(due)
    }

    static func byDue(_ a: TaskItem, _ b: TaskItem) -> Bool {
        switch (a.due, b.due) {
        case let (x?, y?): return x < y
        case (nil, _?): return false
        case (_?, nil): return true
        default: return a.createdAt < b.createdAt
        }
    }
}

@Model
final class SubTask {
    var title: String = ""
    var done: Bool = false
    var order: Int = 0
    var task: TaskItem?

    init(title: String, done: Bool = false, order: Int) {
        self.title = title
        self.done = done
        self.order = order
    }
}

// MARK: - メモ

@Model
final class Memo {
    var text: String = ""
    var createdAt: Date = Date()
    var subject: Subject?

    init(text: String, subject: Subject?) {
        self.text = text
        self.subject = subject
    }
}

// MARK: - テスト

@Model
final class Exam {
    var name: String = ""
    var start: Date = Date()
    var createdAt: Date = Date()
    @Relationship(deleteRule: .cascade, inverse: \ExamEntry.exam) var entries: [ExamEntry]? = []

    init(name: String, start: Date) {
        self.name = name
        self.start = start
    }
}

extension Exam {
    var sortedEntries: [ExamEntry] {
        (entries ?? []).sorted {
            let a = $0.date ?? start, b = $1.date ?? start
            if a != b { return a < b }
            if $0.period != $1.period { return $0.period < $1.period }
            return ($0.subject?.order ?? 0) < ($1.subject?.order ?? 0)
        }
    }

    var end: Date { (entries ?? []).compactMap(\.date).max().map { max($0, start) } ?? start }

    func isOver(_ now: Date = .now) -> Bool { D.day(end) < D.day(now) }

    /// 得点率の平均（点数が入っている科目だけ）
    var scoreRate: Double? {
        let r = (entries ?? []).compactMap(\.rate)
        return r.isEmpty ? nil : r.reduce(0, +) / Double(r.count)
    }

    var studyProgress: Double {
        let e = entries ?? []
        let total = e.map(\.totalPages).reduce(0, +)
        guard total > 0 else { return 0 }
        return Double(e.map { min($0.donePages, $0.totalPages) }.reduce(0, +)) / Double(total)
    }
}

@Model
final class ExamEntry {
    var date: Date?
    var period: Int = 0
    var scope: String = ""
    var totalPages: Int = 0
    var donePages: Int = 0
    var score: Double?
    var fullScore: Double = 100
    var average: Double?
    var memo: String = ""
    var exam: Exam?
    var subject: Subject?

    init(subject: Subject?, date: Date?, period: Int = 0, scope: String = "", total: Int = 0, done: Int = 0) {
        self.subject = subject
        self.date = date
        self.period = period
        self.scope = scope
        self.totalPages = total
        self.donePages = done
    }
}

extension ExamEntry {
    /// 得点率（0〜100）
    var rate: Double? {
        guard let score, fullScore > 0 else { return nil }
        return score / fullScore * 100
    }

    var remainingPages: Int { max(0, totalPages - donePages) }

    var progress: Double { totalPages > 0 ? Double(min(donePages, totalPages)) / Double(totalPages) : 0 }

    /// 今日やるページ数（テスト前日までに終わる配分）
    func pagesForToday(_ now: Date = .now) -> Int {
        guard remainingPages > 0, let exam else { return 0 }
        let days = D.offset(date ?? exam.start, from: now)
        guard days > 0 else { return remainingPages }
        return Int((Double(remainingPages) / Double(days)).rounded(.up))
    }
}

// MARK: - 取り込み待ち

@Model
final class Candidate {
    var title: String = ""
    var subjectName: String = ""
    var due: Date?
    var ocrText: String = ""
    @Attribute(.externalStorage) var imageData: Data?
    var createdAt: Date = Date()
    /// AI が読み取ったときだけ入る
    var how: String = ""
    var est: Int = 0
    /// 手順（改行区切り）
    var steps: String = ""
    var byAI: Bool = false

    var stepList: [String] {
        steps.split(separator: "\n").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    init(title: String, subjectName: String, due: Date?, ocrText: String, imageData: Data?) {
        self.title = title
        self.subjectName = subjectName
        self.due = due
        self.ocrText = ocrText
        self.imageData = imageData
    }
}

// MARK: - 持ち物

@Model
final class BringItem {
    var title: String = ""
    var note: String = ""
    var day: Date = Date()
    var checked: Bool = false
    var createdAt: Date = Date()

    init(title: String, note: String = "", day: Date) {
        self.title = title
        self.note = note
        self.day = D.day(day)
    }
}

// MARK: - 勉強時間の記録

@Model
final class StudySession {
    var title: String = ""
    var subjectName: String = ""
    var start: Date = Date()
    var minutes: Int = 0

    init(title: String, subjectName: String, start: Date, minutes: Int) {
        self.title = title
        self.subjectName = subjectName
        self.start = start
        self.minutes = minutes
    }
}

enum Store {
    static let models: [any PersistentModel.Type] = [
        Subject.self, Period.self, TaskItem.self, SubTask.self, Memo.self,
        Exam.self, ExamEntry.self, Candidate.self, BringItem.self, StudySession.self
    ]
}
