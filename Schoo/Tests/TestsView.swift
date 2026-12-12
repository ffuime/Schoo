import SwiftUI
import SwiftData
import Charts

struct TestsView: View {
    @Query(sort: \Exam.start) private var exams: [Exam]
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @State private var editing: ExamEntry?
    @State private var showAdd = false

    var body: some View {
        let now = Date()
        let upcoming = exams.first { !$0.isOver(now) }
        let past = exams.filter { $0.isOver(now) }
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let u = upcoming {
                        UpcomingExamCard(exam: u) { editing = $0 }
                        StudyPlanCard(exam: u)
                    } else {
                        VStack(spacing: 12) {
                            EmptyNote(icon: "PenNib", title: "予定しているテストはありません",
                                      message: "テストを追加すると、範囲と毎日の勉強量がここに出ます。")
                            Button("テストを追加") { showAdd = true }
                                .buttonStyle(.glassProminent)
                                .font(.seed(15, .bold))
                        }
                        .card()
                    }
                    ResultsChartCard(exams: past, subjects: subjects)
                    if !past.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("これまでのテスト").font(.seed(19, .heavy)).padding(.bottom, 4)
                            ForEach(past.reversed()) { e in
                                NavigationLink(value: e) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(e.name).font(.seed(16, .bold))
                                            Text(D.mdw(e.start)).font(.seed(12)).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if let r = e.scoreRate {
                                            Text("\(Int(r.rounded()))%").font(.seed(18, .heavy))
                                        }
                                        Icon("ChevronRight", size: 16).foregroundStyle(.tertiary)
                                    }
                                    .frame(minHeight: 48)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if e.id != past.first?.id { Divider() }
                            }
                        }
                        .card()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
            .background(Color.page)
            .navigationTitle("テスト")
            .navigationSubtitle(upcoming.map { "\($0.name)まであと\(max(0, D.offset($0.start, from: now)))日" } ?? "")
            .navigationDestination(for: Exam.self) { ExamDetailView(exam: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAdd = true } label: { Icon("Plus", size: 24).foregroundStyle(Color.primary) }
                        .accessibilityLabel("テストを追加")
                }
            }
        }
        .sheet(item: $editing) { EntryEditView(entry: $0) }
        .sheet(isPresented: $showAdd) { ExamAddView() }
    }
}

// MARK: - 次のテスト

struct UpcomingExamCard: View {
    let exam: Exam
    let onEdit: (ExamEntry) -> Void

    var body: some View {
        let days = D.offset(exam.start)
        let entries = exam.sortedEntries
        let dates = Array(Set(entries.map { D.day($0.date ?? exam.start) })).sorted()
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(exam.name).font(.seed(22, .heavy))
                Spacer()
                Text(days <= 0 ? "実施中" : "あと\(days)日")
                    .font(.seed(15, .heavy))
                    .foregroundStyle(days <= 3 ? Color.danger : Color.brand)
            }
            Text("\(D.mdw(exam.start))〜\(D.mdw(exam.end))").font(.seed(13)).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                ProgressBar(value: exam.studyProgress, color: .brand, height: 8)
                Text("\(Int(exam.studyProgress * 100))%").font(.seed(13, .bold)).monospacedDigit()
            }
            ForEach(dates, id: \.self) { d in
                Text(D.mdw(d)).font(.seed(13, .bold)).foregroundStyle(.secondary).padding(.top, 6)
                ForEach(entries.filter { D.sameDay($0.date ?? exam.start, d) }) { e in
                    Button { onEdit(e) } label: { EntryRow(entry: e) }
                        .buttonStyle(.plain)
                }
            }
        }
        .card()
    }
}

struct EntryRow: View {
    let entry: ExamEntry

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 3).fill(entry.subject?.color ?? .gray).frame(width: 5, height: 40)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(entry.subject?.name ?? "科目なし").font(.seed(15, .bold)).lineLimit(1)
                    if entry.period > 0 {
                        Text("\(entry.period)限").font(.seed(12)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if entry.totalPages > 0 {
                        Text("\(entry.donePages)/\(entry.totalPages)p").font(.seed(12, .bold)).monospacedDigit()
                            .foregroundStyle(entry.remainingPages == 0 ? Color.ok : Color.secondary)
                    }
                }
                if !entry.scope.isEmpty {
                    Text(entry.scope).font(.seed(12)).foregroundStyle(.secondary).lineLimit(2)
                }
                if entry.totalPages > 0 {
                    ProgressBar(value: entry.progress, color: entry.subject?.color ?? .brand, height: 5)
                }
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

// MARK: - 今日の勉強量

struct StudyPlanCard: View {
    let exam: Exam
    @State private var doneCount = 0

    var body: some View {
        let todo = exam.sortedEntries.filter { $0.pagesForToday() > 0 }
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Icon("Target", filled: true, size: 20).foregroundStyle(Color.brand)
                Text("今日やる分").font(.seed(19, .heavy))
            }
            if todo.isEmpty {
                Text("テスト範囲はすべて終わっています。見直しをしましょう。")
                    .font(.seed(14)).foregroundStyle(.secondary)
            } else {
                Text("テストの前日までに終わるように、のこりのページを割り振っています。")
                    .font(.seed(12)).foregroundStyle(.secondary)
                ForEach(todo) { e in
                    let n = e.pagesForToday()
                    HStack(spacing: 10) {
                        SubjectDot(color: e.subject?.color ?? .gray, size: 10)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(e.subject?.label ?? "科目なし").font(.seed(15, .bold))
                            Text("のこり\(e.remainingPages)ページ").font(.seed(12)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(n)ページ").font(.seed(16, .heavy)).monospacedDigit()
                        Button("やった") {
                            withAnimation(.snappy) { e.donePages = min(e.totalPages, e.donePages + n) }
                            doneCount += 1
                        }
                        .buttonStyle(.glass)
                        .font(.seed(13, .bold))
                    }
                    .frame(minHeight: 44)
                }
            }
        }
        .card()
        .sensoryFeedback(.success, trigger: doneCount)
    }
}

// MARK: - 結果のグラフ

struct ResultPoint: Identifiable {
    let id: String
    let label: String
    let rate: Double
    let average: Double?
}

struct ResultsChartCard: View {
    let exams: [Exam]
    let subjects: [Subject]
    @State private var subject: Subject?

    private func points() -> [ResultPoint] {
        exams.compactMap { e in
            let entries = (e.entries ?? []).filter { subject == nil || $0.subject == subject }
            let rates = entries.compactMap(\.rate)
            guard !rates.isEmpty else { return nil }
            let avgs = entries.compactMap { x -> Double? in
                guard let a = x.average, x.fullScore > 0 else { return nil }
                return a / x.fullScore * 100
            }
            let label = e.name.replacingOccurrences(of: "考査", with: "")
            return ResultPoint(id: "\(e.persistentModelID.hashValue)", label: label,
                               rate: rates.reduce(0, +) / Double(rates.count),
                               average: avgs.isEmpty ? nil : avgs.reduce(0, +) / Double(avgs.count))
        }
    }

    var body: some View {
        let pts = points()
        let withResults = subjects.filter { s in exams.contains { e in (e.entries ?? []).contains { $0.subject == s && $0.rate != nil } } }
        let color = subject?.color ?? Color.brand
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Icon("ChartLine", filled: true, size: 20).foregroundStyle(color)
                Text("成績の推移").font(.seed(19, .heavy))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Chip(title: "全体", selected: subject == nil) { withAnimation(.snappy) { subject = nil } }
                    ForEach(withResults) { s in
                        Chip(title: s.label, color: s.color, selected: subject == s) { withAnimation(.snappy) { subject = s } }
                    }
                }
            }
            if pts.isEmpty {
                Text("返ってきたテストの点数を入れると、ここにグラフが出ます。")
                    .font(.seed(14)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                Chart {
                    ForEach(pts) { p in
                        LineMark(x: .value("テスト", p.label), y: .value("得点率", p.rate))
                            .foregroundStyle(by: .value("系列", "自分"))
                            .symbol(by: .value("系列", "自分"))
                            .interpolationMethod(.monotone)
                        if let a = p.average {
                            LineMark(x: .value("テスト", p.label), y: .value("得点率", a))
                                .foregroundStyle(by: .value("系列", "平均"))
                                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        }
                    }
                }
                .chartForegroundStyleScale(["自分": color, "平均": Color.gray])
                .chartYScale(domain: 0...100)
                .chartYAxis {
                    AxisMarks(values: [0, 50, 100]) { v in
                        AxisGridLine()
                        AxisValueLabel { Text("\(v.as(Int.self) ?? 0)%").font(.seed(10)) }
                    }
                }
                .chartXAxis {
                    AxisMarks { _ in AxisValueLabel().font(.seed(10)) }
                }
                .frame(height: 190)
                .animation(.snappy, value: subject)
                if let last = pts.last {
                    let diff = pts.count > 1 ? last.rate - pts[pts.count - 2].rate : 0
                    Text("直近 \(Int(last.rate.rounded()))%" + (pts.count > 1 ? "（前回から\(diff >= 0 ? "+" : "")\(Int(diff.rounded()))）" : ""))
                        .font(.seed(13, .bold))
                        .foregroundStyle(diff >= 0 ? Color.ok : Color.danger)
                }
            }
        }
        .card()
    }
}

// MARK: - 過去のテスト

struct ExamDetailView: View {
    @Bindable var exam: Exam
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @State private var editing: ExamEntry?
    @State private var confirmDelete = false

    var body: some View {
        List {
            Section {
                TextField("テストの名前", text: $exam.name).font(.seed(17, .bold))
                DatePicker("初日", selection: $exam.start, displayedComponents: .date)
                if let r = exam.scoreRate {
                    LabeledContent("平均得点率", value: "\(Int(r.rounded()))%")
                }
            }
            Section("科目") {
                ForEach(exam.sortedEntries) { e in
                    Button { editing = e } label: {
                        HStack {
                            SubjectDot(color: e.subject?.color ?? .gray)
                            Text(e.subject?.name ?? "科目なし").font(.seed(15, .bold))
                            Spacer()
                            if let s = e.score {
                                Text("\(Int(s))").font(.seed(18, .heavy))
                                Text("/\(Int(e.fullScore))").font(.seed(12)).foregroundStyle(.secondary)
                            } else {
                                Text("点数を入力").font(.seed(13, .bold)).foregroundStyle(Color.brand)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { idx in
                    let s = exam.sortedEntries
                    for i in idx { context.delete(s[i]) }
                }
                Menu {
                    ForEach(subjects.filter { s in !(exam.entries ?? []).contains { $0.subject == s } }) { s in
                        Button(s.name) {
                            let e = ExamEntry(subject: s, date: exam.start)
                            context.insert(e)
                            e.exam = exam
                        }
                    }
                } label: {
                    Label("科目を追加", image: "AddCircle")
                }
            }
            Section {
                Button("このテストを削除", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle(exam.name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { EntryEditView(entry: $0) }
        .confirmationDialog("「\(exam.name)」を削除しますか？", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("削除する", role: .destructive) {
                let target = exam
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { context.delete(target) }
            }
        } message: {
            Text("範囲と点数の記録も消え、元に戻せません。")
        }
    }
}

// MARK: - 科目ごとの範囲・点数

struct EntryEditView: View {
    @Bindable var entry: ExamEntry
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Subject.order) private var subjects: [Subject]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SubjectPicker(selection: $entry.subject, subjects: subjects)
                    DatePicker("日付", selection: Binding(
                        get: { entry.date ?? entry.exam?.start ?? .now },
                        set: { entry.date = $0 }), displayedComponents: .date)
                    Stepper("\(entry.period == 0 ? "時限 未設定" : "\(entry.period)限")", value: $entry.period, in: 0...7)
                }
                Section("範囲") {
                    TextField("例：教科書 p.98〜135、ワーク 3章", text: $entry.scope, axis: .vertical).lineLimit(2...5)
                    Stepper("全部で \(entry.totalPages)ページ", value: $entry.totalPages, in: 0...500)
                    Stepper("終わった \(entry.donePages)ページ", value: $entry.donePages, in: 0...max(0, entry.totalPages))
                    if entry.totalPages > 0 {
                        ProgressBar(value: entry.progress, color: entry.subject?.color ?? .brand, height: 8)
                    }
                }
                Section("結果") {
                    LabeledContent("点数") {
                        TextField("未入力", text: number(\.score)).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("満点") {
                        TextField("100", text: Binding(
                            get: { String(Int(entry.fullScore)) },
                            set: { if let v = Double($0), v > 0 { entry.fullScore = v } }))
                            .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("平均点") {
                        TextField("未入力", text: number(\.average)).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                    if let r = entry.rate {
                        LabeledContent("得点率", value: "\(Int(r.rounded()))%")
                    }
                }
                Section("メモ") {
                    TextField("間違えたところ・次に気をつけること", text: $entry.memo, axis: .vertical).lineLimit(2...6)
                }
            }
            .navigationTitle(entry.subject?.name ?? "テスト")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完了") { dismiss() } }
            }
        }
    }

    private func number(_ kp: ReferenceWritableKeyPath<ExamEntry, Double?>) -> Binding<String> {
        Binding(
            get: { entry[keyPath: kp].map { $0.rounded() == $0 ? String(Int($0)) : String($0) } ?? "" },
            set: { entry[keyPath: kp] = Double($0) })
    }
}

// MARK: - テストを追加

struct ExamAddView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(ToastCenter.self) private var toast
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @State private var name = "期末考査"
    @State private var start = D.add(7)
    @State private var picked: Set<PersistentIdentifier> = []

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("テストの名前", text: $name)
                    DatePicker("初日", selection: $start, displayedComponents: .date)
                }
                Section {
                    ForEach(subjects) { s in
                        let on = picked.contains(s.persistentModelID)
                        Button {
                            if on { picked.remove(s.persistentModelID) } else { picked.insert(s.persistentModelID) }
                        } label: {
                            HStack {
                                SubjectDot(color: s.color)
                                Text(s.name)
                                Spacer()
                                if on { Icon("TickSquare", filled: true, size: 22).foregroundStyle(Color.brand) }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                } header: {
                    Text("科目")
                } footer: {
                    Text("日付・範囲・ページ数は、追加したあとで科目ごとに入れられます。")
                }
            }
            .navigationTitle("テストを追加")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("追加") { save() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { if picked.isEmpty { picked = Set(subjects.map(\.persistentModelID)) } }
        }
    }

    private func save() {
        let e = Exam(name: name.trimmingCharacters(in: .whitespaces), start: D.day(start))
        context.insert(e)
        for s in subjects where picked.contains(s.persistentModelID) {
            let x = ExamEntry(subject: s, date: D.day(start))
            context.insert(x)
            x.exam = e
        }
        toast.show("「\(e.name)」を追加しました")
        dismiss()
    }
}
