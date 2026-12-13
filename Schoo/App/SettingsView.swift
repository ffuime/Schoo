import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(ToastCenter.self) private var toast
    @Query private var tasks: [TaskItem]
    @Query private var subjects: [Subject]
    @AppStorage("saturdayClasses") private var saturday = false
    @AppStorage("remindEve") private var remindEve = true
    @AppStorage("remindMorning") private var remindMorning = true
    @AppStorage("remindEveMin") private var remindEveMin = 20 * 60
    @AppStorage("remindMorningMin") private var remindMorningMin = 7 * 60
    @AppStorage("appearance") private var appearance = Appearance.system.rawValue
    @AppStorage("timer.defaultMinutes") private var timerMinutes = 25
    @Query(sort: \Exam.start) private var exams: [Exam]
    @Query private var sessions: [StudySession]
    @State private var confirmDelete = false
    @AppStorage("ai.enabled") private var aiEnabled = true
    @AppStorage("ai.engine") private var aiEngine = AIEngine.device.rawValue
    @State private var keyInput = ""
    @State private var hasKey = Keychain.apiKey != nil

    private var aiFooter: String {
        guard aiEnabled else { return "取り込んだ画像は、端末内の文字認識（Vision）だけで読み取ります。" }
        if aiEngine == AIEngine.claude.rawValue {
            return "取り込んだ画像と読み取った文字を Anthropic の Claude に送って、課題を取り出します。使ったぶんだけ API の料金がかかります。キーはこの iPhone のキーチェーンにだけ保存されます。"
        }
        return "取り込んだ画像から課題を取り出したり、課題を小さな手順に分けたりします。端末内の Apple Intelligence を使うので、文字は端末の外に送られません。"
    }

    private func saveKey() {
        let k = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty else { return }
        Keychain.save(k)
        keyInput = ""
        hasKey = true
        toast.show("API キーを保存しました")
    }

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-"
        return "\(v)（\(b)）"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("外観") {
                    Picker("外観", selection: $appearance) {
                        ForEach(Appearance.allCases) { a in
                            Text(a == .system ? "自動" : a.label).tag(a.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                Section {
                    Toggle("土曜に授業がある", isOn: $saturday.animation())
                    NavigationLink("チャイムの時刻") { BellEditor() }
                } header: {
                    Text("時間割")
                } footer: {
                    Text("オフにすると、時間割と「今日」から土曜日を外します。")
                }
                Section("タイマー") {
                    Stepper("はじめの長さ　\(timerMinutes)分", value: $timerMinutes, in: 5...120, step: 5)
                }
                Section {
                    Toggle("期限の前日", isOn: $remindEve.animation())
                    if remindEve {
                        DatePicker("時刻", selection: minuteBinding($remindEveMin), displayedComponents: .hourAndMinute)
                    }
                    Toggle("期限の当日", isOn: $remindMorning.animation())
                    if remindMorning {
                        DatePicker("時刻", selection: minuteBinding($remindMorningMin), displayedComponents: .hourAndMinute)
                    }
                } header: {
                    Text("通知")
                } footer: {
                    Text("提出していない課題だけ通知します。")
                }
                Section {
                    Toggle("AIを使う", isOn: $aiEnabled.animation())
                    if aiEnabled {
                        Picker("AI", selection: $aiEngine.animation()) {
                            ForEach(AIEngine.allCases) { Text($0.label).tag($0.rawValue) }
                        }
                        .pickerStyle(.segmented)
                        if aiEngine == AIEngine.claude.rawValue {
                            if hasKey {
                                LabeledContent("API キー", value: "保存済み")
                                Button("キーを削除", role: .destructive) {
                                    Keychain.delete()
                                    hasKey = false
                                }
                            } else {
                                SecureField("API キー（sk-ant-…）", text: $keyInput)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .onSubmit(saveKey)
                                Button("キーを保存", action: saveKey)
                                    .disabled(keyInput.trimmingCharacters(in: .whitespaces).isEmpty)
                            }
                        }
                        if let why = AI.status(AIEngine(rawValue: aiEngine) ?? .device), !(aiEngine == AIEngine.claude.rawValue && !hasKey) {
                            Text(why).font(.seed(13)).foregroundStyle(Color.warn)
                        } else if aiEngine == AIEngine.device.rawValue || hasKey {
                            Label("使えます", image: "TickSquare").font(.seed(13, .bold)).foregroundStyle(Color.ok)
                        }
                    }
                } header: {
                    Text("AI")
                } footer: {
                    Text(aiFooter)
                }
                Section("データ") {
                    if subjects.isEmpty {
                        Button("サンプルデータを入れる") {
                            Seed.insertSample(context)
                            toast.show("サンプルデータを入れました")
                        }
                    }
                    ShareLink(item: exportText, preview: SharePreview("Schoo のデータ")) {
                        Label("データを書き出す（JSON）", image: "Export")
                    }
                    Button("すべてのデータを削除", role: .destructive) { confirmDelete = true }
                }
                Section("このアプリについて") {
                    LabeledContent("バージョン", value: version)
                    LabeledContent("フォント", value: "LINE Seed JP（SIL OFL 1.1）")
                    LabeledContent("アイコン", value: "Reicon（MIT）")
                    Text("Reicon の一部の図形は Solar Icons（CC BY 4.0）をもとにしています。")
                        .font(.seed(12))
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { ConfirmIconButton("完了") { dismiss() } }
            }
            .alert("すべてのデータを削除しますか？", isPresented: $confirmDelete) {
                Button("やめる", role: .cancel) {}
                Button("削除する", role: .destructive) {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        Seed.deleteAll(context)
                        toast.show("すべてのデータを削除しました")
                    }
                }
            } message: {
                Text("課題・テスト・時間割・メモがすべて消え、元に戻せません。")
            }
            .onChange(of: remindEve) { Reminders.refresh(tasks) }
            .onChange(of: remindMorning) { Reminders.refresh(tasks) }
            .onChange(of: remindEveMin) { Reminders.refresh(tasks) }
            .onChange(of: remindMorningMin) { Reminders.refresh(tasks) }
        }
        .preferredColorScheme((Appearance(rawValue: appearance) ?? .system).scheme)
    }

    private func minuteBinding(_ b: Binding<Int>) -> Binding<Date> {
        Binding(
            get: { D.at(.now, hour: b.wrappedValue / 60, minute: b.wrappedValue % 60) },
            set: { b.wrappedValue = D.minutes($0) })
    }

    /// バックアップ用の JSON
    private var exportText: String {
        let iso = ISO8601DateFormatter()
        func d(_ x: Date?) -> Any {
            if let x { return iso.string(from: x) }
            return NSNull()
        }
        func n(_ x: Double?) -> Any {
            if let x { return x }
            return NSNull()
        }
        let obj: [String: Any] = [
            "app": "Schoo",
            "exportedAt": iso.string(from: .now),
            "subjects": subjects.map { s -> [String: Any] in ["name": s.name, "short": s.short, "color": s.colorHex,
                                        "room": s.room, "teacher": s.teacher, "bring": s.bringList] },
            "tasks": tasks.filter { !$0.trashed }.map { t -> [String: Any] in
                ["title": t.title, "kind": t.kindRaw, "status": t.statusRaw, "subject": t.subject?.name ?? "",
                 "due": d(t.due), "estMinutes": t.estMinutes, "how": t.how, "place": t.place, "memo": t.memo,
                 "repeat": t.repeatRule, "submittedAt": d(t.submittedAt), "score": n(t.score),
                 "fullScore": t.fullScore, "subtasks": t.sortedSubtasks.map { x -> [String: Any] in ["title": x.title, "done": x.done] }]
            },
            "exams": exams.map { e -> [String: Any] in
                ["name": e.name, "start": d(e.start), "entries": e.sortedEntries.map { x -> [String: Any] in
                    ["subject": x.subject?.name ?? "", "date": d(x.date), "period": x.period, "scope": x.scope,
                     "totalPages": x.totalPages, "donePages": x.donePages, "score": n(x.score),
                     "fullScore": x.fullScore, "average": n(x.average), "memo": x.memo]
                }]
            },
            "study": sessions.map { x -> [String: Any] in
                ["title": x.title, "subject": x.subjectName, "start": d(x.start), "minutes": x.minutes]
            }
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }
}
