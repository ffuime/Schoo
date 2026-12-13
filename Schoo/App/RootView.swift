import SwiftUI
import SwiftData
import PhotosUI

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toast
    @Environment(FocusTimer.self) private var timer
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @Query private var allTasks: [TaskItem]

    @State private var showCamera = false
    @State private var showPhotos = false
    @State private var photoItem: PhotosPickerItem?
    @State private var reading = false
    @State private var barHeight: CGFloat = 150
    @State private var keyboardUp = false

    /// タブバーとタイマーのぶんに足す余白（最後の行が隠れないように）
    private let extraBottom: CGFloat = 36

    private var layout: some View {
        let dimmed = router.showCapture
        return ZStack(alignment: .bottomLeading) {
            // タブの中身。切り替えはアニメーションしない（画面遷移だけ動かす）
            tabContent
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Color.clear.frame(height: keyboardUp ? 0 : barHeight + extraBottom)
            }
            .blur(radius: dimmed ? 6 : 0)

            // 入力中もタブバーとタイマーは元の場所（キーボードの下）のまま
            BottomBar()
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barHeight = $0 }
                .blur(radius: dimmed ? 6 : 0)
                .ignoresSafeArea(.keyboard, edges: .bottom)

            if dimmed {
                Color.black.opacity(0.32)
                    .ignoresSafeArea()
                    .onTapGesture { router.showCapture = false }
                    .transition(.opacity)
                    .accessibilityLabel("閉じる")
                    .accessibilityAddTraits(.isButton)
            }

            // 取り込みボタンだけは、入力中はキーボードの上へ動く
            captureLayer
        }
        .animation(.easeOut(duration: 0.22), value: dimmed)
        .animation(.spring(response: 0.32, dampingFraction: 0.9), value: keyboardUp)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            keyboardUp = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardUp = false
        }
    }

    var body: some View {
        @Bindable var router = router
        layout
        .onChange(of: router.atRoot) { _, v in if !v { router.showCapture = false } }
        .overlay(alignment: .top) {
            ToastView().padding(.top, 4)
        }
        .sheet(isPresented: $router.showSettings) { SettingsView() }
        .sheet(isPresented: $router.showTimer) { TimerScreen() }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in Task { await read(image) } }
                .ignoresSafeArea()
        }
        .photosPicker(isPresented: $showPhotos, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    await read(image)
                }
                photoItem = nil
            }
        }
        .task {
            Seed.ifNeeded(context)
            for t in allTasks where t.trashed { context.delete(t) }
            timer.onLog = { title, subject, start, minutes in
                context.insert(StudySession(title: title, subjectName: subject, start: start, minutes: minutes))
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Reminders.refresh(allTasks) }
        }
        .onChange(of: timer.name) { _, v in UserDefaults.standard.set(v, forKey: "timer.name") }
    }

    private var captureLayer: some View {
        let visible = router.atRoot
        let bottom: CGFloat = keyboardUp ? 6 : barHeight - BottomBar.topPadding + 2
        return CaptureMenu(onPick: pick)
            .offset(x: -CaptureGeo.edge)
            .padding(.bottom, bottom)
            .opacity(visible ? 1 : 0)
            .allowsHitTesting(visible)
            .accessibilityHidden(!visible)
            .animation(.easeInOut(duration: 0.2), value: visible)
    }

    private var tabContent: some View {
        ZStack {
            ForEach(AppTab.allCases) { t in
                let on = router.tab == t
                content(t)
                    .opacity(on ? 1 : 0)
                    .allowsHitTesting(on)
                    .accessibilityHidden(!on)
            }
        }
    }

    @ViewBuilder
    private func content(_ t: AppTab) -> some View {
        switch t {
        case .today: TodayView()
        case .tasks: TasksView()
        case .tests: TestsView()
        case .subjects: SubjectsView()
        case .search: SearchView()
        }
    }

    private func pick(_ c: CaptureChoice) {
        switch c {
        case .camera: showCamera = true
        case .library: showPhotos = true
        }
    }

    /// 画像を読み取って「取り込み待ち」に入れる
    private func read(_ image: UIImage) async {
        guard !reading else { return }
        reading = true
        defer { reading = false }
        toast.show("文字を読み取っています…")
        let text = await OCR.recognize(image)
        let parsed = QuickParser.parseOCR(text, subjects: subjects)
        let c = Candidate(title: parsed.title, subjectName: parsed.subject?.name ?? "", due: parsed.due,
                          ocrText: text, imageData: OCR.jpeg(image))
        context.insert(c)
        router.tab = .tasks
        toast.show(text.isEmpty ? "文字を読み取れませんでした。取り込み待ちで直してください" : "取り込み待ちに追加しました")
    }
}

// MARK: - 画面下（タイマー・タブバー）

struct BottomBar: View {
    static let topPadding: CGFloat = 14

    var body: some View {
        VStack(spacing: 6) {
            TimerAccessory()
            TabBar()
        }
        .padding(.horizontal, 16)
        .padding(.top, Self.topPadding)
        .background(alignment: .bottom) {
            LinearGradient(stops: [
                .init(color: Color.page.opacity(0), location: 0),
                .init(color: Color.page.opacity(0.92), location: 0.3),
                .init(color: Color.page, location: 1)
            ], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)
        }
    }
}

// MARK: - タブバー（Claude の iOS アプリと同じ形。選択中は薄いピル＋塗りアイコン）

struct TabBar: View {
    @Environment(Router.self) private var router
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { t in
                let on = router.tab == t
                Button { router.select(t) } label: {
                    Icon(t.icon, filled: on, size: 26)
                        .foregroundStyle(on ? Color.primary : Color.secondary)
                        .phaseAnimator([1.0, 1.18, 1.0], trigger: on) { view, scale in
                            view.scaleEffect(on ? scale : 1)
                        } animation: { _ in
                            .spring(response: 0.22, dampingFraction: 0.55)
                        }
                        .frame(width: 66, height: 46)
                        .background {
                            if on {
                                Capsule()
                                    .fill(Color.well)
                                    .matchedGeometryEffect(id: "pill", in: ns)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.title)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityHint(on ? "もう一度押すといちばん上に戻ります" : "")
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.84), value: router.tab)
        .sensoryFeedback(.selection, trigger: router.tab)
        .sensoryFeedback(.impact(weight: .light), trigger: router.reselect)
    }
}

// MARK: - タイマー（Apple Music のミニプレーヤーのような Liquid Glass の帯）

extension Color {
    /// タイマーの背景の、時間が過ぎたほうの薄い灰色
    static let timerGray = Color.dynamic("ECECF0", "2A2A2E")
}

/// パステル → 薄い灰色の 2 色のグラデーション。色の境目が残り時間の割合の位置に来る
struct TimerGradient: View {
    let fraction: Double
    var ended = false
    /// 境目のぼかし幅（全体に対する割合）
    var softness: Double = 0.14

    var body: some View {
        let f = max(0, min(1, fraction))
        let a = ended ? Color.pastelDanger : Color.pastelA
        LinearGradient(stops: ended ? [
            .init(color: a, location: 0), .init(color: a, location: 1)
        ] : [
            .init(color: a, location: 0),
            .init(color: a, location: max(0, f - softness / 2)),
            .init(color: .timerGray, location: min(1, f + softness / 2)),
            .init(color: .timerGray, location: 1)
        ], startPoint: .leading, endPoint: .trailing)
    }
}

struct TimerAccessory: View {
    static let height: CGFloat = 52
    @Environment(FocusTimer.self) private var timer
    @Environment(Router.self) private var router

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let left = timer.remaining(at: ctx.date)
            let ended = timer.running && left <= 0
            let done = !timer.running && timer.pausedRemaining <= 0
            HStack(spacing: 10) {
                Button { router.showTimer = true } label: {
                    HStack(spacing: 10) {
                        Icon("Stopwatch", size: 22)
                        Text(timer.name)
                            .font(.seed(15, .bold))
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(done || ended ? "終了" : FocusTimer.format(left))
                            .font(.seed(15, .bold))
                            .monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("タイマー、\(timer.name)、残り\(FocusTimer.format(left))")
                .accessibilityHint("タイマーを開きます")

                Button { timer.toggle() } label: {
                    Icon(timer.running && !ended ? "Pause" : "Play", filled: true, size: 20)
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(timer.running && !ended ? "一時停止" : "開始")
            }
            .padding(.leading, 16)
            .padding(.trailing, 6)
            .frame(height: Self.height)
            .background {
                TimerGradient(fraction: timer.fraction(at: ctx.date), ended: done || ended)
                    .opacity(0.9)
                    .animation(.linear(duration: 1), value: Int(left))
            }
            .clipShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
            .onChange(of: ended) { _, v in if v { timer.finish() } }
        }
        .sensoryFeedback(.selection, trigger: timer.running)
        .sensoryFeedback(.success, trigger: timer.pausedRemaining <= 0 && !timer.running) { _, v in v }
    }
}

// MARK: - タイマーのシート（Apple Music の再生画面のような操作）

struct TimerScreen: View {
    @Environment(FocusTimer.self) private var timer
    @Environment(\.dismiss) private var dismiss
    @State private var scrub: TimeInterval?
    @FocusState private var nameFocused: Bool

    static let presets = [5, 10, 15, 25, 30, 45, 60, 90]

    var body: some View {
        @Bindable var timer = timer
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Icon("Xmark", size: 18)
                        .frame(width: 44, height: 44)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("閉じる")
                Spacer()
            }
            .padding(.top, 16)

            Spacer(minLength: 20)

            VStack(spacing: 6) {
                TextField("やること", text: $timer.name)
                    .font(.seed(26, .heavy))
                    .multilineTextAlignment(.center)
                    .focused($nameFocused)
                    .submitLabel(.done)
                if !timer.subjectName.isEmpty {
                    Text(timer.subjectName).font(.seed(15, .bold)).foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 20)

            TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                let left = scrub ?? timer.remaining(at: ctx.date)
                VStack(spacing: 14) {
                    Text(FocusTimer.format(left))
                        .font(.seed(78, .heavy))
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.snappy, value: Int(left))
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                    SeekBar(left: left, total: timer.total,
                            onScrub: { scrub = $0 },
                            onCommit: { v in
                                timer.seek(to: v)
                                scrub = nil
                            })
                    HStack {
                        Text(FocusTimer.format(max(0, timer.total - left)))
                        Spacer()
                        Text("-" + FocusTimer.format(left))
                    }
                    .font(.seed(12, .bold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                }
            }

            HStack {
                Button { timer.reset() } label: {
                    Icon("Rewind", filled: true, size: 36)
                        .frame(width: 72, height: 72)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("最初から")
                Spacer()
                Button { timer.toggle() } label: {
                    Icon(timer.running ? "Pause" : "Play", filled: true, size: 60)
                        .frame(width: 96, height: 96)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(timer.running ? "一時停止" : "開始")
                Spacer()
                Button { timer.add(minutes: 5) } label: {
                    Text("+5分")
                        .font(.seed(22, .heavy))
                        .frame(width: 72, height: 72)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("5分足す")
            }
            .buttonStyle(PressScale())
            .padding(.horizontal, 8)
            .padding(.top, 28)
            .sensoryFeedback(.impact(weight: .medium), trigger: timer.running)
            .sensoryFeedback(.impact(weight: .light), trigger: timer.total)

            Spacer(minLength: 20)

            VStack(alignment: .leading, spacing: 10) {
                Text("時間").font(.seed(13, .bold)).foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Self.presets, id: \.self) { m in
                            Chip(title: "\(m)分", selected: Int(timer.total / 60) == m && timer.total.truncatingRemainder(dividingBy: 60) == 0) {
                                timer.set(minutes: m)
                            }
                        }
                    }
                }
            }
            .padding(.bottom, 16)
        }
        .padding(.horizontal, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground {
            LinearGradient(colors: [Color.pastelA, Color.timerGray], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// 押すと少し縮むボタン
struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.primary)
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// 残り時間のシークバー。触ると太くなり、なぞると残りが変わる（1分刻み）
struct SeekBar: View {
    let left: TimeInterval
    let total: TimeInterval
    let onScrub: (TimeInterval) -> Void
    let onCommit: (TimeInterval) -> Void
    @State private var dragging = false
    @State private var last: TimeInterval = 0

    var body: some View {
        GeometryReader { g in
            let w = max(1, g.size.width)
            let f = total > 0 ? max(0, min(1, left / total)) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule().fill(Color.primary.opacity(dragging ? 0.85 : 0.6))
                    .frame(width: w * f)
            }
            .frame(height: dragging ? 18 : 8)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if !dragging { withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { dragging = true } }
                        let raw = max(0, min(1, v.location.x / w)) * total
                        let snapped = min(total, (raw / 60).rounded() * 60)
                        last = snapped
                        onScrub(snapped)
                    }
                    .onEnded { _ in
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) { dragging = false }
                        onCommit(last)
                    }
            )
        }
        .frame(height: 34)
        .sensoryFeedback(.selection, trigger: Int(last / 60))
        .accessibilityElement()
        .accessibilityLabel("残り時間")
        .accessibilityValue(FocusTimer.format(left))
        .accessibilityAdjustableAction { d in
            switch d {
            case .increment: onCommit(min(total, left + 60))
            case .decrement: onCommit(max(0, left - 60))
            @unknown default: break
            }
        }
    }
}

// MARK: - 左端の取り込みボタン（端から液体がにゅっと分かれて出てくるメニュー）

enum CaptureChoice: CaseIterable {
    case camera, library
    var icon: String { self == .camera ? "Camera" : "Gallery" }
    var label: String { self == .camera ? "カメラで撮る" : "ライブラリから取り込む" }
}

/// 取り込みボタンの寸法。原点は描く範囲の左上で、x = edge が画面の左端
enum CaptureGeo {
    /// 画面の左外に取る幅（ぼかしで形が欠けないように）
    static let edge: CGFloat = 48
    static let size = CGSize(width: 360, height: 260)

    /// 閉じているとき：画面の端からふくらんだ塊
    static let bump = CGPoint(x: edge - 10, y: 200)
    static let bumpR = CGSize(width: 38, height: 42)

    /// 開いたとき：端から離れた縦長のカプセル
    static let capsule = CGPoint(x: edge + 16 + 26, y: 184)
    static let capsuleR = CGSize(width: 26, height: 56)
    static let itemGap: CGFloat = 27

    static func item(_ c: CaptureChoice) -> CGPoint {
        CGPoint(x: capsule.x, y: capsule.y + (c == .camera ? -itemGap : itemGap))
    }

    static var labelX: CGFloat { capsule.x + capsuleR.width + 14 }

    /// 選べる行（カプセルから文字の先まで）
    static func row(_ c: CaptureChoice) -> CGRect {
        let p = item(c)
        return CGRect(x: capsule.x - capsuleR.width - 6, y: p.y - itemGap, width: 290, height: itemGap * 2)
    }

    /// 閉じているときに押せる範囲
    static var handle: CGRect {
        CGRect(x: edge, y: bump.y - 52, width: 46, height: 104)
    }

    static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
}

/// 液体の本体。Canvas に Path（ベジェ曲線）で描き、ぼかし＋しきい値で溶け合わせる。
/// - progress: 0 で端の塊、1 で離れたカプセル（ばねで 1 を少し越える）
/// - nub: 選びかけの項目の横にできる小さなふくらみ（0〜1）
struct CaptureLiquid: View, Animatable {
    var progress: CGFloat
    var nub: CGFloat
    var nubY: CGFloat

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(progress, AnimatablePair(nub, nubY)) }
        set {
            progress = newValue.first
            nub = newValue.second.first
            nubY = newValue.second.second
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let g = CaptureGeo.self
        let p = max(0, min(1, progress))
        // 移動中ほど大きく揺れる。開いたあとも少しだけ揺れ続ける
        let travel = CGFloat(sin(Double(p) * .pi))
        TimelineView(.animation(minimumInterval: nil, paused: progress < 0.001 || reduceMotion)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, _ in
                ctx.addFilter(.alphaThreshold(min: 0.5, color: .primary))
                ctx.addFilter(.blur(radius: 10))
                ctx.drawLayer { l in
                    let fill = GraphicsContext.Shading.color(.black)
                    // 画面の外側の帯。ここと塊が溶け合って、端からしずくが垂れたような裾になる
                    l.fill(Path(CGRect(x: 0, y: g.bump.y - 84, width: g.edge - 4, height: 168)), with: fill)

                    // 端に残る塊（開くと端へ引っ込む）
                    l.fill(LiquidPath.blob(center: CGPoint(x: g.bump.x - 48 * p, y: g.bump.y),
                                           rx: g.bumpR.width, ry: g.bumpR.height * (1 - 0.3 * p)),
                           with: fill)

                    // 分かれて出ていくカプセル。進む向きに伸び、体積を保つように縦に縮む
                    let c = CGPoint(x: g.lerp(g.bump.x, g.capsule.x, progress),
                                    y: g.lerp(g.bump.y, g.capsule.y, progress))
                    let rx = g.lerp(g.bumpR.width, g.capsuleR.width, progress) + 9 * travel
                    let ry = g.lerp(g.bumpR.height, g.capsuleR.height, progress) - 6 * travel
                    let wobble = reduceMotion ? 0 : 0.08 * travel + 0.018 * p
                    l.fill(LiquidPath.blob(center: c, rx: rx, ry: ry, squareness: 2 + 1.4 * p,
                                           time: t, wobble: wobble, seed: 0.7),
                           with: fill)

                    // 選びかけの項目の横のふくらみ
                    if nub > 0.01 && p > 0.5 {
                        let r = 12 * nub
                        l.fill(Path(ellipseIn: CGRect(x: c.x + rx - 4 + 8 * nub - r, y: nubY - r,
                                                      width: r * 2, height: r * 2)), with: fill)
                    }
                }
            }
        }
        .frame(width: g.size.width, height: g.size.height)
        .allowsHitTesting(false)
    }
}

struct CaptureMenu: View {
    let onPick: (CaptureChoice) -> Void
    @Environment(Router.self) private var router
    @State private var progress: CGFloat = 0
    @State private var hover: CaptureChoice?
    @State private var nub: CGFloat = 0
    @State private var nubY: CGFloat = CaptureGeo.capsule.y
    @State private var dragging = false
    @State private var moved = false
    @State private var wasOpen = false
    @State private var picked = 0

    /// 指が項目からこれより離れたら、どちらも選ばない
    private let reach: CGFloat = 48

    var body: some View {
        let g = CaptureGeo.self
        let p = max(0, min(1, progress))
        let open = router.showCapture
        ZStack(alignment: .topLeading) {
            CaptureLiquid(progress: progress, nub: nub, nubY: nubY)

            // 閉じているときのアイコン
            Icon("CameraAdd", size: 20)
                .foregroundStyle(Color(.systemBackground))
                .position(x: g.edge + 13, y: g.bump.y)
                .opacity(Double(max(0, 1 - p * 2.5)))
                .allowsHitTesting(false)

            // 開いたときの項目（カプセルの中のアイコンと、右の文字）
            ForEach(CaptureChoice.allCases, id: \.self) { c in
                let on = hover == c
                let at = CaptureGeo.item(c)
                let y = g.lerp(g.bump.y, at.y, progress)
                Icon(c.icon, filled: on, size: 24)
                    .foregroundStyle(Color(.systemBackground))
                    .scaleEffect(on ? 1.18 : 1)
                    .position(x: g.lerp(g.bump.x, at.x, progress), y: y)
                    .opacity(Double(max(0, min(1, p * 2.2 - 1.1))))
                    .allowsHitTesting(false)
                Text(c.label)
                    .font(.seed(17, .heavy))
                    .foregroundStyle(on ? Color.brand : Color.primary)
                    .fixedSize()
                    .frame(width: 240, alignment: .leading)
                    .offset(x: (1 - p) * -24 + (on ? 4 : 0))
                    .position(x: g.labelX + 120, y: at.y)
                    .opacity(Double(max(0, min(1, p * 2.5 - 1.5))))
                    .allowsHitTesting(false)
            }

            // 閉じているときに押す場所（端の塊）
            if !open || dragging {
                Color.clear
                    .contentShape(Rectangle())
                    .frame(width: g.handle.width, height: g.handle.height)
                    .position(x: g.handle.midX, y: g.handle.midY)
                    .gesture(press)
                    .accessibilityElement()
                    .accessibilityLabel("課題を取り込む")
                    .accessibilityHint("カメラかライブラリから取り込みます")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { router.showCapture = true }
            }

            // タップで開いたときは、行をタップして選ぶ
            if open && !dragging {
                ForEach(CaptureChoice.allCases, id: \.self) { c in
                    let r = g.row(c)
                    Button { choose(c) } label: {
                        Color.clear
                            .frame(width: r.width, height: r.height)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .position(x: r.midX, y: r.midY)
                    .accessibilityLabel(c.label)
                }
            }
        }
        .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
        .coordinateSpace(.named("capture"))
        .onChange(of: open) { _, v in
            withAnimation(v ? .spring(response: 0.55, dampingFraction: 0.6) : .spring(response: 0.42, dampingFraction: 0.82)) {
                progress = v ? 1 : 0
            }
            if !v { setHover(nil) }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: open) { _, v in v }
        .sensoryFeedback(.selection, trigger: hover)
        .sensoryFeedback(.success, trigger: picked)
    }

    private var press: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("capture"))
            .onChanged { v in
                if !dragging {
                    dragging = true
                    moved = false
                    wasOpen = router.showCapture
                    router.showCapture = true
                }
                if hypot(v.translation.width, v.translation.height) > 10 { moved = true }
                guard moved else { return }
                let near = CaptureChoice.allCases
                    .map { c in (c, distance(v.location, CaptureGeo.row(c))) }
                    .min { $0.1 < $1.1 }
                setHover(near.flatMap { $0.1 < reach ? $0.0 : nil })
            }
            .onEnded { _ in
                dragging = false
                if !moved {
                    // タップ：開いたままにして選ばせる（開いていたら閉じる）
                    if wasOpen { router.showCapture = false }
                    return
                }
                if let h = hover {
                    choose(h)
                } else {
                    // 指が離れすぎていたら、どちらも選ばない
                    router.showCapture = false
                }
            }
    }

    private func setHover(_ c: CaptureChoice?) {
        guard c != hover else { return }
        hover = c
        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
            if let c { nubY = CaptureGeo.item(c).y }
            nub = c == nil ? 0 : 1
        }
    }

    /// 点から四角形までの距離（中なら 0）
    private func distance(_ p: CGPoint, _ r: CGRect) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX)
        let dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return hypot(dx, dy)
    }

    private func choose(_ c: CaptureChoice) {
        picked += 1
        router.showCapture = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { onPick(c) }
    }
}

/// カメラ
struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        p.delegate = context.coordinator
        return p
    }

    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { parent.onImage(img) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - トースト

struct ToastView: View {
    @Environment(ToastCenter.self) private var toast

    var body: some View {
        if let m = toast.message {
            HStack(spacing: 14) {
                Text(m)
                    .font(.seed(14, .bold))
                    .lineLimit(2)
                if let a = toast.actionTitle {
                    Button(a) { toast.runAction() }
                        .font(.seed(14, .heavy))
                        .foregroundStyle(Color.brand)
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .glassEffect(.regular, in: .capsule)
            .padding(.horizontal, 20)
            .transition(.move(edge: .top).combined(with: .opacity))
            .accessibilityAddTraits(.isStaticText)
        }
    }
}
