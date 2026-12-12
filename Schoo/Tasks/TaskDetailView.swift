import SwiftUI
import SwiftData

/// 課題の詳細（そのまま編集できる）
struct TaskDetailView: View {
    @Bindable var task: TaskItem
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(ToastCenter.self) private var toast
    @Environment(FocusTimer.self) private var timer
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @State private var newSub = ""
    @State private var showImage = false
    @State private var subCount = 0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 8) {
                        if let s = task.subject {
                            HStack(spacing: 6) {
                                SubjectDot(color: s.color)
                                Text(s.name).font(.seed(12, .bold))
                            }
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Capsule().fill(s.color.opacity(0.12)))
                        }
                        Text(task.kind.label)
                            .font(.seed(12, .bold))
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Capsule().fill(Color.primary.opacity(0.06)))
                    }
                    TextField("題名", text: $task.title, axis: .vertical)
                        .font(.seed(20, .heavy))
                    if task.due != nil {
                        Text(dueText)
                            .font(.seed(14, .bold))
                            .foregroundStyle(isLate ? Color.danger : Color.secondary)
                    }
                }

                Section {
                    Picker("状態", selection: Binding(get: { task.status }, set: { s in withAnimation { task.status = s } })) {
                        ForEach(TaskStatus.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                if task.status == .returned {
                    Section("点数") {
                        HStack {
                            TextField("点数", text: numberBinding(\.score))
                                .keyboardType(.decimalPad)
                                .font(.seed(22, .heavy))
                            Text("/")
                            TextField("満点", text: Binding(
                                get: { Self.fmt(task.fullScore) },
                                set: { if let v = Double($0), v > 0 { task.fullScore = v } }))
                                .keyboardType(.decimalPad)
                                .frame(width: 70)
                            Text("点")
                        }
                    }
                }

                Section {
                    Toggle("期限", isOn: Binding(
                        get: { task.due != nil },
                        set: { task.due = $0 ? D.endOfDay(D.add(1)) : nil }).animation())
                    if task.due != nil {
                        DatePicker("期限", selection: Binding(get: { task.due ?? .now }, set: { task.due = $0 }))
                    }
                    SubjectPicker(selection: $task.subject, subjects: subjects)
                    Picker("予想時間", selection: $task.estMinutes) {
                        ForEach([10, 15, 20, 30, 45, 60, 90, 120], id: \.self) { Text("\($0)分").tag($0) }
                    }
                    .pickerStyle(.navigationLink)
                    if task.kind == .task {
                        Picker("提出方法", selection: $task.how) {
                            Text("未設定").tag("")
                            ForEach(TaskItem.hows, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.navigationLink)
                        TextField("提出先", text: $task.place)
                    }
                    if task.due != nil {
                        Picker("繰り返し", selection: Binding(get: { task.rule }, set: { task.rule = $0 })) {
                            ForEach(RepeatRule.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.navigationLink)
                    }
                    if let s = task.submittedAt {
                        LabeledContent("提出日") {
                            HStack(spacing: 6) {
                                Text(D.mdw(s))
                                Text(task.submittedOnTime ? "期限内" : "遅れ")
                                    .font(.seed(12, .bold))
                                    .foregroundStyle(task.submittedOnTime ? Color.ok : Color.danger)
                            }
                        }
                    }
                }

                Section {
                    ForEach(task.sortedSubtasks) { st in
                        Button {
                            withAnimation(.snappy) {
                                st.done.toggle()
                                if task.status == .todo { task.status = .doing }
                            }
                        } label: {
                            HStack(spacing: 10) {
                                CheckBox(on: st.done)
                                Text(st.title).strikethrough(st.done).foregroundStyle(st.done ? .secondary : .primary)
                            }
                        }
                        .buttonStyle(.plain)
                        .sensoryFeedback(.selection, trigger: st.done)
                    }
                    .onDelete { idx in
                        let s = task.sortedSubtasks
                        for i in idx { context.delete(s[i]) }
                    }
                    HStack(spacing: 10) {
                        Icon("Plus", size: 20).foregroundStyle(.secondary).frame(width: 26)
                        TextField("やることを追加", text: $newSub).submitLabel(.done).onSubmit(addSub)
                    }
                } header: {
                    let p = task.subtaskProgress
                    Text(p.total > 0 ? "やること \(p.done)/\(p.total)" : "やること")
                }

                Section("メモ") {
                    TextField("メモ", text: $task.memo, axis: .vertical).lineLimit(2...8)
                }

                if let data = task.imageData, let img = UIImage(data: data) {
                    Section("元の画像") {
                        Button { showImage = true } label: {
                            Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 220)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Section {
                    if task.isOpen {
                        Button {
                            timer.start(name: task.title, subject: task.subject?.name ?? "", minutes: task.estMinutes)
                            if task.status == .todo { task.status = .doing }
                            toast.show("「\(task.title)」のタイマーを開始しました")
                            dismiss()
                        } label: { Label("タイマーを開始（\(task.estMinutes)分）", image: "Stopwatch") }
                        Button {
                            TaskActions.submit(task, toast: toast, context: context)
                            dismiss()
                        } label: { Label("提出済みにする", image: "TickSquare") }
                    } else {
                        Button {
                            withAnimation { task.status = .todo }
                        } label: { Label("未提出に戻す", image: "Undo") }
                    }
                    Button {
                        TaskActions.duplicate(task, context: context, toast: toast)
                        dismiss()
                    } label: { Label("複製", image: "Copy") }
                    Button(role: .destructive) {
                        TaskActions.trash(task, toast: toast)
                        dismiss()
                    } label: { Label("削除", image: "Trash") }
                }
            }
            .navigationTitle(task.kind.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完了") { dismiss() } }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: subCount)
        .fullScreenCover(isPresented: $showImage) {
            if let data = task.imageData, let img = UIImage(data: data) {
                ImageViewer(image: img)
            }
        }
    }

    private var isLate: Bool {
        task.isOpen && (task.dueOffset() ?? 1) < 0
    }

    private var dueText: String {
        guard let due = task.due else { return "" }
        var s = D.mdw(due)
        if let t = D.timeIfSet(due) { s += " " + t }
        if task.isOpen { s += " ・ " + D.dueLabel(due) }
        return s
    }

    private static func fmt(_ v: Double) -> String {
        v.rounded() == v ? String(Int(v)) : String(v)
    }

    private func numberBinding(_ kp: ReferenceWritableKeyPath<TaskItem, Double?>) -> Binding<String> {
        Binding(
            get: { task[keyPath: kp].map(Self.fmt) ?? "" },
            set: { task[keyPath: kp] = Double($0) })
    }

    private func addSub() {
        let t = newSub.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        let st = SubTask(title: t, order: (task.subtasks ?? []).count)
        withAnimation(.snappy) {
            context.insert(st)
            st.task = task
        }
        subCount += 1
        newSub = ""
    }
}

/// 画像を大きく見る
struct ImageViewer: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
            }
            .gesture(MagnifyGesture().onChanged { scale = max(1, min(4, $0.magnification)) })
            .onTapGesture(count: 2) { withAnimation { scale = scale > 1 ? 1 : 2 } }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("閉じる") { dismiss() } }
            }
        }
    }
}
