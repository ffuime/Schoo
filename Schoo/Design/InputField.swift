import SwiftUI
import UIKit

/// 日本語入力（変換中の文字）を壊さない入力欄。
///
/// SwiftUI の TextField は、変換中に画面が描き直されると、入力欄の文字を上書きして
/// 1 文字目が確定してしまうことがある。ここでは UIKit の入力欄を使い、
/// 変換中（markedTextRange があるあいだ）は外から文字を書き換えないようにしている。
struct InputField: View {
    let placeholder: String
    @Binding var text: String
    var multiline = false
    var lines: ClosedRange<Int> = 1...1
    var size: CGFloat = 17
    var weight: SeedWeight = .regular
    var alignment: NSTextAlignment = .natural
    var color: UIColor = .label
    var keyboard: UIKeyboardType = .default
    var returnKey: UIReturnKeyType = .default
    var focused: Binding<Bool>? = nil
    var onSubmit: (() -> Void)? = nil

    init(_ placeholder: String, text: Binding<String>, multiline: Bool = false, lines: ClosedRange<Int> = 1...1,
         size: CGFloat = 17, weight: SeedWeight = .regular, alignment: NSTextAlignment = .natural,
         color: UIColor = .label, keyboard: UIKeyboardType = .default, returnKey: UIReturnKeyType = .default,
         focused: Binding<Bool>? = nil, onSubmit: (() -> Void)? = nil) {
        self.placeholder = placeholder
        self._text = text
        self.multiline = multiline
        self.lines = lines
        self.size = size
        self.weight = weight
        self.alignment = alignment
        self.color = color
        self.keyboard = keyboard
        self.returnKey = returnKey
        self.focused = focused
        self.onSubmit = onSubmit
    }

    var body: some View {
        Group {
            if multiline {
                IMETextView(placeholder: placeholder, text: $text, lines: lines, font: font, alignment: alignment,
                            color: color, focused: focused)
            } else {
                IMETextField(placeholder: placeholder, text: $text, font: font, alignment: alignment, color: color,
                             keyboard: keyboard, returnKey: returnKey, focused: focused, onSubmit: onSubmit)
                    .frame(minHeight: font.lineHeight + 8)
            }
        }
        .accessibilityLabel(placeholder)
    }

    private var font: UIFont {
        let base = UIFont(name: weight.postScript, size: size) ?? .systemFont(ofSize: size)
        return UIFontMetrics(forTextStyle: .body).scaledFont(for: base)
    }
}

/// 1 行の入力欄
struct IMETextField: UIViewRepresentable {
    let placeholder: String
    @Binding var text: String
    let font: UIFont
    let alignment: NSTextAlignment
    let color: UIColor
    let keyboard: UIKeyboardType
    let returnKey: UIReturnKeyType
    let focused: Binding<Bool>?
    let onSubmit: (() -> Void)?

    func makeUIView(context: Context) -> UITextField {
        let tf = UITextField()
        tf.delegate = context.coordinator
        tf.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        tf.setContentHuggingPriority(.defaultLow, for: .horizontal)
        tf.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tf.adjustsFontForContentSizeCategory = true
        tf.clearButtonMode = .never
        tf.text = text
        return tf
    }

    func updateUIView(_ tf: UITextField, context: Context) {
        context.coordinator.parent = self
        tf.font = font
        tf.textColor = color
        tf.textAlignment = alignment
        tf.keyboardType = keyboard
        tf.returnKeyType = returnKey
        tf.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [
            .font: font, .foregroundColor: color.withAlphaComponent(0.35)
        ])
        // 変換中は書き換えない（ここで書き換えると 1 文字目が確定してしまう）
        if tf.markedTextRange == nil, tf.text != text {
            tf.text = text
        }
        if let focused {
            if focused.wrappedValue, !tf.isFirstResponder {
                DispatchQueue.main.async { tf.becomeFirstResponder() }
            } else if !focused.wrappedValue, tf.isFirstResponder {
                DispatchQueue.main.async { tf.resignFirstResponder() }
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: IMETextField
        init(_ parent: IMETextField) { self.parent = parent }

        @objc func changed(_ tf: UITextField) {
            let v = tf.text ?? ""
            if parent.text != v { parent.text = v }
        }

        func textFieldDidBeginEditing(_ tf: UITextField) {
            if parent.focused?.wrappedValue == false { parent.focused?.wrappedValue = true }
        }

        func textFieldDidEndEditing(_ tf: UITextField) {
            changed(tf)
            if parent.focused?.wrappedValue == true { parent.focused?.wrappedValue = false }
        }

        func textFieldShouldReturn(_ tf: UITextField) -> Bool {
            if let s = parent.onSubmit {
                changed(tf)
                s()
            } else {
                tf.resignFirstResponder()
            }
            return false
        }
    }
}

/// 複数行の入力欄（行数に合わせて高さが伸びる）
struct IMETextView: UIViewRepresentable {
    let placeholder: String
    @Binding var text: String
    let lines: ClosedRange<Int>
    let font: UIFont
    let alignment: NSTextAlignment
    let color: UIColor
    let focused: Binding<Bool>?

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.delegate = context.coordinator
        tv.backgroundColor = .clear
        tv.textContainerInset = UIEdgeInsets(top: 4, left: 0, bottom: 4, right: 0)
        tv.textContainer.lineFragmentPadding = 0
        tv.isScrollEnabled = false
        tv.adjustsFontForContentSizeCategory = true
        tv.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tv.text = text

        let ph = UILabel()
        ph.tag = 99
        ph.numberOfLines = 0
        ph.translatesAutoresizingMaskIntoConstraints = false
        tv.addSubview(ph)
        NSLayoutConstraint.activate([
            ph.topAnchor.constraint(equalTo: tv.topAnchor, constant: 4),
            ph.leadingAnchor.constraint(equalTo: tv.leadingAnchor),
            ph.widthAnchor.constraint(equalTo: tv.widthAnchor)
        ])
        return tv
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        context.coordinator.parent = self
        tv.font = font
        tv.textColor = color
        tv.textAlignment = alignment
        if tv.markedTextRange == nil, tv.text != text {
            tv.text = text
        }
        if let ph = tv.viewWithTag(99) as? UILabel {
            ph.text = placeholder
            ph.font = font
            ph.textColor = color.withAlphaComponent(0.35)
            ph.textAlignment = alignment
            ph.isHidden = !tv.text.isEmpty
        }
        if let focused {
            if focused.wrappedValue, !tv.isFirstResponder {
                DispatchQueue.main.async { tv.becomeFirstResponder() }
            } else if !focused.wrappedValue, tv.isFirstResponder {
                DispatchQueue.main.async { tv.resignFirstResponder() }
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView tv: UITextView, context: Context) -> CGSize? {
        let w = proposal.width ?? 300
        let line = font.lineHeight
        let pad = tv.textContainerInset.top + tv.textContainerInset.bottom
        let minH = line * CGFloat(lines.lowerBound) + pad
        let maxH = line * CGFloat(lines.upperBound) + pad
        let fit = tv.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude)).height
        let h = min(max(fit, minH), maxH)
        let scroll = fit > maxH + 1
        if tv.isScrollEnabled != scroll {
            DispatchQueue.main.async { tv.isScrollEnabled = scroll }
        }
        return CGSize(width: w, height: h)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: IMETextView
        init(_ parent: IMETextView) { self.parent = parent }

        func textViewDidChange(_ tv: UITextView) {
            (tv.viewWithTag(99) as? UILabel)?.isHidden = !tv.text.isEmpty
            if parent.text != tv.text { parent.text = tv.text }
        }

        func textViewDidBeginEditing(_ tv: UITextView) {
            if parent.focused?.wrappedValue == false { parent.focused?.wrappedValue = true }
        }

        func textViewDidEndEditing(_ tv: UITextView) {
            textViewDidChange(tv)
            if parent.focused?.wrappedValue == true { parent.focused?.wrappedValue = false }
        }
    }
}
