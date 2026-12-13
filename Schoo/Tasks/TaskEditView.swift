import SwiftUI
import SwiftData

/// 新しい課題の下書き
struct TaskDraft: Identifiable {
    let id = UUID()
    var kind: TaskKind = .task
    var title = ""
    var subject: Subject?
    var hasDue = true
    var due: Date = D.endOfDay(D.add(1))
    var est = 30
    var how = "紙で提出"
    var place = ""
    var memo = ""
    var imageData: Data?
    var ocrText = ""
    var rule: RepeatRule = .none
    /// AI が考えた手順（追加するとき「やること」になる）
    var steps: [String] = []
    var candidate: Candidate?

    init(kind: TaskKind = .task, title: String = "", subject: Subject? = nil, due: Date? = D.endOfDay(D.add(1))) {
        self.kind = kind
        self.title = title
        self.subject = subject
        self.hasDue = due != nil
        self.due = due ?? D.endOfDay(D.add(1))
        if kind == .todo { how = "" }
    }

    init(candidate c: Candidate, subjects: [Subject]) {
        self.init(kind: .task, title: c.title, subject: subjects.first { $0.name == c.subjectName }, due: c.due)
        imageData = c.imageData
        ocrText = c.ocrText
        if !c.how.isEmpty { how = c.how }
        if c.est > 0 { est = c.est }
        steps = c.stepList
        candidate = c
    }
}

struct TaskEditView: View {
    @State var draft: TaskDraft
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(ToastCenter.self) private var toast
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @State private var titleFocused = false
    @State private var emptyAlert = false

    init(draft: TaskDraft) {
        _draft = State(initialValue: draft)
    }

    static let quickDays = [0, 1, 3, 7]
    static func quickLabel(_ n: Int) -> String {
        switch n {
        case 0: return "今日"
        case 1: return "明日"
        case 7: return "1週間後"
        default: return "\(n)日後"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("種類", selection: $draft.kind) {
                        ForEach(TaskKind.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                Section {
                    InputField(draft.kind == .task ? "題名（例：数学ワーク P134〜140）" : "やること（例：古文単語を覚える）",
                               text: $draft.title, multiline: true, lines: 1...4, weight: .bold, focused: $titleFocused)
                    SubjectPicker(selection: $draft.subject, subjects: subjects)
                }
                Section {
                    Toggle("期限", isOn: $draft.hasDue.animation())
                    if draft.hasDue {
                        DatePicker("日時", selection: $draft.due)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Self.quickDays, id: \.self) { n in
                                    let d = D.endOfDay(D.add(n))
                                    Chip(title: Self.quickLabel(n), selected: D.sameDay(d, draft.due)) { draft.due = d }
                                }
                            }
                        }
                    }
                }
                Section {
                    Picker("予想時間", selection: $draft.est) {
                        ForEach([10, 15, 20, 30, 45, 60, 90, 120], id: \.self) { Text("\($0)分").tag($0) }
                    }
                    .pickerStyle(.menu)
                    if draft.kind == .task {
                        Picker("提出方法", selection: $draft.how) {
                            ForEach(TaskItem.hows, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.menu)
                        InputField("提出先（例：朝のSHR前に職員室）", text: $draft.place)
                    }
                    if draft.hasDue {
                        Picker("繰り返し", selection: $draft.rule) {
                            ForEach(RepeatRule.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.menu)
                    }
                } footer: {
                    if draft.rule != .none {
                        Text("提出済みにすると、次の回（\(draft.rule.label)）が自動で追加されます。")
                    }
                }
                if !draft.steps.isEmpty {
                    Section {
                        ForEach(Array(draft.steps.enumerated()), id: \.offset) { _, step in
                            Label(step, image: "CheckSquare").font(.seed(15))
                        }
                        .onDelete { draft.steps.remove(atOffsets: $0) }
                    } header: {
                        Text("やること（AIの案）")
                    } footer: {
                        Text("左にスワイプで消せます。追加すると、課題の「やること」になります。")
                    }
                }
                Section("メモ") {
                    InputField("メモ", text: $draft.memo, multiline: true, lines: 2...6)
                }
                if let data = draft.imageData, let img = UIImage(data: data) {
                    Section("元の画像") {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 260)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                if !draft.ocrText.isEmpty {
                    Section("読み取った文字") {
                        Text(draft.ocrText).font(.seed(13)).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                }
            }
            .navigationTitle(draft.candidate == nil ? (draft.kind == .task ? "課題を追加" : "ToDoを追加") : "直して追加")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseIconButton("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmIconButton("追加") { save() }
                }
            }
            .alert("題名を入れてください", isPresented: $emptyAlert) {
                Button("OK", role: .cancel) { titleFocused = true }
            }
            .onAppear { if draft.title.isEmpty { titleFocused = true } }
        }
    }

    private func save() {
        guard !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { emptyAlert = true; return }
        let t = TaskItem(title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines), kind: draft.kind,
                         subject: draft.subject, due: draft.hasDue ? draft.due : nil, est: draft.est)
        t.how = draft.kind == .task ? draft.how : ""
        t.place = draft.place
        t.memo = draft.memo
        t.imageData = draft.imageData
        t.rule = draft.hasDue ? draft.rule : .none
        context.insert(t)
        for (i, step) in draft.steps.enumerated() {
            let st = SubTask(title: step, order: i)
            context.insert(st)
            st.task = t
        }
        if let c = draft.candidate { context.delete(c) }
        toast.show("「\(t.title)」を追加しました")
        dismiss()
    }
}

/// 科目を選ぶ（メニュー）
struct SubjectPicker: View {
    @Binding var selection: Subject?
    let subjects: [Subject]

    var body: some View {
        Picker("科目", selection: $selection) {
            Text("なし").tag(Subject?.none)
            ForEach(Subject.grouped(subjects), id: \.group) { g in
                Section(g.group) {
                    ForEach(g.subjects) { s in
                        HStack(spacing: 8) {
                            SubjectDot(color: s.color)
                            Text(s.name)
                        }
                        .tag(Subject?.some(s))
                    }
                }
            }
        }
        .pickerStyle(.menu)
    }
}

/// 一行で追加
struct QuickAddView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(ToastCenter.self) private var toast
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @State private var text = ""
    @State private var focused = false

    var body: some View {
        let p = QuickParser.parse(text, subjects: subjects)
        NavigationStack {
            Form {
                Section {
                    InputField("明日 数学 p.32-35", text: $text, weight: .bold, returnKey: .done,
                               focused: $focused, onSubmit: save)
                } footer: {
                    Text("例：「金曜 英作文」「12/20 地学 レポート」「来週火曜 古典 単語テスト」")
                }
                if !text.trimmingCharacters(in: .whitespaces).isEmpty {
                    Section("こう追加します") {
                        LabeledContent("題名", value: p.title)
                        LabeledContent("科目") {
                            HStack(spacing: 6) {
                                if let s = p.subject { SubjectDot(color: s.color) }
                                Text(p.subject?.name ?? "なし")
                            }
                        }
                        LabeledContent("期限", value: p.due.map(D.mdw) ?? "なし")
                    }
                }
            }
            .navigationTitle("一行で追加")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseIconButton("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmIconButton("追加") { save() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { focused = true }
    }

    private func save() {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { focused = true; return }
        let p = QuickParser.parse(text, subjects: subjects)
        context.insert(TaskItem(title: p.title, subject: p.subject, due: p.due))
        toast.show("「\(p.title)」を追加しました")
        dismiss()
    }
}
