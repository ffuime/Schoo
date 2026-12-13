import SwiftUI
import SwiftData

enum FindScope: String, CaseIterable, Identifiable {
    case all, tasks, memos, tests
    var id: String { rawValue }
    var label: String {
        switch self {
        case .all: return "すべて"
        case .tasks: return "課題"
        case .memos: return "メモ"
        case .tests: return "テスト"
        }
    }
}

struct SearchView: View {
    @Environment(Router.self) private var router
    @AppStorage("search.history") private var historyRaw = ""
    @State private var path: [Subject] = []
    @Query(filter: #Predicate<TaskItem> { $0.trashed == false }, sort: \TaskItem.createdAt, order: .reverse) private var tasks: [TaskItem]
    @Query(sort: \Memo.createdAt, order: .reverse) private var memos: [Memo]
    @Query private var entries: [ExamEntry]
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @State private var query = ""
    @State private var scope: FindScope = .all
    @State private var selected: TaskItem?
    @State private var editingMemo: Memo?
    @State private var editingEntry: ExamEntry?

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                List {
                    Color.clear.frame(height: 0).id("top")
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    if q.isEmpty {
                        recent
                    } else {
                        results(q)
                    }
                }
                .onChange(of: router.reselect[.search]) {
                    if path.isEmpty {
                        withAnimation(.snappy) { proxy.scrollTo("top", anchor: .top) }
                    } else {
                        path.removeAll()
                    }
                }
            }
            .listStyle(.plain)
            .tabBottomInset()

            .navigationTitle("検索")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "課題・メモ・テスト範囲を検索")
            .searchScopes($scope, activation: .onSearchPresentation) {
                ForEach(FindScope.allCases) { Text($0.label).tag($0) }
            }
            .onSubmit(of: .search) { remember(query.trimmingCharacters(in: .whitespaces)) }
            .navigationDestination(for: Subject.self) { SubjectDetailView(subject: $0) }
            .onChange(of: path.count) { _, n in router.depth[.search] = n }
        }
        .sheet(item: $selected) { TaskDetailView(task: $0) }
        .sheet(item: $editingMemo) { MemoEditView(subject: $0.subject, memo: $0) }
        .sheet(item: $editingEntry) { EntryEditView(entry: $0) }
    }

    // MARK: 何も入れていないとき

    private var history: [String] {
        historyRaw.split(separator: "\n").map(String.init)
    }

    private func remember(_ q: String) {
        guard !q.isEmpty else { return }
        historyRaw = ([q] + history.filter { $0 != q }).prefix(8).joined(separator: "\n")
    }

    @ViewBuilder
    private var recent: some View {
        if !history.isEmpty {
            Section {
                ForEach(history, id: \.self) { h in
                    Button { query = h } label: {
                        HStack(spacing: 10) {
                            Icon("History", size: 18).foregroundStyle(.secondary)
                            Text(h).font(.seed(15))
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { idx in
                    var h = history
                    h.remove(atOffsets: idx)
                    historyRaw = h.joined(separator: "\n")
                }
            } header: {
                HStack {
                    Text("最近の検索")
                    Spacer()
                    Button("消去") { withAnimation(.snappy) { historyRaw = "" } }
                        .font(.seed(13, .bold))
                }
            }
        }
        Section("科目から探す") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(subjects) { s in
                        NavigationLink(value: s) {
                            HStack(spacing: 6) {
                                SubjectDot(color: s.color)
                                Text(s.label).font(.seed(13, .bold))
                            }
                            .padding(.horizontal, 12)
                            .frame(minHeight: 36)
                            .background(Capsule().fill(s.color.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        }
        Section("最近追加した課題") {
            ForEach(tasks.sorted { $0.createdAt > $1.createdAt }.prefix(5)) { taskRow($0) }
        }
        if !memos.isEmpty {
            Section("最近のメモ") {
                ForEach(memos.prefix(3)) { memoRow($0) }
            }
        }
    }

    // MARK: 結果

    @ViewBuilder
    private func results(_ q: String) -> some View {
        let ts = (scope == .all || scope == .tasks) ? tasks.filter { match($0, q) } : []
        let ms = (scope == .all || scope == .memos) ? memos.filter { m in has(m.text, q) || has(m.subject?.name, q) } : []
        let es = (scope == .all || scope == .tests) ? entries.filter { e in
            has(e.scope, q) || has(e.memo, q) || has(e.subject?.name, q) || has(e.exam?.name, q)
        } : []
        if ts.isEmpty && ms.isEmpty && es.isEmpty {
            ContentUnavailableView.search(text: q)
        }
        if !ts.isEmpty {
            Section("課題 \(ts.count)") { ForEach(ts) { taskRow($0) } }
        }
        if !ms.isEmpty {
            Section("メモ \(ms.count)") { ForEach(ms) { memoRow($0) } }
        }
        if !es.isEmpty {
            Section("テスト \(es.count)") {
                ForEach(es) { e in
                    Button { editingEntry = e } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                SubjectDot(color: e.subject?.color ?? .gray)
                                Text("\(e.exam?.name ?? "テスト") ・ \(e.subject?.label ?? "")").font(.seed(15, .bold))
                            }
                            if !e.scope.isEmpty {
                                Text(e.scope).font(.seed(12)).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func has(_ s: String?, _ q: String) -> Bool {
        guard let s else { return false }
        return s.localizedStandardContains(q)
    }

    private func match(_ t: TaskItem, _ q: String) -> Bool {
        has(t.title, q) || has(t.memo, q) || has(t.subject?.name, q) || has(t.subject?.short, q)
            || has(t.place, q) || (t.subtasks ?? []).contains { has($0.title, q) }
    }

    private func taskRow(_ t: TaskItem) -> some View {
        Button { selected = t } label: {
            HStack(spacing: 10) {
                SubjectDot(color: t.subject?.color ?? .gray)
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.title).font(.seed(15, .bold)).lineLimit(1)
                    Text("\(t.subject?.label ?? "科目なし") ・ \(t.status.label)").font(.seed(12)).foregroundStyle(.secondary)
                }
                Spacer()
                if t.isOpen {
                    Text(D.dueLabel(t.due)).font(.seed(12, .bold)).foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func memoRow(_ m: Memo) -> some View {
        Button { editingMemo = m } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    SubjectDot(color: m.subject?.color ?? .gray)
                    Text(m.subject?.label ?? "メモ").font(.seed(12, .bold)).foregroundStyle(.secondary)
                    Spacer()
                    Text(D.md(m.createdAt)).font(.seed(11)).foregroundStyle(.secondary)
                }
                Text(m.text).font(.seed(15)).lineLimit(3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
