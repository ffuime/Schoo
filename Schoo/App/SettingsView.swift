import SwiftUI
import SwiftData

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(ToastCenter.self) private var toast
    @Query private var tasks: [TaskItem]
    @Query private var subjects: [Subject]
    @AppStorage("remindEve") private var remindEve = true
    @AppStorage("remindMorning") private var remindMorning = true
    @State private var confirmDelete = false

    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "-"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "-"
        return "\(v)（\(b)）"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("時間割") {
                    NavigationLink("チャイムの時刻") { BellEditor() }
                }
                Section {
                    Toggle("期限の前日 20:00", isOn: $remindEve)
                    Toggle("期限の当日 7:00", isOn: $remindMorning)
                } header: {
                    Text("通知")
                } footer: {
                    Text("提出していない課題だけ通知します。")
                }
                Section {
                    LabeledContent("読み取り", value: "端末内（Vision）")
                    LabeledContent("AIで解析", value: "次のバージョンで対応")
                } header: {
                    Text("スクショの取り込み")
                } footer: {
                    Text("画像と読み取った文字は端末の外に送られません。")
                }
                Section("データ") {
                    if subjects.isEmpty {
                        Button("サンプルデータを入れる") {
                            Seed.insertSample(context)
                            toast.show("サンプルデータを入れました")
                        }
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
                ToolbarItem(placement: .confirmationAction) { Button("完了") { dismiss() } }
            }
            .confirmationDialog("すべてのデータを削除しますか？", isPresented: $confirmDelete, titleVisibility: .visible) {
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
        }
    }
}
