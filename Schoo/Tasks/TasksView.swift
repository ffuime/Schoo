import SwiftUI
import SwiftData

enum TaskFilter: String, CaseIterable, Identifiable {
    case open, done, returned, all
    var id: String { rawValue }
    var label: String {
        switch self {
        case .open: return "未提出"
        case .done: return "提出済み"
        case .returned: return "返却済み"
        case .all: return "すべて"
        }
    }
}

enum TaskSort: String, CaseIterable, Identifiable {
    case due, subject, est, added
    var id: String { rawValue }
    var label: String {
        switch self {
        case .due: return "期限順"
        case .subject: return "科目順"
        case .est: return "所要時間順"
        case .added: return "追加順"
        }
    }
}

struct TasksView: View {
    @Environment(\.modelContext) private var context
    @Environment(ToastCenter.self) private var toast
    @Query(filter: #Predicate<TaskItem> { $0.trashed == false }, sort: \TaskItem.createdAt) private var tasks: [TaskItem]
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @Query(sort: \Candidate.createdAt, order: .reverse) private var inbox: [Candidate]

    @State private var filter: TaskFilter = .open
    @State private var day: Int?
    @State private var subjectFilter: Subject?
    @AppStorage("tasks.sort") private var sortRaw = TaskSort.due.rawValue
    @State private var folded: Set<String> = []
    @AppStorage("tasks.open.inbox") private var inboxOpen = true

    @State private var selected: TaskItem?
    @State private var draft: TaskDraft?
    @State private var showQuick = false
    @State private var postponing: TaskItem?
    @State private var submitCount = 0

    private var sort: TaskSort { TaskSort(rawValue: sortRaw) ?? .due }

    var body: some View {
        let open = tasks.filter(\.isOpen)
        let overdue = open.filter { ($0.dueOffset() ?? 0) < 0 }.count
        NavigationStack {
            List {
                controls(open)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                if (filter == .open || filter == .all) && day == nil && !inbox.isEmpty {
                    inboxCard
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 12, trailing: 16))
                }
                listBody
                if filter == .open && day == nil {
                    StatsCard(tasks: tasks)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 24, trailing: 16))
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.page)
            .navigationTitle("課題")
            .navigationSubtitle("未提出 \(open.count)件 ・ 期限切れ \(overdue)件")
            .toolbar {
                // 2つ並ぶのでピル（グループ）にする
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Picker("並び替え", selection: $sortRaw) {
                            ForEach(TaskSort.allCases) { Text($0.label).tag($0.rawValue) }
                        }
                    } label: {
                        Icon("Sort", size: 22).foregroundStyle(Color.primary)
                    }
                    .accessibilityLabel("並び替え")
                    Menu {
                        Button { draft = TaskDraft() } label: { Label("手入力", image: "Edit") }
                        Button { showQuick = true } label: { Label("一行で追加", image: "MagicStar") }
                        Button { draft = TaskDraft(kind: .todo) } label: { Label("ToDoを追加", image: "ListCheck") }
                    } label: {
                        Icon("Plus", size: 24).foregroundStyle(Color.primary)
                    }
                    .accessibilityLabel("課題を追加")
                }
            }
        }
        .sheet(item: $selected) { TaskDetailView(task: $0) }
        .sheet(item: $draft) { TaskEditView(draft: $0) }
        .sheet(isPresented: $showQuick) { QuickAddView() }
        .confirmationDialog("いつに延期しますか？", isPresented: Binding(
            get: { postponing != nil }, set: { if !$0 { postponing = nil } }), titleVisibility: .visible) {
            ForEach([1, 3, 7], id: \.self) { n in
                Button(n == 1 ? "明日" : (n == 7 ? "1週間後" : "\(n)日後")) {
                    if let t = postponing { TaskActions.postpone(t, days: n, toast: toast) }
                    postponing = nil
                }
            }
        }
        .sensoryFeedback(.success, trigger: submitCount)
    }

    // MARK: 上の操作（状態・週・科目）

    @ViewBuilder
    private func controls(_ open: [TaskItem]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("状態", selection: $filter.animation(.snappy)) {
                ForEach(TaskFilter.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: filter) { day = nil }

            if filter == .open || filter == .all {
                WeekStrip(tasks: open, selected: $day)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Chip(title: "すべて", selected: subjectFilter == nil) {
                        withAnimation(.snappy) { subjectFilter = nil }
                    }
                    ForEach(subjects.filter { s in tasks.contains { $0.subject == s } }) { s in
                        Chip(title: s.label, color: s.color, selected: subjectFilter == s) {
                            withAnimation(.snappy) { subjectFilter = subjectFilter == s ? nil : s }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.horizontal, -16)

            if let day {
                HStack {
                    Text("\(D.mdw(D.add(day)))が期限").font(.seed(15, .heavy))
                    Spacer()
                    Button("解除") { withAnimation(.snappy) { self.day = nil } }
                        .font(.seed(13, .bold))
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: day)
        .sensoryFeedback(.selection, trigger: subjectFilter)
    }

    // MARK: 取り込み待ち

    private var inboxCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            FoldHeader(title: "取り込み待ち", icon: "MagicStar", count: inbox.count, tint: .brand, size: 17, open: $inboxOpen)
            if inboxOpen {
                ForEach(inbox) { c in
                    VStack(alignment: .leading, spacing: 6) {
                        Divider()
                        Text(c.title).font(.seed(15, .bold))
                        HStack(spacing: 4) {
                            Text(subjects.first { $0.name == c.subjectName }?.label ?? "科目なし")
                            Text("・")
                            if let d = c.due {
                                Text("期限 \(D.mdw(d))")
                            } else {
                                Text("期限を読み取れませんでした").foregroundStyle(Color.warn).font(.seed(12, .bold))
                            }
                        }
                        .font(.seed(12))
                        .foregroundStyle(.secondary)
                        HStack(spacing: 8) {
                            Button("追加") { accept(c) }
                                .buttonStyle(.borderedProminent)
                                .disabled(c.due == nil)
                            Button("直して追加") { draft = TaskDraft(candidate: c, subjects: subjects) }
                                .buttonStyle(.bordered)
                            Spacer()
                            Button {
                                withAnimation(.snappy) { context.delete(c) }
                                toast.show("取り込み候補を捨てました")
                            } label: {
                                Icon("Trash", size: 20).foregroundStyle(.secondary).frame(width: 36, height: 36)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("捨てる")
                        }
                        .font(.seed(13, .bold))
                        .buttonBorderShape(.capsule)
                        .padding(.top, 2)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.brand.opacity(0.08))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.brand.opacity(0.25), lineWidth: 1))
        }
    }

    private func accept(_ c: Candidate) {
        let t = TaskItem(title: c.title, subject: subjects.first { $0.name == c.subjectName }, due: c.due)
        t.imageData = c.imageData
        withAnimation(.snappy) {
            context.insert(t)
            context.delete(c)
        }
        toast.show("課題に追加しました")
    }

    // MARK: 一覧

    private var filtered: [TaskItem] {
        var arr = tasks.filter { t in
            switch filter {
            case .open: return t.isOpen
            case .done: return t.status == .done
            case .returned: return t.status == .returned
            case .all: return true
            }
        }
        if let s = subjectFilter { arr = arr.filter { $0.subject == s } }
        if let day { arr = arr.filter { $0.isOpen && $0.dueOffset() == day } }
        return arr.sorted(by: compare)
    }

    private func compare(_ a: TaskItem, _ b: TaskItem) -> Bool {
        switch sort {
        case .due: return TaskItem.byDue(a, b)
        case .subject:
            let x = a.subject?.order ?? 999, y = b.subject?.order ?? 999
            return x != y ? x < y : TaskItem.byDue(a, b)
        case .est: return a.estMinutes != b.estMinutes ? a.estMinutes < b.estMinutes : TaskItem.byDue(a, b)
        case .added: return a.createdAt > b.createdAt
        }
    }

    @ViewBuilder
    private var listBody: some View {
        let arr = filtered
        if arr.isEmpty {
            EmptyNote(icon: "Inbox", title: "この条件の課題はありません",
                      message: "左端のボタンからスクショを取り込むと、ここに追加されます。")
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
        } else if day != nil || filter == .done || filter == .returned {
            let rows = filter == .open || day != nil ? arr : arr.sorted { ($0.submittedAt ?? .distantPast) > ($1.submittedAt ?? .distantPast) }
            ForEach(rows) { row($0) }
        } else {
            let open = arr.filter(\.isOpen)
            if sort == .due {
                group("ov", "期限切れ", open.filter { ($0.dueOffset() ?? 0) < 0 }, tint: .danger)
                group("d0", "今日", open.filter { $0.dueOffset() == 0 }, tint: .warn)
                group("d1", "明日", open.filter { $0.dueOffset() == 1 }, tint: .warn)
                group("wk", "1週間以内", open.filter { ($0.dueOffset() ?? -1) >= 2 && ($0.dueOffset() ?? 99) <= 7 })
                group("lt", "それ以降", open.filter { ($0.dueOffset() ?? -1) > 7 })
                group("nd", "期限なし", open.filter { $0.due == nil })
            } else {
                group("op", "未提出", open)
            }
            if filter == .all {
                group("dn", "提出済み", arr.filter { $0.status == .done })
                group("rt", "返却済み", arr.filter { $0.status == .returned })
            }
        }
    }

    @ViewBuilder
    private func group(_ key: String, _ title: String, _ items: [TaskItem], tint: Color = .primary) -> some View {
        if !items.isEmpty {
            FoldHeader(title: title, count: items.count, tint: tint, size: 16, open: Binding(
                get: { !folded.contains(key) },
                set: { if $0 { folded.remove(key) } else { folded.insert(key) } }))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 10, leading: 20, bottom: 2, trailing: 20))
            if !folded.contains(key) {
                ForEach(items) { row($0) }
            }
        }
    }

    private func row(_ t: TaskItem) -> some View {
        Button { selected = t } label: { TaskRow(task: t) }
            .buttonStyle(.plain)
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                if t.isOpen {
                    Button {
                        submitCount += 1
                        TaskActions.submit(t, toast: toast)
                    } label: { Label("提出済み", image: "TickSquare-fill") }
                    .tint(Color.ok)
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button(role: .destructive) { TaskActions.trash(t, toast: toast) } label: { Label("削除", image: "Trash") }
                if t.isOpen {
                    Button { postponing = t } label: { Label("延期", image: "CalendarAdd") }
                        .tint(Color.warn)
                }
            }
            .contextMenu {
                if t.isOpen {
                    Button { submitCount += 1; TaskActions.submit(t, toast: toast) } label: { Label("提出済みにする", image: "TickSquare") }
                    Button { postponing = t } label: { Label("延期する", image: "CalendarAdd") }
                }
                Button { TaskActions.duplicate(t, context: context, toast: toast) } label: { Label("複製する", image: "Copy") }
                Button(role: .destructive) { TaskActions.trash(t, toast: toast) } label: { Label("削除する", image: "Trash") }
            } preview: {
                TaskRow(task: t).frame(width: 340).padding(8)
            }
    }
}

/// 課題の行
struct TaskRow: View {
    let task: TaskItem

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 3)
                .fill(task.subject?.color ?? Color.gray)
                .frame(width: 5)
                .frame(maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    if task.kind == .todo {
                        Icon("ListCheck", size: 16).foregroundStyle(Color.brand)
                    }
                    Text(task.title)
                        .font(.seed(15, .bold))
                        .lineLimit(2)
                        .strikethrough(task.status == .done && task.kind == .todo)
                }
                meta
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.vertical, 12)
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .fixedSize(horizontal: false, vertical: true)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.card))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var meta: some View {
        HStack(spacing: 9) {
            Text(task.subject?.label ?? "科目なし")
            if task.isOpen {
                HStack(spacing: 3) { Icon("ClockCircle", size: 13); Text("\(task.estMinutes)分") }
                let p = task.subtaskProgress
                if p.total > 0 {
                    HStack(spacing: 3) { Icon("Checklist", size: 13); Text("\(p.done)/\(p.total)") }
                }
            }
            if task.imageData != nil { Icon("Paperclip", size: 13).accessibilityLabel("画像あり") }
            if !task.repeatRule.isEmpty {
                HStack(spacing: 3) { Icon("Repeat", size: 13); Text(task.repeatRule) }
            }
            if task.status == .doing {
                Text("作業中").foregroundStyle(Color.brand).fontWeight(.bold)
            }
        }
        .font(.seed(12))
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    @ViewBuilder
    private var trailing: some View {
        if task.isOpen {
            let o = task.dueOffset()
            Text(D.dueLabel(task.due))
                .font(.seed(13, .heavy))
                .foregroundStyle(o.map { $0 < 0 ? Color.danger : ($0 <= 1 ? Color.warn : Color.secondary) } ?? Color.secondary)
        } else if task.status == .done {
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(task.submittedAt.map(D.md) ?? "") 提出").font(.seed(11)).foregroundStyle(.secondary)
                Text(task.submittedOnTime ? "期限内" : "遅れ")
                    .font(.seed(12, .bold))
                    .foregroundStyle(task.submittedOnTime ? Color.ok : Color.danger)
            }
        } else if let s = task.score {
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(s.rounded() == s ? "\(Int(s))" : "\(s)").font(.seed(20, .heavy))
                Text("/\(Int(task.fullScore))").font(.seed(12)).foregroundStyle(.secondary)
            }
        } else {
            Text("点数を入力").font(.seed(13, .heavy)).foregroundStyle(Color.brand)
        }
    }
}

/// 今日から7日分の帯
struct WeekStrip: View {
    let tasks: [TaskItem]
    @Binding var selected: Int?

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { o in
                let d = D.add(o)
                let n = tasks.filter { $0.dueOffset() == o }.count
                let on = selected == o
                let wd = D.weekday(d)
                Button {
                    withAnimation(.snappy) { selected = on ? nil : o }
                } label: {
                    VStack(spacing: 2) {
                        Text(o == 0 ? "今日" : D.w(d)).font(.seed(10)).foregroundStyle(on ? Color.white : Color.secondary)
                        Text("\(D.cal.component(.day, from: d))")
                            .font(.seed(17, .heavy))
                            .foregroundStyle(on ? Color.white : (wd == 1 ? Color.danger : (wd == 7 ? Color.blue : Color.primary)))
                        HStack(spacing: 2) {
                            ForEach(0..<min(n, 3), id: \.self) { _ in
                                Circle().fill(on ? Color.white : Color.brand).frame(width: 5, height: 5)
                            }
                        }
                        .frame(height: 5)
                    }
                    .frame(maxWidth: .infinity, minHeight: 60)
                    .background {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(on ? Color.primary : (o == 0 ? Color.brand.opacity(0.1) : Color.clear))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(D.mdw(d))、\(n)件")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// 提出の記録
struct StatsCard: View {
    let tasks: [TaskItem]

    var body: some View {
        let week = tasks.filter { t in
            guard let o = t.dueOffset() else { return false }
            return o >= -6 && o <= 0 && t.kind == .task
        }
        let submitted = tasks.filter { $0.submittedAt != nil }
        let onTime = submitted.filter(\.submittedOnTime)
        let pct = submitted.isEmpty ? 0 : Int(Double(onTime.count) / Double(submitted.count) * 100)
        HStack(alignment: .top, spacing: 8) {
            stat("\(week.filter { !$0.isOpen }.count)/\(week.count)", "この1週間が期限の課題の提出")
            stat("\(pct)%", "期限内に提出できた割合")
            stat("\(submitted.count)件", "これまでに提出した課題")
        }
        .card(padding: 14)
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(v).font(.seed(20, .heavy))
            Text(l).font(.seed(11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
