import SwiftUI
import SwiftData

struct SubjectDetailView: View {
    @Bindable var subject: Subject
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var selected: TaskItem?
    @State private var draft: TaskDraft?
    @State private var newMemo = false
    @State private var editingMemo: Memo?
    @State private var editingEntry: ExamEntry?
    @State private var showEdit = false
    @State private var dialog: ChoiceDialog?

    var body: some View {
        let open = subject.openTasks
        let memos = (subject.memos ?? []).sorted { $0.createdAt > $1.createdAt }
        let entries = (subject.examEntries ?? []).sorted { ($0.exam?.start ?? .distantPast) > ($1.exam?.start ?? .distantPast) }
        let slots = (subject.periods ?? []).sorted { ($0.weekday, $0.index) < ($1.weekday, $1.index) }
        List {
            Section {
                HStack(spacing: 14) {
                    RoundedRectangle(cornerRadius: 8).fill(subject.color).frame(width: 14, height: 48)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(subject.name).font(.seed(22, .heavy))
                        Text([subject.room, subject.teacher.isEmpty ? "" : "\(subject.teacher) 先生"]
                            .filter { !$0.isEmpty }.joined(separator: " ・ "))
                            .font(.seed(13))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
                if !slots.isEmpty {
                    Text(slots.map { "\(D.weekdays[$0.weekday - 1])\($0.index)" }.joined(separator: "・"))
                        .font(.seed(13, .bold))
                        .foregroundStyle(.secondary)
                }
                if !subject.bringList.isEmpty {
                    LabeledContent("いつもの持ち物", value: subject.bringList.joined(separator: "、"))
                        .font(.seed(14))
                }
                let done = (subject.tasks ?? []).filter { !$0.isOpen && !$0.trashed }
                if !done.isEmpty {
                    let onTime = done.filter(\.submittedOnTime).count
                    LabeledContent("提出した課題", value: "\(done.count)件（期限内 \(onTime)件）")
                        .font(.seed(14))
                }
            }

            Section {
                if open.isEmpty {
                    Text("未提出の課題はありません").font(.seed(14)).foregroundStyle(.secondary)
                }
                ForEach(open) { t in
                    Button { selected = t } label: {
                        HStack {
                            if t.kind == .todo { Icon("ListCheck", size: 16).foregroundStyle(Color.brand) }
                            Text(t.title).font(.seed(15, .bold)).lineLimit(1)
                            Spacer()
                            Text(D.dueLabel(t.due))
                                .font(.seed(13, .bold))
                                .foregroundStyle((t.dueOffset() ?? 1) < 0 ? Color.danger : Color.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("未提出の課題 \(open.count)")
            }

            Section {
                ForEach(memos) { m in
                    Button { editingMemo = m } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(m.text).font(.seed(15)).lineLimit(4)
                            Text(D.mdw(m.createdAt)).font(.seed(11)).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { idx in for i in idx { context.delete(memos[i]) } }
                Button { newMemo = true } label: { Label("メモを追加", image: "AddCircle") }
            } header: {
                Text("メモ")
            }

            if !entries.isEmpty {
                Section("テスト") {
                    ForEach(entries) { e in
                        Button { editingEntry = e } label: {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(e.exam?.name ?? "テスト").font(.seed(15, .bold))
                                    if !e.scope.isEmpty {
                                        Text(e.scope).font(.seed(12)).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                }
                                Spacer()
                                if let s = e.score {
                                    Text("\(Int(s))/\(Int(e.fullScore))").font(.seed(15, .heavy))
                                } else if e.totalPages > 0 {
                                    Text("\(Int(e.progress * 100))%").font(.seed(13, .bold)).foregroundStyle(.secondary)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(subject.label)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // 2つ並ぶのでピル（グループ）にする
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showEdit = true } label: { Icon("Edit", size: 22).foregroundStyle(Color.primary) }
                    .accessibilityLabel("科目を編集")
                Button {
                    dialog = ChoiceDialog(title: "\(subject.name)に追加", choices: [
                        DialogChoice(title: "課題") { draft = TaskDraft(kind: .task, subject: subject) },
                        DialogChoice(title: "ToDo") { draft = TaskDraft(kind: .todo, subject: subject) },
                        DialogChoice(title: "メモ") { newMemo = true }
                    ])
                } label: {
                    Icon("Plus", size: 24).foregroundStyle(Color.primary)
                }
                .accessibilityLabel("追加")
            }
        }
        .choiceDialog($dialog)
        .sheet(item: $selected) { TaskDetailView(task: $0) }
        .sheet(item: $draft) { TaskEditView(draft: $0) }
        .sheet(isPresented: $newMemo) { MemoEditView(subject: subject) }
        .sheet(item: $editingMemo) { MemoEditView(subject: subject, memo: $0) }
        .sheet(item: $editingEntry) { EntryEditView(entry: $0) }
        .sheet(isPresented: $showEdit) {
            SubjectEditView(subject: subject) {
                let target = subject
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { context.delete(target) }
            }
        }
    }
}
