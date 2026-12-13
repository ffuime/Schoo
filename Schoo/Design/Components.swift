import SwiftUI

/// 区切り（箱にしない。余白だけで区切る）
struct CardModifier: ViewModifier {
    var tint: Color? = nil
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    func card(tint: Color? = nil, padding: CGFloat = 16) -> some View {
        modifier(CardModifier(tint: tint, padding: padding))
    }
}

/// セクションどうしの区切り線
struct SectionRule: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.07))
            .frame(height: 1)
            .padding(.vertical, 4)
    }
}

/// 畳める見出し。開いているときは ›、畳んでいるときは ⌄（回転でアニメーション）
struct FoldHeader: View {
    let title: String
    var icon: String? = nil
    var count: Int? = nil
    var tint: Color = .primary
    var size: CGFloat = 19
    @Binding var open: Bool

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) { open.toggle() }
        } label: {
            HStack(spacing: 8) {
                if let icon {
                    Icon(icon, filled: true, size: 20)
                }
                Text(title)
                    .font(.seed(size, .heavy))
                if let count {
                    Text("\(count)件")
                        .font(.seed(13, .bold))
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 8)
                Icon("ChevronDown", size: 18)
                    .rotationEffect(.degrees(open ? -90 : 0))
                    .foregroundStyle(.tertiary)
            }
            .foregroundStyle(tint)
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(open ? "開いています" : "閉じています")
        .sensoryFeedback(.selection, trigger: open)
    }
}

/// 見出しと中身。開け閉めは高さと透明度でアニメーションする。
/// 状態は手元に持ち、保存先（AppStorage など）へは後から書く。
struct FoldSection<Content: View>: View {
    let title: String
    var icon: String? = nil
    var count: Int? = nil
    var tint: Color = .primary
    var size: CGFloat = 19
    @Binding var open: Bool
    @ViewBuilder var content: () -> Content
    @State private var shown: Bool?

    var body: some View {
        let isOpen = shown ?? open
        VStack(alignment: .leading, spacing: 4) {
            FoldHeader(title: title, icon: icon, count: count, tint: tint, size: size, open: Binding(
                get: { isOpen },
                set: { v in
                    shown = v
                    DispatchQueue.main.async { open = v }
                }))
            if isOpen {
                VStack(alignment: .leading, spacing: 4) { content() }
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: -8)),
                        removal: .opacity.combined(with: .offset(y: -4))))
            }
        }
        .clipped()
    }
}

/// チェックボックス
struct CheckBox: View {
    let on: Bool
    var size: CGFloat = 24

    var body: some View {
        ZStack {
            if on {
                Icon("TickSquare", filled: true, size: size + 2)
                    .foregroundStyle(Color.primary)
                    .transition(.scale.combined(with: .opacity))
            } else {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.secondary.opacity(0.6), lineWidth: 2)
                    .frame(width: size - 3, height: size - 3)
            }
        }
        .frame(width: size + 2, height: size + 2)
        .animation(.snappy(duration: 0.2), value: on)
    }
}

/// 科目の色の点
struct SubjectDot: View {
    let color: Color
    var size: CGFloat = 8
    var body: some View {
        Circle().fill(color).frame(width: size, height: size)
    }
}

/// 絞り込みチップ
struct Chip: View {
    let title: String
    var color: Color? = nil
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let color { SubjectDot(color: color) }
                Text(title).font(.seed(13, .bold))
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .foregroundStyle(selected ? Color(.systemBackground) : Color.primary)
            .background(Capsule().fill(selected ? Color.primary : Color.well))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// 何もないとき
struct EmptyNote: View {
    let icon: String
    let title: String
    var message: String = ""

    var body: some View {
        VStack(spacing: 8) {
            Icon(icon, size: 44).foregroundStyle(.tertiary)
            Text(title).font(.seed(17, .bold))
            if !message.isEmpty {
                Text(message).font(.seed(14)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }
}

/// 進み具合のバー
struct ProgressBar: View {
    let value: Double
    var color: Color = .brand
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule().fill(color).frame(width: g.size.width * max(0, min(1, value)))
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityValue("\(Int(max(0, min(1, value)) * 100))パーセント")
    }
}

/// 選択肢をダイアログ（アラート）で出すための項目
struct DialogChoice: Identifiable {
    let id = UUID()
    let title: String
    var role: ButtonRole? = nil
    let action: () -> Void
}

/// 選択肢のダイアログ
struct ChoiceDialog: Identifiable {
    let id = UUID()
    let title: String
    var message: String = ""
    let choices: [DialogChoice]
}

extension View {
    /// ポップオーバーではなく、中央のダイアログで選ばせる
    func choiceDialog(_ dialog: Binding<ChoiceDialog?>) -> some View {
        alert(dialog.wrappedValue?.title ?? "", isPresented: Binding(
            get: { dialog.wrappedValue != nil },
            set: { if !$0 { dialog.wrappedValue = nil } }), presenting: dialog.wrappedValue) { d in
            ForEach(d.choices) { c in
                Button(c.title, role: c.role) {
                    // ダイアログが閉じきってから次の画面を出す
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { c.action() }
                }
            }
            Button("やめる", role: .cancel) {}
        } message: { d in
            if !d.message.isEmpty { Text(d.message) }
        }
    }
}

// MARK: - シート上部のボタン（文字ではなくアイコン）

/// 閉じる・やめる（×）
struct CloseIconButton: View {
    let label: String
    let action: () -> Void

    init(_ label: String = "閉じる", action: @escaping () -> Void) {
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Icon("Xmark", size: 18)
        }
        .accessibilityLabel(label)
    }
}

/// 保存・追加・完了（✓）
struct ConfirmIconButton: View {
    let label: String
    let action: () -> Void

    init(_ label: String = "完了", action: @escaping () -> Void) {
        self.label = label
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Icon("Check", size: 20)
        }
        .buttonStyle(.glassProminent)
        .tint(Color.brand)
        .accessibilityLabel(label)
    }
}

// MARK: - 画面下のタブバー・タイマー・取り込みボタンのぶんの余白

extension EnvironmentValues {
    /// タブの中のスクロールの下に空ける高さ（RootView が入れる）
    @Entry var tabBottomInset: CGFloat = 0
}

/// スクロールの最後まで送ったとき、最後の行がタブバーやタイマーに隠れないように空ける
struct TabBottomInset: ViewModifier {
    @Environment(\.tabBottomInset) private var inset

    func body(content: Content) -> some View {
        content.contentMargins(.bottom, inset, for: .scrollContent)
    }
}

extension View {
    func tabBottomInset() -> some View { modifier(TabBottomInset()) }
}
