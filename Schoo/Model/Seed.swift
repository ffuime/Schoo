import Foundation
import SwiftData

/// 初回だけ入れるサンプル
enum Seed {
    static let key = "seeded.v1"

    static func ifNeeded(_ context: ModelContext) {
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        let count = (try? context.fetchCount(FetchDescriptor<Subject>())) ?? 0
        guard count == 0 else { return }
        insertSample(context)
    }

    static func deleteAll(_ context: ModelContext) {
        try? context.delete(model: SubTask.self)
        try? context.delete(model: TaskItem.self)
        try? context.delete(model: ExamEntry.self)
        try? context.delete(model: Exam.self)
        try? context.delete(model: Memo.self)
        try? context.delete(model: Period.self)
        try? context.delete(model: Candidate.self)
        try? context.delete(model: BringItem.self)
        try? context.delete(model: StudySession.self)
        try? context.delete(model: Subject.self)
        try? context.save()
    }

    static func insertSample(_ context: ModelContext) {
        let defs: [(String, String, String, String)] = [
            ("数学II", "数学II", "2F6BFF", "3-2 教室"),
            ("英語コミュニケーションII", "英コミュII", "8B6CF2", "3-2 教室"),
            ("世界史探究", "世界史", "F5B400", "3-2 教室"),
            ("体育", "体育", "FF7A00", "体育館"),
            ("地学基礎", "地学", "22A447", "地学室"),
            ("古典探究", "古典", "F0263A", "3-2 教室"),
            ("論理・表現", "論表", "E0457B", "3-2 教室"),
            ("化学基礎", "化学", "0EA5A5", "化学室"),
            ("現代の国語", "現国", "6B7280", "3-2 教室")
        ]
        let groups = ["数学II": "数学", "英語コミュニケーションII": "英語", "論理・表現": "英語",
                      "世界史探究": "地理歴史", "体育": "保健体育", "地学基礎": "理科", "化学基礎": "理科",
                      "古典探究": "国語", "現代の国語": "国語"]
        var s: [String: Subject] = [:]
        for (i, d) in defs.enumerated() {
            let sub = Subject(name: d.0, short: d.1, colorHex: d.2, order: i, room: d.3)
            sub.group = groups[d.0] ?? ""
            context.insert(sub)
            s[d.1] = sub
        }

        // 月〜土（土曜は半日）
        let table: [Int: [String]] = [
            2: ["数学II", "英コミュII", "世界史", "体育", "地学", "古典"],
            3: ["論表", "化学", "数学II", "現国", "英コミュII", "世界史"],
            4: ["英コミュII", "数学II", "古典", "地学", "化学", "体育"],
            5: ["世界史", "論表", "数学II", "英コミュII", "現国", "古典"],
            6: ["化学", "古典", "英コミュII", "数学II", "地学", "論表"]
        ]
        for (wd, names) in table {
            for (i, n) in names.enumerated() {
                context.insert(Period(weekday: wd, index: i + 1, subject: s[n]))
            }
        }

        let now = Date()
        func day(_ n: Int) -> Date { D.endOfDay(D.add(n, to: now)) }

        func task(_ title: String, _ sub: String?, due: Int?, est: Int = 30, kind: TaskKind = .task,
                  how: String = "紙で提出", place: String = "", memo: String = "",
                  status: TaskStatus = .todo, subs: [(String, Bool)] = [], rep: String = "",
                  submitted: Int? = nil, score: Double? = nil, full: Double = 100) {
            let t = TaskItem(title: title, kind: kind, subject: sub.flatMap { s[$0] }, due: due.map(day), est: est)
            t.how = kind == .todo ? "" : how
            t.place = place
            t.memo = memo
            t.repeatRule = rep
            t.statusRaw = status.rawValue
            if let submitted { t.submittedAt = D.at(D.add(submitted, to: now), hour: 8, minute: 20) }
            t.score = score
            t.fullScore = full
            t.createdAt = now.addingTimeInterval(Double(-(1000 - title.count)))
            context.insert(t)
            for (i, x) in subs.enumerated() {
                let st = SubTask(title: x.0, done: x.1, order: i)
                context.insert(st)
                st.task = t
            }
        }

        task("数学ワーク P128〜133", "数学II", due: -1, est: 40, place: "朝のSHR前に職員室",
             memo: "遅れているので、答え合わせまでしてから出す。", status: .doing,
             subs: [("P128-129", true), ("P130-131", true), ("P132", false), ("P133", false)])
        task("論表 自主学習ノート", "論表", due: -3, est: 30, how: "ノート", place: "授業の最初に回収")
        task("世界史探究 小レポート", "世界史", due: 1, est: 60, how: "Classroom",
             subs: [("テーマを決める", true), ("資料を集める", false), ("800字で書く", false)])
        task("LANDMARK ワーク", "英コミュII", due: 6, est: 45)
        task("英作文「将来の夢」", "英コミュII", due: 6, est: 30, how: "Classroom", memo: "120語以上")
        task("地学基礎 観察レポート", "地学", due: 4, est: 50, how: "Classroom")
        task("古文単語 p.40-50 を覚える", "古典", due: 2, est: 20, kind: .todo, rep: "毎週")
        task("進路希望調査票を書く", nil, due: nil, est: 15, kind: .todo)
        task("数学II 課題プリント3", "数学II", due: -2, status: .done, submitted: -2)
        task("化学基礎 実験プリント", "化学", due: -3, status: .done, submitted: -1)
        task("英語 Essay「My Hobby」", "英コミュII", due: -6, how: "Classroom", status: .returned, submitted: -6, full: 20)
        task("世界史 小テスト 第4回", "世界史", due: -5, status: .returned, submitted: -5, score: 8, full: 10)

        // テスト
        let finals = Exam(name: "期末考査", start: D.add(3, to: now))
        context.insert(finals)
        let scopes: [(String, Int, Int, String, Int, Int)] = [
            ("数学II", 0, 1, "教科書 p.98〜135（微分）", 38, 20),
            ("英コミュII", 0, 2, "Lesson 5〜7・LANDMARK p.60〜88", 29, 10),
            ("世界史", 1, 1, "第8章〜第10章（近代ヨーロッパ）", 42, 12),
            ("古典", 1, 2, "大鏡「花山院の出家」・漢文 史記", 24, 6),
            ("地学", 2, 1, "プレートテクトニクス〜地震", 30, 30),
            ("化学", 2, 2, "物質量〜化学反応式", 26, 4)
        ]
        for x in scopes {
            let e = ExamEntry(subject: s[x.0], date: D.add(3 + x.1, to: now), period: x.2, scope: x.3, total: x.4, done: x.5)
            context.insert(e)
            e.exam = finals
        }

        let past: [(String, Int, [(String, Double, Double, Double)])] = [
            ("1学期 中間考査", -200, [("数学II", 62, 100, 58), ("英コミュII", 71, 100, 64), ("世界史", 80, 100, 66), ("古典", 58, 100, 61), ("化学", 66, 100, 60)]),
            ("1学期 期末考査", -150, [("数学II", 70, 100, 61), ("英コミュII", 68, 100, 63), ("世界史", 84, 100, 69), ("古典", 64, 100, 60), ("化学", 59, 100, 57)]),
            ("2学期 中間考査", -55, [("数学II", 76, 100, 60), ("英コミュII", 79, 100, 66), ("世界史", 88, 100, 70), ("古典", 61, 100, 59), ("化学", 72, 100, 62)])
        ]
        for p in past {
            let ex = Exam(name: p.0, start: D.add(p.1, to: now))
            context.insert(ex)
            for (i, r) in p.2.enumerated() {
                let e = ExamEntry(subject: s[r.0], date: D.add(p.1 + i / 2, to: now), period: i % 2 + 1)
                e.score = r.1
                e.fullScore = r.2
                e.average = r.3
                context.insert(e)
                e.exam = ex
            }
        }

        // メモ
        let memos: [(String, String)] = [
            ("数学II", "テストは教科書の例題がそのまま出ると言っていた。章末問題Bもやっておく。"),
            ("世界史", "小レポートは参考文献を2つ以上。Wikipedia は不可。"),
            ("古典", "助動詞の活用表は毎回の小テストに出る。")
        ]
        for m in memos {
            context.insert(Memo(text: m.1, subject: s[m.0]))
        }

        // 持ち物
        context.insert(BringItem(title: "世界史復習プリント", note: "3時間目に提出", day: now))
        context.insert(BringItem(title: "いじめに関するアンケート", note: "書いて捺印しないと", day: now))
        context.insert(BringItem(title: "数学ワーク", note: "朝のSHRの前に職員室へ", day: now))
        let next = (1...7).map { D.add($0, to: now) }.first { table[D.weekday($0)] != nil } ?? D.add(1, to: now)
        context.insert(BringItem(title: "体操服", note: "体育あり", day: next))
        context.insert(BringItem(title: "三者面談の日程表", note: "保護者に書いてもらう", day: next))

        // いつもの持ち物
        s["体育"]?.bring = "体操服\n体育館シューズ"
        s["化学"]?.bring = "白衣\nゴーグル"
        s["数学II"]?.bring = "数学ワーク\n関数電卓"
        s["英コミュII"]?.bring = "LANDMARK\n電子辞書"

        // 勉強時間
        let study: [(Int, String, String, Int)] = [
            (-6, "数学ワーク", "数学II", 40), (-5, "英単語", "英コミュII", 25), (-5, "世界史 復習", "世界史", 30),
            (-4, "化学 計算", "化学", 45), (-3, "古文単語", "古典", 20), (-2, "数学ワーク", "数学II", 50),
            (-1, "世界史 小レポート", "世界史", 35), (-1, "英作文", "英コミュII", 25)
        ]
        for x in study {
            let full = s[x.2]?.name ?? ""
            context.insert(StudySession(title: x.1, subjectName: full,
                                        start: D.at(D.add(x.0, to: now), hour: 20), minutes: x.3))
        }

        // 取り込み待ち
        context.insert(Candidate(title: "地学基礎 プリント No.12", subjectName: "地学基礎", due: day(5),
                                 ocrText: "地学基礎 プリントNo.12 提出期限 \(D.md(day(5)))", imageData: nil))
        context.insert(Candidate(title: "現代文 感想文", subjectName: "現代の国語", due: nil,
                                 ocrText: "現代文 感想文（800字）", imageData: nil))
        try? context.save()
    }
}
