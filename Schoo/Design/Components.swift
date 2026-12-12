import SwiftUI

/// 白いカード
struct CardModifier: ViewModifier {
    var tint: Color? = nil
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.card)
                    .overlay {
                        if let tint {
                            RoundedRectangle(cornerRadius: 24, style: .continuous).fill(tint.opacity(0.07))
                        }
                    }
            }
    }
}

extension View {
    func card(tint: Color? = nil, padding: CGFloat = 16) -> some View {
        modifier(CardModifier(tint: tint, padding: padding))
    }
}

/// 畳める見出し。開いているときは ›、畳んでいるときは ⌄
struct FoldHeader: View {
    let title: String
    var icon: String? = nil
    var count: Int? = nil
    var tint: Color = .primary
    var size: CGFloat = 19
    @Binding var open: Bool

    var body: some View {
        Button {
            withAnimation(.snappy(duration: 0.25)) { open.toggle() }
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
                }
                Spacer(minLength: 8)
                Icon(open ? "ChevronRight" : "ChevronDown", size: 18)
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
            .background(Capsule().fill(selected ? Color.primary : Color.card))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(selected ? 0 : 0.1), lineWidth: 1))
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
