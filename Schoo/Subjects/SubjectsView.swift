import SwiftUI
import SwiftData

struct SubjectsView: View {
    @Environment(Router.self) private var router
    @Environment(\.modelContext) private var context
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @Query private var periods: [Period]
    @State private var showNew = false
    @State private var showBell = false
    @State private var path: [Subject] = []
    @State private var deleting: Subject?
    @AppStorage("periodCount") private var periodCount = 6

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                List {
                    TimetableCard(subjects: subjects, periods: periods, count: periodCount)
                        .id("top")
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 20, bottom: 28, trailing: 20))
                    if subjects.isEmpty {
                        EmptyNote(icon: "Book3", title: "科目がありません", message: "右上の＋から追加できます。")
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }
                    ForEach(Subject.grouped(subjects), id: \.group) { g in
                        Section {
                            ForEach(g.subjects) { s in
                                NavigationLink(value: s) { SubjectRow(subject: s) }
                                    .listRowBackground(Color.clear)
                                    .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        Button(role: .destructive) { deleting = s } label: {
                                            Label("削除", image: "Trash")
                                        }
                                    }
                            }
                        } header: {
                            Text(g.group)
                                .font(.seed(15, .heavy))
                                .foregroundStyle(Color.primary)
                                .padding(.top, 12)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .listSectionSpacing(20)
                .onChange(of: router.reselect[.subjects]) {
                    if path.isEmpty {
                        withAnimation(.snappy) { proxy.scrollTo("top", anchor: .top) }
                    } else {
                        path.removeAll()
                    }
                }
            }
            .background(Color.page)
            .navigationTitle("科目")
            .navigationSubtitle("\(subjects.count)科目 ・ 時間割はコマをタップして変更")
            .navigationDestination(for: Subject.self) { SubjectDetailView(subject: $0) }
            .onChange(of: path.count) { _, n in router.depth[.subjects] = n }
            .toolbar {
                // 2つ並ぶのでピル（グループ）にする
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { showBell = true } label: { Icon("ClockCircle", size: 22).foregroundStyle(Color.primary) }
                        .accessibilityLabel("チャイムの時刻")
                    Button { showNew = true } label: { Icon("Plus", size: 24).foregroundStyle(Color.primary) }
                        .accessibilityLabel("科目を追加")
                }
            }
        }
        .sheet(isPresented: $showNew) { SubjectEditView(subject: nil) }
        .alert("「\(deleting?.name ?? "")」を削除しますか？", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("削除する", role: .destructive) {
                if let s = deleting { withAnimation(.snappy) { context.delete(s) } }
                deleting = nil
            }
            Button("やめる", role: .cancel) { deleting = nil }
        } message: {
            Text("時間割からも外れます。課題とメモは「科目なし」で残ります。")
        }
        .sheet(isPresented: $showBell) {
            NavigationStack { BellEditor().closeButton() }
        }
    }
}

struct SubjectRow: View {
    let subject: Subject

    var body: some View {
        let open = subject.openTasks
        let next = (subject.examEntries ?? [])
            .compactMap { e -> Date? in
                guard let ex = e.exam, !ex.isOver() else { return nil }
                return e.date ?? ex.start
            }
            .min()
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 5).fill(subject.color).frame(width: 10, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(subject.name).font(.seed(16, .bold)).lineLimit(1)
                HStack(spacing: 8) {
                    if !subject.room.isEmpty { Text(subject.room) }
                    if let next { Text("テスト \(D.mdw(next))") }
                }
                .font(.seed(12))
                .foregroundStyle(.secondary)
            }
            Spacer()
            if !open.isEmpty {
                Text("未提出 \(open.count)")
                    .font(.seed(12, .bold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(subject.color.opacity(0.15)))
            }
        }
        .frame(minHeight: 54)
        .contentShape(Rectangle())
    }
}

// MARK: - 時間割

struct TimetableCard: View {
    let subjects: [Subject]
    let periods: [Period]
    let count: Int
    @Environment(\.modelContext) private var context
    @AppStorage("saturdayClasses") private var saturday = false

    private var days: [Int] {
        saturday ? [2, 3, 4, 5, 6, 7] : [2, 3, 4, 5, 6]
    }

    var body: some View {
        let today = D.weekday(.now)
        let bell = Bell.load()
        VStack(alignment: .leading, spacing: 10) {
            Text("時間割").font(.seed(19, .heavy))
            Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                GridRow {
                    Color.clear.frame(width: 30, height: 1)
                    ForEach(days, id: \.self) { wd in
                        Text(D.weekdays[wd - 1])
                            .font(.seed(13, .heavy))
                            .foregroundStyle(wd == today ? Color.brand : Color.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                ForEach(1...max(1, count), id: \.self) { i in
                    GridRow {
                        VStack(spacing: 0) {
                            Text("\(i)").font(.seed(13, .bold))
                            if i <= bell.count {
                                Text(D.hm(bell[i - 1].start)).font(.seed(8)).foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 30)
                        ForEach(days, id: \.self) { wd in
                            cell(wd, i, today: wd == today)
                        }
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: periods.map { $0.subject?.name ?? "" })
    }

    private func cell(_ wd: Int, _ i: Int, today: Bool) -> some View {
        let p = periods.first { $0.weekday == wd && $0.index == i }
        let s = p?.subject
        return Menu {
            ForEach(Subject.grouped(subjects), id: \.group) { g in
                Section(g.group) {
                    ForEach(g.subjects) { x in
                        Button {
                            assign(wd, i, x)
                        } label: {
                            if x == s { Label(x.name, image: "Check") } else { Text(x.name) }
                        }
                    }
                }
            }
            if s != nil {
                Divider()
                Button("空きにする", role: .destructive) { assign(wd, i, nil) }
            }
        } label: {
            Text(s?.label ?? "")
                .font(.seed(11, .bold))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.primary)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(s.map { $0.color.opacity(0.18) } ?? Color.primary.opacity(0.04))
                }
                .overlay {
                    if today {
                        RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.brand.opacity(0.5), lineWidth: 1.5)
                    }
                }
        }
        .menuStyle(.button)
        .buttonStyle(PressScale())
        .accessibilityLabel("\(D.weekdays[wd - 1])曜\(i)限、\(s?.name ?? "空き")")
    }

    private func assign(_ wd: Int, _ i: Int, _ s: Subject?) {
        withAnimation(.snappy) {
            if let p = periods.first(where: { $0.weekday == wd && $0.index == i }) {
                if let s { p.subject = s } else { context.delete(p) }
            } else if let s {
                context.insert(Period(weekday: wd, index: i, subject: s))
            }
        }
    }
}

// MARK: - チャイムの時刻

struct BellEditor: View {
    @State private var slots = Bell.load()
    @AppStorage("periodCount") private var count = 6

    var body: some View {
        Form {
            Section {
                Stepper("1日のコマ数　\(count)", value: $count, in: 4...7)
            }
            Section("時刻") {
                ForEach(0..<min(count, slots.count), id: \.self) { i in
                    HStack {
                        Text("\(i + 1)限").font(.seed(15, .bold)).frame(width: 40, alignment: .leading)
                        Spacer()
                        DatePicker("\(i + 1)限の始まり", selection: bind(i, start: true), displayedComponents: .hourAndMinute)
                            .labelsHidden()
                        Text("〜")
                        DatePicker("\(i + 1)限の終わり", selection: bind(i, start: false), displayedComponents: .hourAndMinute)
                            .labelsHidden()
                    }
                }
            }
        }
        .navigationTitle("チャイムの時刻")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: slots) { _, v in Bell.save(v) }
    }

    private func bind(_ i: Int, start: Bool) -> Binding<Date> {
        Binding(
            get: {
                let m = start ? slots[i].start : slots[i].end
                return D.at(.now, hour: m / 60, minute: m % 60)
            },
            set: {
                if start { slots[i].start = D.minutes($0) } else { slots[i].end = D.minutes($0) }
            })
    }
}

extension View {
    /// シートに「完了」を付ける
    func closeButton() -> some View {
        modifier(CloseButton())
    }
}

struct CloseButton: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .confirmationAction) { ConfirmIconButton("完了") { dismiss() } }
        }
    }
}

// MARK: - 科目の編集

struct SubjectEditView: View {
    let subject: Subject?
    /// 削除できるとき（詳細画面から開いたとき）だけ渡す
    var onDelete: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @State private var name = ""
    @State private var short = ""
    @State private var color = Color.brand
    @State private var room = ""
    @State private var teacher = ""
    @State private var bring = ""
    @State private var group = ""
    @State private var newGroup = false
    @State private var confirmDelete = false
    @State private var emptyAlert = false

    private static let newTag = "__new__"

    /// よく使う教科と、すでに使っている教科
    private var allGroups: [String] {
        var out = Subject.standardGroups
        for s in subjects where !s.group.isEmpty && !out.contains(s.group) { out.append(s.group) }
        if !group.isEmpty && !newGroup && !out.contains(group) { out.append(group) }
        return out
    }

    private var groupChoice: Binding<String> {
        Binding(
            get: { newGroup ? Self.newTag : group },
            set: { v in
                withAnimation(.snappy) {
                    if v == Self.newTag {
                        newGroup = true
                        group = ""
                    } else {
                        newGroup = false
                        group = v
                    }
                }
            })
    }

    static let palette = ["2F6BFF", "8B6CF2", "F5B400", "FF7A00", "22A447", "F0263A", "E0457B", "0EA5A5", "6B7280", "8D6E63"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    InputField("科目名（例：数学II）", text: $name)
                    InputField("略称（例：数II）", text: $short)
                }
                Section {
                    Picker("教科", selection: groupChoice) {
                        Text("未設定").tag("")
                        ForEach(allGroups, id: \.self) { Text($0).tag($0) }
                        Divider()
                        Text("新しい教科を作る…").tag(Self.newTag)
                    }
                    .pickerStyle(.menu)
                    if newGroup {
                        InputField("教科名（例：国語）", text: $group)
                    }
                } footer: {
                    Text("「国語」に「論理国語」「古典探究」のように、科目を教科ごとにまとめます。")
                }
                Section("色") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                        ForEach(Self.palette, id: \.self) { h in
                            let on = color.hexString == h
                            Button { color = Color(hex: h) } label: {
                                Circle().fill(Color(hex: h))
                                    .frame(width: 36, height: 36)
                                    .overlay(Circle().strokeBorder(Color.primary, lineWidth: on ? 3 : 0).padding(-4))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("色 \(h)")
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 6)
                    ColorPicker("ほかの色", selection: $color, supportsOpacity: false)
                }
                Section {
                    InputField("教室（例：3-2 教室）", text: $room)
                    InputField("先生", text: $teacher)
                }
                Section {
                    InputField("1行に1つ（例：体操服）", text: $bring, multiline: true, lines: 2...6)
                } header: {
                    Text("いつもの持ち物")
                } footer: {
                    Text("この科目がある日の持ち物に、候補として出ます。")
                }
                if subject != nil && onDelete != nil {
                    Section {
                        Button("この科目を削除", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(subject == nil ? "科目を追加" : "科目を編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { CloseIconButton("やめる") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmIconButton("保存") { save() }
                }
            }
            .alert("科目名を入れてください", isPresented: $emptyAlert) {
                Button("OK", role: .cancel) {}
            }
            .alert("この科目を削除しますか？", isPresented: $confirmDelete) {
                Button("削除する", role: .destructive) {
                    dismiss()
                    onDelete?()
                }
                Button("やめる", role: .cancel) {}
            } message: {
                Text("時間割からも外れます。課題とメモは「科目なし」で残ります。")
            }
            .onAppear {
                guard let s = subject else { return }
                name = s.name
                short = s.short
                color = s.color
                room = s.room
                teacher = s.teacher
                bring = s.bring
                group = s.group
            }
        }
    }

    private func save() {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { emptyAlert = true; return }
        let s: Subject
        if let subject {
            s = subject
        } else {
            s = Subject(name: "", colorHex: "7C5CF0", order: (subjects.map(\.order).max() ?? -1) + 1)
            context.insert(s)
        }
        s.name = name.trimmingCharacters(in: .whitespaces)
        s.short = short.trimmingCharacters(in: .whitespaces)
        s.colorHex = color.hexString
        s.room = room
        s.teacher = teacher
        s.bring = bring
        s.group = group.trimmingCharacters(in: .whitespaces)
        dismiss()
    }
}
