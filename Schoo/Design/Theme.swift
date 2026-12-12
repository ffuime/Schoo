import SwiftUI
import UIKit

/// LINE Seed JP の太さ
enum SeedWeight {
    case regular, bold, heavy

    var postScript: String {
        switch self {
        case .regular: return "LINESeedJP-Regular"
        case .bold: return "LINESeedJP-Bold"
        case .heavy: return "LINESeedJP-ExtraBold"
        }
    }
}

extension Font {
    /// LINE Seed JP。Dynamic Type に合わせて拡大縮小する
    static func seed(_ size: CGFloat, _ weight: SeedWeight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(weight.postScript, size: size, relativeTo: style)
    }
}

enum Theme {
    /// UIKit 側（ナビゲーションバー・セグメント）の文字も LINE Seed JP にする
    static func configureAppearance() {
        let nav = UINavigationBar.appearance()
        if let f = UIFont(name: SeedWeight.heavy.postScript, size: 32) {
            nav.largeTitleTextAttributes = [.font: f]
        }
        if let f = UIFont(name: SeedWeight.bold.postScript, size: 17) {
            nav.titleTextAttributes = [.font: f]
        }
        if let f = UIFont(name: SeedWeight.bold.postScript, size: 13) {
            UISegmentedControl.appearance().setTitleTextAttributes([.font: f], for: .normal)
        }
    }
}

extension Color {
    init(hex: String) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255)
    }

    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        func c(_ x: CGFloat) -> Int { Int((max(0, min(1, x)) * 255).rounded()) }
        return String(format: "%02X%02X%02X", c(r), c(g), c(b))
    }

    static let brand = Color(hex: "7C5CF0")
    static let danger = Color(hex: "D5202B")
    static let warn = Color(hex: "B26A00")
    static let ok = Color(hex: "1F8A45")
    static let card = Color(.secondarySystemGroupedBackground)
    static let page = Color(.systemGroupedBackground)
}

/// Reicon のアイコン（アセットカタログの SVG）
struct Icon: View {
    let name: String
    var filled = false
    var size: CGFloat = 22

    init(_ name: String, filled: Bool = false, size: CGFloat = 22) {
        self.name = name
        self.filled = filled
        self.size = size
    }

    var body: some View {
        Image(filled ? name + "-fill" : name)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
