import SwiftUI

// MARK: - 液体の形（Path とベジェ曲線だけで描く）

enum LiquidPath {
    /// 点の列を通る、角のない閉じた曲線。
    /// Catmull-Rom 曲線を 3 次ベジェに直すので、どの点でも接線がつながり折れ目ができない。
    static func closed(_ pts: [CGPoint]) -> Path {
        var p = Path()
        let n = pts.count
        guard n > 2 else { return p }
        p.move(to: pts[0])
        for i in 0..<n {
            let p0 = pts[(i - 1 + n) % n], p1 = pts[i], p2 = pts[(i + 1) % n], p3 = pts[(i + 2) % n]
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: p1.y + (p2.y - p0.y) / 6)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: p2.y - (p3.y - p1.y) / 6)
            p.addCurve(to: p2, control1: c1, control2: c2)
        }
        p.closeSubpath()
        return p
    }

    /// 揺らぎのある塊。
    /// - squareness: 2 で楕円、大きいほどカプセル（角丸の四角）に近づく
    /// - wobble: 揺らぎの大きさ（半径に対する割合。0.2 未満なら形が自分と交差しない）
    static func blob(center c: CGPoint, rx: CGFloat, ry: CGFloat, squareness m: CGFloat = 2,
                     time t: Double = 0, wobble: CGFloat = 0, seed: Double = 0, points: Int = 20) -> Path {
        let e = 2 / max(m, 0.5)
        let pts = (0..<points).map { i -> CGPoint in
            let a = Double(i) / Double(points) * 2 * .pi
            let ca = cos(a), sa = sin(a)
            // 超楕円（|x|^m + |y|^m = 1）の上の点
            let x = CGFloat(copysign(pow(abs(ca), e), ca))
            let y = CGFloat(copysign(pow(abs(sa), e), sa))
            // ゆっくりずれていく正弦波の重ね合わせ。周期の異なる波なので同じ形を繰り返さない
            let n = sin(a * 2 + t * 1.9 + seed) * 0.5
                + sin(a * 3 - t * 1.37 + seed * 1.7) * 0.32
                + sin(a * 5 + t * 2.61 + seed * 0.6) * 0.18
            let k = 1 + wobble * CGFloat(n)
            return CGPoint(x: c.x + x * rx * k, y: c.y + y * ry * k)
        }
        return closed(pts)
    }
}

// MARK: - 液体のローディング表示（ほかの画面でも使える部品）

/// 膨らんだり縮んだりしながら形を変え続ける液体。中央に白いローディング表示を置く。
/// TimelineView(.animation) で画面の更新に合わせて描くので、60fps（ProMotion なら 120fps）で途切れずに回る。
/// 描くのは 20 点のベジェ曲線ひとつだけなので、GPU の負荷は小さい。
struct LiquidLoader: View {
    var color: Color = .brand
    /// 揺らぎの強さ（0〜0.18）
    var wobble: CGFloat = 0.12
    /// 動きの速さ（1 が標準）
    var speed: Double = 1
    var showsIndicator = true
    /// 止めておくとき（画面外など）は true
    var paused = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: paused)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate * speed * (reduceMotion ? 0.35 : 1)
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let r = min(size.width, size.height) * 0.36
                // 膨張と収縮。縦と横を逆向きに伸び縮みさせて、体積が保たれて見えるようにする
                let breathe = CGFloat(sin(t * 1.6)) * 0.07
                let w = reduceMotion ? wobble * 0.4 : wobble
                // 奥の薄い層（輪郭に厚みを出す）
                ctx.fill(LiquidPath.blob(center: c, rx: r * (1.08 - breathe), ry: r * (1.08 + breathe),
                                         time: t * 0.8, wobble: w * 1.2, seed: 2.1),
                         with: .color(color.opacity(0.35)))
                ctx.fill(LiquidPath.blob(center: c, rx: r * (1 + breathe), ry: r * (1 - breathe),
                                         time: t, wobble: w),
                         with: .color(color))
            }
        }
        .overlay {
            if showsIndicator {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("読み込み中")
    }
}

#Preview {
    LiquidLoader().frame(width: 160, height: 160)
}
