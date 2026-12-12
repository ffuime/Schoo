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

    var body: some View {
        @Bindable var router = router
        ZStack(alignment: .bottom) {
            // タブの中身。切り替えはアニメーションしない（画面遷移だけ動かす）
            ZStack {
                ForEach(AppTab.allCases) { t in
                    let on = router.tab == t
                    content(t)
                        .opacity(on ? 1 : 0)
                        .allowsHitTesting(on)
                        .accessibilityHidden(!on)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Color.clear.frame(height: barHeight)
            }

            if router.showCapture {
                Color.black.opacity(0.16)
                    .ignoresSafeArea()
                    .onTapGesture { router.showCapture = false }
                    .transition(.opacity)
                    .accessibilityLabel("閉じる")
                    .accessibilityAddTraits(.isButton)
            }

            BottomBar(onPick: pick)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barHeight = $0 }
                .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .animation(.easeOut(duration: 0.2), value: router.showCapture)
        .overlay(alignment: .top) {
            ToastView().padding(.top, 4)
        }
        .sheet(isPresented: $router.showSettings) { SettingsView() }
        .fullScreenCover(isPresented: $router.showTimer) { TimerScreen() }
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

// MARK: - 画面下（タイマー・タブバー・取り込み）

struct BottomBar: View {
    let onPick: (CaptureChoice) -> Void

    var body: some View {
        VStack(spacing: 6) {
            TimerAccessory()
                .overlay(alignment: .bottomLeading) {
                    // 取り込みボタンの下端をタイマーの縦の真ん中に合わせる
                    CaptureMenu(onPick: onPick)
                        .offset(x: -16 - CaptureGeo.edge, y: -TimerAccessory.height / 2)
                }
            TabBar()
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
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

// MARK: - タイマー（パステルの帯で残りの長さを表す）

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
            .background(alignment: .leading) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.well)
                        LinearGradient(
                            colors: done || ended
                                ? [Color.pastelDanger, Color.pastelDanger.opacity(0.6)]
                                : [Color.pastelA, Color.pastelB.opacity(0.9), Color.pastelC.opacity(0.7)],
                            startPoint: .leading, endPoint: .trailing)
                        .frame(width: g.size.width * (done || ended ? 1 : timer.fraction(at: ctx.date)))
                        .animation(.linear(duration: 1), value: left)
                    }
                }
            }
            .clipShape(.capsule)
            .onChange(of: ended) { _, v in if v { timer.finish() } }
        }
        .sensoryFeedback(.selection, trigger: timer.running)
        .sensoryFeedback(.success, trigger: timer.pausedRemaining <= 0 && !timer.running) { _, v in v }
    }
}

// MARK: - タイマーの全画面（Apple Music の再生画面のような操作）

struct TimerScreen: View {
    @Environment(FocusTimer.self) private var timer
    @Environment(\.dismiss) private var dismiss
    @State private var scrub: TimeInterval?
    @State private var pull: CGFloat = 0
    @FocusState private var nameFocused: Bool

    static let presets = [5, 10, 15, 25, 30, 45, 60, 90]

    var body: some View {
        @Bindable var timer = timer
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Icon("ChevronDown", size: 22)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("閉じる")
                Spacer()
            }
            .padding(.top, 8)

            Spacer(minLength: 24)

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

            Spacer(minLength: 24)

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

            Spacer(minLength: 24)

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
        .background {
            LinearGradient(colors: [Color.pastelA, Color.pastelB, Color.page], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .offset(y: pull)
        .gesture(
            DragGesture()
                .onChanged { v in pull = max(0, v.translation.height) }
                .onEnded { v in
                    if v.translation.height > 140 || v.predictedEndTranslation.height > 320 {
                        dismiss()
                    } else {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { pull = 0 }
                    }
                }
        )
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

// MARK: - 左端の取り込みボタン（にゅっと出てくるメニュー）

enum CaptureChoice: CaseIterable {
    case camera, library
    var icon: String { self == .camera ? "Camera" : "Gallery" }
    var label: String { self == .camera ? "カメラで撮る" : "写真から" }
}

/// 取り込みボタンの寸法（下端＝タイマーの縦の真ん中）
enum CaptureGeo {
    /// 画面の外にはみ出させる幅（ぼかしで端が欠けないように）
    static let edge: CGFloat = 30
    static let size = CGSize(width: 300, height: 300)
    static let bandWidth: CGFloat = 46
    static let top: CGFloat = 120
    static let bandTop: CGFloat = 178
    /// タイマーの角の中心（左端から 16 + 26）と、そこからの半径
    static var arcCenter: CGPoint { CGPoint(x: edge + 16 + TimerAccessory.height / 2, y: size.height) }
    static var arcRadius: CGFloat { 16 + TimerAccessory.height / 2 }
    static var shoulder: CGFloat { size.height - arcRadius - 22 }
    static var iconCenter: CGPoint { CGPoint(x: edge + 21, y: (bandTop + shoulder) / 2 + 4) }

    static func target(_ c: CaptureChoice) -> CGPoint {
        CGPoint(x: edge + 108, y: c == .camera ? iconCenter.y - 70 : iconCenter.y - 2)
    }

    static let itemRadius: CGFloat = 27

    /// 取り込みボタンの形
    static func blob() -> Path {
        var p = Path()
        let e = edge, w = edge + bandWidth, h = size.height
        let c = arcCenter, r = arcRadius
        let k: CGFloat = 0.5523
        p.move(to: CGPoint(x: 0, y: top))
        p.addLine(to: CGPoint(x: e, y: top))
        p.addCurve(to: CGPoint(x: w, y: bandTop),
                   control1: CGPoint(x: e, y: top + (bandTop - top) * 0.45),
                   control2: CGPoint(x: w, y: top + (bandTop - top) * 0.5))
        p.addLine(to: CGPoint(x: w, y: shoulder))
        p.addCurve(to: CGPoint(x: c.x, y: c.y - r),
                   control1: CGPoint(x: w, y: shoulder + 14),
                   control2: CGPoint(x: w - 2, y: c.y - r))
        // タイマーの角と同じ中心の四分円
        p.addCurve(to: CGPoint(x: c.x - r, y: c.y),
                   control1: CGPoint(x: c.x - k * r, y: c.y - r),
                   control2: CGPoint(x: c.x - r, y: c.y - k * r))
        p.addLine(to: CGPoint(x: 0, y: h))
        p.closeSubpath()
        return p
    }
}

/// メタボール（ぼかし＋しきい値）で、ボタンから丸がにゅっと分かれて出てくる
struct GooeyLayer: View, Animatable {
    var progress: CGFloat
    var hover: CaptureChoice?

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private func center(_ c: CaptureChoice) -> CGPoint {
        let a = CaptureGeo.iconCenter, b = CaptureGeo.target(c)
        let p = progress
        return CGPoint(x: a.x + (b.x - a.x) * p, y: a.y + (b.y - a.y) * p)
    }

    private func radius(_ c: CaptureChoice) -> CGFloat {
        let p = max(0, min(1.2, progress))
        return CaptureGeo.itemRadius * (0.35 + 0.65 * p) + (hover == c ? 5 : 0)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in
                ctx.addFilter(.alphaThreshold(min: 0.5, color: Color.well))
                ctx.addFilter(.blur(radius: 9))
                ctx.drawLayer { l in
                    l.fill(CaptureGeo.blob(), with: .color(.black))
                    for c in CaptureChoice.allCases {
                        let o = center(c), r = radius(c)
                        l.fill(Path(ellipseIn: CGRect(x: o.x - r, y: o.y - r, width: r * 2, height: r * 2)), with: .color(.black))
                    }
                }
            }
            .frame(width: CaptureGeo.size.width, height: CaptureGeo.size.height)

            // ボタンのアイコン（開くと消える）
            Icon("Camera", size: 20)
                .position(CaptureGeo.iconCenter)
                .opacity(Double(max(0, 1 - progress * 2)))

            ForEach(CaptureChoice.allCases, id: \.self) { c in
                let o = center(c)
                Icon(c.icon, filled: hover == c, size: 24)
                    .foregroundStyle(hover == c ? Color.brand : Color.primary)
                    .scaleEffect(hover == c ? 1.15 : 1)
                    .position(o)
                    .opacity(Double(max(0, min(1, progress * 1.6 - 0.4))))
                Text(c.label)
                    .font(.seed(14, .heavy))
                    .foregroundStyle(hover == c ? Color.brand : Color.primary)
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.page.opacity(0.9)))
                    .position(x: o.x + CaptureGeo.itemRadius + 52, y: o.y)
                    .opacity(Double(max(0, min(1, progress * 2 - 1))))
            }
        }
        .frame(width: CaptureGeo.size.width, height: CaptureGeo.size.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

struct CaptureMenu: View {
    let onPick: (CaptureChoice) -> Void
    @Environment(Router.self) private var router
    @State private var progress: CGFloat = 0
    @State private var hover: CaptureChoice?
    @State private var dragging = false
    @State private var moved = false
    @State private var wasOpen = false
    @State private var picked = 0

    /// 指がこれより離れたら、どちらも選ばない
    private let reach: CGFloat = 70

    var body: some View {
        let geo = CaptureGeo.self
        ZStack(alignment: .topLeading) {
            GooeyLayer(progress: progress, hover: hover)

            // ボタンの当たり判定
            Color.clear
                .frame(width: geo.bandWidth + 8, height: geo.size.height - geo.top)
                .contentShape(Rectangle())
                .position(x: geo.edge + (geo.bandWidth + 8) / 2, y: (geo.top + geo.size.height) / 2)
                .gesture(press)
                .accessibilityElement()
                .accessibilityLabel("課題を取り込む")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { router.showCapture = true }

            // タップで開いたときは、丸をタップして選ぶ
            if router.showCapture && !dragging {
                ForEach(CaptureChoice.allCases, id: \.self) { c in
                    Button { choose(c) } label: {
                        Color.clear
                            .frame(width: geo.itemRadius * 2 + 100, height: geo.itemRadius * 2 + 6)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .position(x: geo.target(c).x + 50, y: geo.target(c).y)
                    .accessibilityLabel(c.label)
                }
            }
        }
        .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        .coordinateSpace(.named("capture"))
        .onChange(of: router.showCapture) { _, v in
            withAnimation(v ? .spring(response: 0.5, dampingFraction: 0.62) : .spring(response: 0.36, dampingFraction: 0.85)) {
                progress = v ? 1 : 0
            }
            if !v { hover = nil }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: router.showCapture) { _, v in v }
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
                let dist = hypot(v.translation.width, v.translation.height)
                if dist > 10 { moved = true }
                guard moved else { return }
                let near = CaptureChoice.allCases
                    .map { c -> (CaptureChoice, CGFloat) in
                        let t = CaptureGeo.target(c)
                        return (c, hypot(v.location.x - t.x, v.location.y - t.y))
                    }
                    .min { $0.1 < $1.1 }
                let next = near.flatMap { $0.1 < reach ? $0.0 : nil }
                if next != hover {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { hover = next }
                }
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
                    router.showCapture = false
                }
            }
    }

    private func choose(_ c: CaptureChoice) {
        picked += 1
        router.showCapture = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { onPick(c) }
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
