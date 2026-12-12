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
            if periods.contains(where: { $0.weekday == D.weekday(d) && $0.subject != nil }) { return d }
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

    @AppStorage("today.open.over") private var openOver = true
    @AppStorage("today.open.near") private var openNear = true
    @AppStorage("today.open.items") private var openItems = true
    @AppStorage("today.open.classes") private var openClasses = true

    @State private var selected: TaskItem?
    @State private var draft: TaskDraft?
    @State private var memoSubject: Subject?

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { ctx in
                let m = TodayModel(now: ctx.date, periods: periods, tasks: tasks, exams: exams)
                ScrollView {
                    VStack(spacing: 14) {
                        sections(m)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 24)
                }
                .navigationTitle(m.title)
                .navigationSubtitle(m.subtitle)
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
            bringCard(title: "今日の持ち物", day: m.now)
            classesCard(m)
        case .school:
            if let c = m.current { currentCard(c, m) }
            if let n = m.next { NextClassCard(slot: n) }
            classesCard(m)
            alerts(m)
            bringCard(title: "今日の持ち物", day: m.now)
        case .after:
            alerts(m)
            classesCard(m)
            nextDayBring(m)
        case .off:
            alerts(m)
            let d = m.nextSchoolDay(periods)
            Text("今日は授業がありません。\(D.w(d))曜日の準備をしておきましょう。")
                .font(.seed(15))
                .card()
            nextDayBring(m)
        }
    }

    private func nextDayBring(_ m: TodayModel) -> some View {
        let d = m.nextSchoolDay(periods)
        let title = D.offset(d, from: m.now) == 1 ? "明日の持ち物" : "\(D.w(d))曜の持ち物"
        return bringCard(title: title, day: d)
    }

    // MARK: 期限切れ・〆切が近い

    @ViewBuilder
    private func alerts(_ m: TodayModel) -> some View {
        let over = m.overdue, near = m.near
        if over.isEmpty && near.isEmpty {
            HStack(spacing: 10) {
                Icon("TickSquare", filled: true, size: 22).foregroundStyle(Color.ok)
                Text("期限切れ・〆切が近い課題はありません").font(.seed(15, .bold))
            }
            .card()
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if !over.isEmpty {
                    FoldHeader(title: "期限切れ", icon: "Danger", count: over.count, tint: .danger, open: $openOver)
                    if openOver { ForEach(over) { alertRow($0, m) } }
                }
                if !over.isEmpty && !near.isEmpty { Divider().padding(.vertical, 4) }
                if !near.isEmpty {
                    FoldHeader(title: "〆切が近い", icon: "Danger", count: near.count, tint: .warn, open: $openNear)
                    if openNear { ForEach(near) { alertRow($0, m) } }
                }
            }
            .card(tint: over.isEmpty ? Color.warn : Color.danger)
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
            .frame(minHeight: 38)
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
                RoundedRectangle(cornerRadius: 4).fill(c.subject.color).frame(width: 8, height: 28)
                Text(c.subject.name).font(.seed(24, .heavy)).lineLimit(1).minimumScaleFactor(0.7)
            }
            HStack {
                Text("のこり\(c.end - m.nowMin)分").font(.seed(14, .bold))
                Spacer()
                Menu {
                    Button { draft = TaskDraft(kind: .task, subject: c.subject) } label: { Label("課題を追加", image: "Bookmark2") }
                    Button { draft = TaskDraft(kind: .todo, subject: c.subject) } label: { Label("ToDoを追加", image: "TickSquare") }
                    Button { memoSubject = c.subject } label: { Label("メモを追加", image: "PenNib") }
                } label: {
                    HStack(spacing: 6) {
                        Icon("Plus", size: 16)
                        Text("教科に追加").font(.seed(14, .bold))
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
                .buttonStyle(.plain)
            }
            ProgressBar(value: pct, color: c.subject.color)
            ForEach(ts) { t in
                Button { selected = t } label: {
                    HStack {
                        Text(t.title).font(.seed(15, .bold)).lineLimit(1)
                        Spacer()
                        Text("〆切 \(t.due.map(D.md) ?? "なし")").font(.seed(13)).foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(c.subject.color.opacity(0.1)))
                }
                .buttonStyle(.plain)
            }
        }
        .card()
    }

    private func classesCard(_ m: TodayModel) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            FoldHeader(title: "今日の授業", open: $openClasses)
            if openClasses {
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
        .card()
    }

    // MARK: 持ち物

    private func bringCard(title: String, day: Date) -> some View {
        BringCard(title: title, day: day, items: bring.filter { D.sameDay($0.day, day) }, open: $openItems)
    }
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
        .card()
    }
}

struct BringCard: View {
    let title: String
    let day: Date
    let items: [BringItem]
    @Binding var open: Bool
    @Environment(\.modelContext) private var context
    @State private var newTitle = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            FoldHeader(title: title, count: items.filter { !$0.checked }.count, open: $open)
            if open {
                ForEach(items) { item in
                    Button {
                        withAnimation(.snappy) { item.checked.toggle() }
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            CheckBox(on: item.checked)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).font(.seed(16))
                                if !item.note.isEmpty {
                                    Text(item.note).font(.seed(12)).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(item.checked ? .isSelected : [])
                    .sensoryFeedback(.selection, trigger: item.checked)
                    .contextMenu {
                        Button(role: .destructive) { context.delete(item) } label: { Label("削除", image: "Trash") }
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
            }
        }
        .card()
    }

    private func add() {
        let t = newTitle.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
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
            }
            .navigationTitle(memo == nil ? "メモを追加" : "メモを編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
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
        if let memo {
            memo.text = t
        } else {
            context.insert(Memo(text: t, subject: subject))
            toast.show("メモを追加しました")
        }
        dismiss()
    }
}
