import SwiftUI
import SwiftData

struct ClassSlot: Identifiable {
    let index: Int
    let subject: Subject
    let start: Int
    let end: Int
    var id: Int { index }
    var time: String { "\(D.hm(start))-\(D.hm(end))" }
}

enum DayPhase { case morning, school, after, off }

/// 今の時刻から見た今日の様子
struct TodayModel {
    let now: Date
    let nowMin: Int
    let slots: [ClassSlot]
    let openTasks: [TaskItem]
    let nextExam: Exam?

    init(now: Date, periods: [Period], tasks: [TaskItem], exams: [Exam]) {
        self.now = now
        nowMin = D.minutes(now)
        slots = TodayModel.slots(for: D.weekday(now), periods: periods)
        openTasks = tasks.filter { $0.isOpen && !$0.trashed }
        nextExam = exams.first { D.day($0.start) >= D.day(now) }
    }

    static func slots(for weekday: Int, periods: [Period]) -> [ClassSlot] {
        guard D.hasClasses(weekday) else { return [] }
        let bell = Bell.load()
        let count = Bell.periodCount
        return periods
            .filter { $0.weekday == weekday && $0.index >= 1 && $0.index <= min(count, bell.count) }
            .compactMap { p in
                guard let s = p.subject else { return nil }
                let b = bell[p.index - 1]
                return ClassSlot(index: p.index, subject: s, start: b.start, end: b.end)
            }
            .sorted { $0.index < $1.index }
    }

    var phase: DayPhase {
        guard let f = slots.first, let l = slots.last else { return .off }
        if nowMin < f.start { return .morning }
        if nowMin < l.end { return .school }
        return .after
    }

    var current: ClassSlot? { slots.first { nowMin >= $0.start && nowMin < $0.end } }
    var next: ClassSlot? { slots.first { $0.start > nowMin } }

    var overdue: [TaskItem] {
        openTasks.filter { ($0.dueOffset(from: now) ?? 0) < 0 && $0.kind == .task }.sorted(by: TaskItem.byDue)
    }

    var near: [TaskItem] {
        openTasks.filter { t in
            guard let o = t.dueOffset(from: now) else { return false }
            return o >= 0 && o <= 1
        }.sorted(by: TaskItem.byDue)
    }

    var title: String { D.longDate(now) }

    var subtitle: String {
        var parts = ["課題のこり\(overdue.count + near.count)件"]
        if let e = nextExam {
            let n = D.offset(e.start, from: now)
            parts.append(n == 0 ? "\(e.name)は今日から" : "\(e.name)まであと\(n)日")
        }
        return parts.joined(separator: " | ")
    }

    /// 次に授業がある日
    func nextSchoolDay(_ periods: [Period]) -> Date {
        for i in 1...7 {
            let d = D.add(i, to: now)
            if D.hasClasses(D.weekday(d)) && periods.contains(where: { $0.weekday == D.weekday(d) && $0.subject != nil }) { return d }
        }
        return D.add(1, to: now)
    }
}

struct TodayView: View {
    @Environment(Router.self) private var router
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<TaskItem> { $0.trashed == false }, sort: \TaskItem.createdAt) private var tasks: [TaskItem]
    @Query private var periods: [Period]
    @Query(sort: \Exam.start) private var exams: [Exam]
    @Query(sort: \BringItem.createdAt) private var bring: [BringItem]
    @Query(sort: \StudySession.start, order: .reverse) private var sessions: [StudySession]

    @AppStorage("today.open.over") private var openOver = true
    @AppStorage("today.open.near") private var openNear = true
    @AppStorage("today.open.items") private var openItems = true
    @AppStorage("today.open.classes") private var openClasses = true

    @State private var selected: TaskItem?
    @State private var draft: TaskDraft?
    @State private var memoSubject: Subject?
    @AppStorage("saturdayClasses") private var saturday = false

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                TimelineView(.everyMinute) { ctx in
                    let _ = saturday
                    let m = TodayModel(now: ctx.date, periods: periods, tasks: tasks, exams: exams)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 44) {
                            Color.clear.frame(height: 0).id("top")
                            sections(m)
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 4)
                        .padding(.bottom, 24)
                    }
                    .navigationTitle(m.title)
                    .navigationSubtitle(m.subtitle)
                }
                .onChange(of: router.reselect[.today]) {
                    withAnimation(.snappy) { proxy.scrollTo("top", anchor: .top) }
                }
            }
            .background(Color.page)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { router.showSettings = true } label: {
                        Icon("Settings", size: 22).foregroundStyle(Color.primary)
                    }
                    .accessibilityLabel("設定")
                }
            }
        }
        .sheet(item: $selected) { TaskDetailView(task: $0) }
        .sheet(item: $draft) { TaskEditView(draft: $0) }
        .sheet(item: $memoSubject) { MemoEditView(subject: $0) }
    }

    @ViewBuilder
    private func sections(_ m: TodayModel) -> some View {
        switch m.phase {
        case .morning:
            alerts(m)
            if let n = m.next { NextClassCard(slot: n) }
            bringCard(title: "今日の持ち物", day: m.now, m)
            classesCard(m)
            studyCard(m)
        case .school:
            if let c = m.current { currentCard(c, m) }
            if let n = m.next { NextClassCard(slot: n) }
            classesCard(m)
            alerts(m)
            bringCard(title: "今日の持ち物", day: m.now, m)
        case .after:
            alerts(m)
            studyCard(m)
            classesCard(m)
            nextDayBring(m)
        case .off:
            alerts(m)
            let d = m.nextSchoolDay(periods)
            Text("今日は授業がありません。\(D.w(d))曜日の準備をしておきましょう。")
                .font(.seed(15))
                .foregroundStyle(.secondary)
            studyCard(m)
            nextDayBring(m)
        }
    }

    private func nextDayBring(_ m: TodayModel) -> some View {
        let d = m.nextSchoolDay(periods)
        let title = D.offset(d, from: m.now) == 1 ? "明日の持ち物" : "\(D.w(d))曜の持ち物"
        return bringCard(title: title, day: d, m)
    }

    // MARK: 期限切れ・〆切が近い（なければ出さない）

    @ViewBuilder
    private func alerts(_ m: TodayModel) -> some View {
        let over = m.overdue, near = m.near
        if !over.isEmpty {
            FoldSection(title: "期限切れ", icon: "Danger", count: over.count, tint: .danger, open: $openOver) {
                ForEach(over) { alertRow($0, m) }
            }
        }
        if !near.isEmpty {
            FoldSection(title: "〆切が近い", icon: "Danger", count: near.count, tint: .warn, open: $openNear) {
                ForEach(near) { alertRow($0, m) }
            }
        }
    }

    private func alertRow(_ t: TaskItem, _ m: TodayModel) -> some View {
        Button { selected = t } label: {
            HStack(spacing: 10) {
                SubjectDot(color: t.subject?.color ?? .gray)
                Text(t.title).font(.seed(15)).lineLimit(1)
                Spacer(minLength: 8)
                Text(D.dueLabel(t.due, from: m.now))
                    .font(.seed(13, .bold))
                    .foregroundStyle((t.dueOffset(from: m.now) ?? 0) < 0 ? Color.danger : Color.warn)
            }
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: 授業

    private func currentCard(_ c: ClassSlot, _ m: TodayModel) -> some View {
        let total = Double(max(1, c.end - c.start))
        let pct = Double(m.nowMin - c.start) / total
        let ts = c.subject.openTasks
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("現在の授業").font(.seed(13, .bold)).foregroundStyle(.secondary)
                Spacer()
                Text("\(c.index)限 \(c.time)").font(.seed(13)).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 4).fill(c.subject.color).frame(width: 8, height: 30)
                Text(c.subject.name).font(.seed(26, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
            }
            HStack {
                Text("のこり\(c.end - m.nowMin)分").font(.seed(14, .bold))
                Spacer()
                Menu {
                    addMenu(c.subject)
                } label: {
                    HStack(spacing: 6) {
                        Icon("Plus", size: 16)
                        Text("教科に追加").font(.seed(14, .bold))
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                }
                .buttonStyle(.glass)
                .accessibilityLabel("\(c.subject.name)に追加")
            }
            ProgressBar(value: pct, color: c.subject.color)
            ForEach(ts) { t in
                Button { selected = t } label: {
                    HStack {
                        Text(t.title).font(.seed(15, .bold)).lineLimit(1)
                        Spacer()
                        Text("〆切 \(t.due.map(D.md) ?? "なし")").font(.seed(13)).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if t.id != ts.last?.id { Divider() }
            }
        }
    }

    /// 「教科に追加」のドロップダウンメニュー
    @ViewBuilder
    private func addMenu(_ s: Subject) -> some View {
        Button { draft = TaskDraft(kind: .task, subject: s) } label: { Label("課題を追加", image: "ClipboardText") }
        Button { draft = TaskDraft(kind: .todo, subject: s) } label: { Label("ToDoを追加", image: "CheckSquare") }
        Button { memoSubject = s } label: { Label("メモを追加", image: "Notes") }
    }

    private func classesCard(_ m: TodayModel) -> some View {
        FoldSection(title: "今日の授業", count: nil, open: $openClasses) {
            ForEach(m.slots) { c in
                let past = m.nowMin >= c.end
                let now = m.nowMin >= c.start && !past
                HStack(spacing: 12) {
                    Text("\(c.index)").font(.seed(15)).foregroundStyle(.secondary).frame(width: 18)
                    RoundedRectangle(cornerRadius: 5).fill(c.subject.color).frame(width: 9, height: 24)
                    Text(c.subject.name).font(.seed(17, .bold)).lineLimit(1)
                    if now {
                        Text("授業中")
                            .font(.seed(11, .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(Color.brand))
                    }
                    Spacer()
                    Text(D.hm(c.start)).font(.seed(13)).foregroundStyle(.secondary)
                }
                .frame(minHeight: 38)
                .opacity(past ? 0.35 : 1)
            }
        }
    }

    // MARK: 勉強時間

    @ViewBuilder
    private func studyCard(_ m: TodayModel) -> some View {
        let today = sessions.filter { D.sameDay($0.start, m.now) }
        let mins = today.map(\.minutes).reduce(0, +)
        let week = sessions.filter { D.offset($0.start, from: m.now) > -7 }.map(\.minutes).reduce(0, +)
        if mins > 0 || week > 0 {
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("今日の勉強").font(.seed(13, .bold)).foregroundStyle(.secondary)
                    Text(Self.duration(mins)).font(.seed(24, .heavy))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("この7日").font(.seed(13, .bold)).foregroundStyle(.secondary)
                    Text(Self.duration(week)).font(.seed(24, .heavy))
                }
                Spacer()
            }
            .accessibilityElement(children: .combine)
        }
    }

    static func duration(_ m: Int) -> String {
        m >= 60 ? "\(m / 60)時間\(m % 60 == 0 ? "" : "\(m % 60)分")" : "\(m)分"
    }

    // MARK: 持ち物

    private func bringCard(title: String, day: Date, _ m: TodayModel) -> some View {
        let subjectsOfDay = TodayModel.slots(for: D.weekday(day), periods: periods).map(\.subject)
        var seen = Set<String>()
        let suggestions = subjectsOfDay.flatMap { s in s.bringList.map { (s, $0) } }
            .filter { seen.insert($0.1).inserted }
        return BringCard(title: title, day: day, items: bring.filter { D.sameDay($0.day, day) },
                         suggestions: suggestions.map { BringSuggestion(title: $0.1, note: $0.0.label) },
                         open: $openItems)
    }
}

struct BringSuggestion: Identifiable {
    var id: String { title }
    let title: String
    let note: String
}

struct NextClassCard: View {
    let slot: ClassSlot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("次の授業 ・ \(slot.index)限 \(D.hm(slot.start))〜")
                .font(.seed(13, .bold))
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                SubjectDot(color: slot.subject.color, size: 12)
                Text(slot.subject.name).font(.seed(20, .heavy)).lineLimit(1)
            }
            if !slot.subject.room.isEmpty {
                Text(slot.subject.room).font(.seed(14)).foregroundStyle(.secondary)
            }
        }
    }
}

struct BringCard: View {
    let title: String
    let day: Date
    let items: [BringItem]
    var suggestions: [BringSuggestion] = []
    @Binding var open: Bool
    @Environment(\.modelContext) private var context
    @State private var newTitle = ""
    @State private var addCount = 0

    var body: some View {
        let have = Set(items.map(\.title))
        let rest = suggestions.filter { !have.contains($0.title) }
        FoldSection(title: title, count: items.filter { !$0.checked }.count, open: $open) {
            ForEach(items) { item in
                Button {
                    withAnimation(.snappy) { item.checked.toggle() }
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        CheckBox(on: item.checked)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.seed(16))
                                .strikethrough(item.checked)
                                .foregroundStyle(item.checked ? .secondary : .primary)
                            if !item.note.isEmpty {
                                Text(item.note).font(.seed(12)).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item.checked ? .isSelected : [])
                .sensoryFeedback(.selection, trigger: item.checked)
                .contextMenu {
                    Button(role: .destructive) {
                        withAnimation(.snappy) { context.delete(item) }
                    } label: { Label("削除", image: "Trash") }
                }
            }
            HStack(spacing: 10) {
                Icon("Plus", size: 20).foregroundStyle(.secondary).frame(width: 26)
                TextField("持ち物を追加", text: $newTitle)
                    .font(.seed(15))
                    .submitLabel(.done)
                    .onSubmit(add)
            }
            .padding(.vertical, 6)
            if !rest.isEmpty {
                Text("時間割から").font(.seed(12, .bold)).foregroundStyle(.secondary).padding(.top, 4)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(rest) { sg in
                            Button {
                                addCount += 1
                                withAnimation(.snappy) { context.insert(BringItem(title: sg.title, note: sg.note, day: day)) }
                            } label: {
                                HStack(spacing: 4) {
                                    Icon("Plus", size: 14)
                                    Text(sg.title).font(.seed(13, .bold))
                                }
                                .padding(.horizontal, 12)
                                .frame(minHeight: 34)
                                .background(Capsule().fill(Color.well))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(sg.title)を追加（\(sg.note)）")
                        }
                    }
                }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: addCount)
    }

    private func add() {
        let t = newTitle.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        addCount += 1
        withAnimation(.snappy) { context.insert(BringItem(title: t, day: day)) }
        newTitle = ""
    }
}

/// 科目のメモを書く
struct MemoEditView: View {
    let subject: Subject?
    var memo: Memo? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(ToastCenter.self) private var toast
    @State private var text = ""
    @State private var emptyAlert = false
    @State private var confirmDelete = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                if let subject {
                    Section {
                        HStack(spacing: 8) {
                            SubjectDot(color: subject.color)
                            Text(subject.name).font(.seed(15, .bold))
                        }
                    }
                }
                Section {
                    TextField("メモ", text: $text, axis: .vertical)
                        .lineLimit(5...12)
                        .focused($focused)
                }
                if memo != nil {
                    Section {
                        Button("このメモを削除", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(memo == nil ? "メモを追加" : "メモを編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseIconButton("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmIconButton("保存") { save() }
                }
            }
            .alert("メモが空です", isPresented: $emptyAlert) {
                Button("OK", role: .cancel) { focused = true }
            }
            .alert("このメモを削除しますか？", isPresented: $confirmDelete) {
                Button("削除する", role: .destructive) {
                    if let memo { context.delete(memo) }
                    dismiss()
                }
                Button("やめる", role: .cancel) {}
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            text = memo?.text ?? ""
            focused = true
        }
    }

    private func save() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { emptyAlert = true; return }
        if let memo {
            memo.text = t
        } else {
            context.insert(Memo(text: t, subject: subject))
            toast.show("メモを追加しました")
        }
        dismiss()
    }
}
