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
    @State private var keyboardHeight: CGFloat = 0

    /// タブバー・タイマーに加えて、取り込みボタンのぶんも空ける（最後の行が隠れないように）
    private let extraBottom: CGFloat = 150

    private var layout: some View {
        let dimmed = router.showCapture
        // 画面全体はキーボードを無視する（タブバーとタイマーはネイティブのタブバーと同じく動かない）。
        // 中身と取り込みボタンだけ、キーボードの高さぶん自分でよける。
        return GeometryReader { geo in
            let safeBottom = geo.safeAreaInsets.bottom
            let kb = max(0, keyboardHeight - safeBottom)
            ZStack(alignment: .bottomLeading) {
                // タブの中身。切り替えはアニメーションしない（画面遷移だけ動かす）
                tabContent
                    .environment(\.tabBottomInset, kb > 0 ? kb : barHeight + extraBottom)
                    .blur(radius: dimmed ? 16 : 0)

                BottomBar()
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barHeight = $0 }
                    .blur(radius: dimmed ? 16 : 0)

                if dimmed {
                    Color.black.opacity(0.62)
                        .ignoresSafeArea()
                        .onTapGesture { router.showCapture = false }
                        .transition(.opacity)
                        .accessibilityLabel("閉じる")
                        .accessibilityAddTraits(.isButton)
                }

                captureLayer(bottom: kb > 0 ? kb + 6 : barHeight - BottomBar.topPadding + 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea(.keyboard)
        .animation(.easeOut(duration: 0.22), value: dimmed)
        .animation(.spring(response: 0.32, dampingFraction: 0.9), value: keyboardHeight)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { n in
            guard let f = n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let screen = UIScreen.main.bounds.height
            keyboardHeight = f.minY >= screen ? 0 : f.height
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            keyboardHeight = 0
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

    /// 取り込みボタン。詳細画面では液体が左の端へ引っ込んで消える
    private func captureLayer(bottom: CGFloat) -> some View {
        let visible = router.atRoot
        return CaptureMenu(present: visible, onPick: pick)
            .offset(x: -CaptureGeo.edge)
            .padding(.bottom, bottom)
            .allowsHitTesting(visible)
            .accessibilityHidden(!visible)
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

    /// 画像を読み取って「取り込み待ち」に入れる。AI が使えれば AI で課題を取り出す
    private func read(_ image: UIImage) async {
        guard !reading else { return }
        reading = true
        defer { reading = false }
        toast.show("文字を読み取っています…")
        let text = await OCR.recognize(image)
        let jpeg = OCR.jpeg(image)
        var note = ""

        if AI.ready {
            toast.show("AIで課題を読み取っています…")
            do {
                let found = try await AI.extractTasks(ocrText: text, image: image, subjects: subjects.map(\.name))
                if !found.isEmpty {
                    for t in found {
                        let known = subjects.contains { $0.name == t.subject }
                        let c = Candidate(title: t.title, subjectName: known ? t.subject : "", due: t.due,
                                          ocrText: text, imageData: jpeg)
                        c.how = t.how
                        c.est = t.estMinutes
                        c.steps = t.steps.joined(separator: "\n")
                        c.byAI = true
                        context.insert(c)
                    }
                    router.tab = .tasks
                    toast.show("AIが課題を\(found.count)件見つけました。取り込み待ちで確かめてください")
                    return
                }
                note = "AIは課題を見つけられませんでした。"
            } catch {
                note = "AI：\(error.localizedDescription)。"
            }
        }

        let parsed = QuickParser.parseOCR(text, subjects: subjects)
        let c = Candidate(title: parsed.title, subjectName: parsed.subject?.name ?? "", due: parsed.due,
                          ocrText: text, imageData: jpeg)
        context.insert(c)
        router.tab = .tasks
        toast.show(note + (text.isEmpty ? "文字を読み取れませんでした。取り込み待ちで直してください" : "取り込み待ちに追加しました"))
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

// MARK: - タブバー（Claude の iOS アプリと同じ動き）
// 選んだタブへピルが伸びながら移り（進む側の端が先に動き、後ろの端が追いつく）、
// タブバーをなぞると指の下のタブへ移り、なぞっているあいだだけ名前の吹き出しが出る。

struct TabBar: View {
    @Environment(Router.self) private var router
    /// ピルの左端・右端（タブの番号の単位）
    @State private var lead: CGFloat = 0
    @State private var trail: CGFloat = 1
    @State private var tip: AppTab?
    @State private var barWidth: CGFloat = 1

    private let pillSize = CGSize(width: 66, height: 46)

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { t in
                let on = router.tab == t
                Button { router.select(t) } label: {
                    Icon(t.icon, filled: on, size: 26)
                        .foregroundStyle(on ? Color.primary : Color.secondary)
                        .animation(.easeOut(duration: 0.18), value: on)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.title)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityHint(on ? "もう一度押すといちばん上に戻ります" : "")
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { barWidth = $0 }
        .background(alignment: .topLeading) {
            GeometryReader { g in
                let w = g.size.width / CGFloat(AppTab.allCases.count)
                let inset = max(0, (w - pillSize.width) / 2)
                Capsule()
                    .fill(Color.well)
                    .frame(width: max(pillSize.height, (trail - lead) * w - inset * 2), height: pillSize.height)
                    .offset(x: lead * w + inset, y: (g.size.height - pillSize.height) / 2)
            }
        }
        .overlay(alignment: .topLeading) {
            GeometryReader { g in
                let w = g.size.width / CGFloat(AppTab.allCases.count)
                if let tip {
                    Text(tip.title)
                        .font(.seed(13, .bold))
                        .foregroundStyle(Color(.systemBackground))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.primary))
                        .fixedSize()
                        .position(x: (CGFloat(tip.rawValue) + 0.5) * w, y: -12)
                        .transition(.scale(scale: 0.6, anchor: .bottom).combined(with: .opacity))
                        .id(tip)
                        .allowsHitTesting(false)
                }
            }
        }
        .onAppear {
            lead = CGFloat(router.tab.rawValue)
            trail = lead + 1
        }
        .simultaneousGesture(slide)
        .onChange(of: router.tab) { old, new in
            let i = CGFloat(new.rawValue)
            let fast = Animation.spring(response: 0.26, dampingFraction: 0.82)
            let slow = Animation.spring(response: 0.48, dampingFraction: 0.8)
            if new.rawValue > old.rawValue {
                withAnimation(fast) { trail = i + 1 }
                withAnimation(slow) { lead = i }
            } else {
                withAnimation(fast) { lead = i }
                withAnimation(slow) { trail = i + 1 }
            }
        }
        .sensoryFeedback(.selection, trigger: router.tab)
        .sensoryFeedback(.impact(weight: .light), trigger: router.reselect)
    }

    /// タブバーの上を指でなぞると、指の下のタブへ移る。なぞっているあいだだけ名前を出す
    private var slide: some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { v in
                let n = AppTab.allCases.count
                let w = max(1, barWidth / CGFloat(n))
                let i = min(n - 1, max(0, Int(v.location.x / w)))
                guard let t = AppTab(rawValue: i) else { return }
                if router.tab != t { router.tab = t }
                if tip != t {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) { tip = t }
                }
            }
            .onEnded { _ in
                // 指を離した瞬間に消す
                tip = nil
            }
    }
}

// MARK: - タイマー（Apple Music のミニプレーヤーのような Liquid Glass の帯）

extension Color {
    /// タイマーの背景の、時間が過ぎたほうの薄い灰色
    static let timerGray = Color.dynamic("ECECF0", "2A2A2E")
    /// 残り時間のパステル（桃 → 藤 → 空）
    static let pastelPeach = Color.dynamic("FFD6E4", "4A2D42")
    static let pastelLilac = Color.dynamic("DED3FF", "3A3260")
    static let pastelSky = Color.dynamic("CDE8FF", "253F58")
}

/// 残りのぶんはパステルのグラデーション、過ぎたぶんは薄い灰色。境目が残り時間の割合の位置に来る
struct TimerGradient: View {
    let fraction: Double
    var ended = false
    /// 境目のぼかし幅（全体に対する割合）
    var softness: Double = 0.12

    var body: some View {
        let f = max(0, min(1, fraction))
        if ended {
            LinearGradient(colors: [Color.pastelDanger, Color.pastelPeach], startPoint: .leading, endPoint: .trailing)
        } else {
            let l1 = f * 0.5
            let l2 = max(l1, f - softness / 2)
            let l3 = min(1, max(l2 + 0.001, f + softness / 2))
            LinearGradient(stops: [
                .init(color: .pastelPeach, location: 0),
                .init(color: .pastelLilac, location: l1),
                .init(color: .pastelSky, location: l2),
                .init(color: .timerGray, location: l3),
                .init(color: .timerGray, location: 1)
            ], startPoint: .leading, endPoint: .trailing)
        }
    }
}

/// 再生⇄停止のアイコン。いまのアイコンが 1 → 0 に縮み、次のアイコンが 0 → 1 へ弾んで出る
struct PlayPauseIcon: View {
    let playing: Bool
    var size: CGFloat
    @State private var shown: Bool?
    @State private var scale: CGFloat = 1

    var body: some View {
        Icon((shown ?? playing) ? "Pause" : "Play", filled: true, size: size)
            .scaleEffect(scale)
            .onChange(of: playing) { _, v in
                withAnimation(.easeIn(duration: 0.11)) {
                    scale = 0.001
                } completion: {
                    shown = v
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.48)) { scale = 1 }
                }
            }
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
                    PlayPauseIcon(playing: timer.running && !ended, size: 20)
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
                    .opacity(0.95)
            }
            .clipShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
            .onChange(of: ended) { _, v in if v { timer.finish() } }
        }
        .sensoryFeedback(.selection, trigger: timer.running)
        .sensoryFeedback(.success, trigger: timer.pausedRemaining <= 0 && !timer.running) { _, v in v }
    }
}

// MARK: - 夜風の背景（集中を邪魔しない、ゆっくりした動き）

struct NightBreeze: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 風の筋（位置・長さ・速さ・濃さ）。毎回同じ並びになるよう固定値で作る
    private static let streaks: [(y: Double, len: Double, speed: Double, alpha: Double, phase: Double)] =
        (0..<16).map { i in
            let r = { (k: Double) in (sin(Double(i) * 12.9898 + k * 78.233) * 43758.5453).truncatingRemainder(dividingBy: 1) }
            return (y: abs(r(1)), len: 60 + abs(r(2)) * 140, speed: 6 + abs(r(3)) * 14,
                    alpha: 0.035 + abs(r(4)) * 0.06, phase: abs(r(5)))
        }

    var body: some View {
        // 30fps で十分（ゆっくり動くだけなので）。動きを減らす設定なら止める
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: "05070D")))

                // 夜空のにじみ（大きくぼかした光が、数十秒かけて漂う）
                let glows: [(Color, Double, Double, Double)] = [
                    (Color(hex: "1C2B52"), 0.30, 0.25, 47),
                    (Color(hex: "2B1E52"), 0.75, 0.55, 61),
                    (Color(hex: "0E3A45"), 0.40, 0.85, 53)
                ]
                for (c, x, y, period) in glows {
                    let a = t * 2 * .pi / period
                    let cx = size.width * (x + 0.12 * sin(a))
                    let cy = size.height * (y + 0.08 * cos(a * 0.8))
                    let r = max(size.width, size.height) * 0.55
                    ctx.fill(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)),
                             with: .radialGradient(Gradient(colors: [c.opacity(0.75), c.opacity(0)]),
                                                   center: CGPoint(x: cx, y: cy), startRadius: 0, endRadius: r))
                }

                // 風の筋（左から右へ、ゆっくり流れる）
                for s in Self.streaks {
                    let span = size.width + s.len * 2
                    let x = (s.phase * span + t * s.speed).truncatingRemainder(dividingBy: span) - s.len
                    let y = size.height * s.y + 6 * sin(t * 0.3 + s.phase * 6)
                    let rect = CGRect(x: x, y: y, width: s.len, height: 1.2)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 0.6),
                             with: .linearGradient(Gradient(colors: [.white.opacity(0), .white.opacity(s.alpha), .white.opacity(0)]),
                                                   startPoint: CGPoint(x: rect.minX, y: y), endPoint: CGPoint(x: rect.maxX, y: y)))
                }
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - タイマーのシート（Apple Music の再生画面のような操作）

struct TimerScreen: View {
    @Environment(FocusTimer.self) private var timer
    @State private var scrub: TimeInterval?

    static let presets = [5, 10, 15, 25, 30, 45, 60, 90]

    var body: some View {
        @Bindable var timer = timer
        VStack(spacing: 0) {
            Spacer(minLength: 40)

            VStack(spacing: 6) {
                InputField("やること", text: $timer.name, size: 26, weight: .heavy, alignment: .center,
                           color: .white, returnKey: .done)
                if !timer.subjectName.isEmpty {
                    Text(timer.subjectName).font(.seed(15, .bold)).foregroundStyle(.white.opacity(0.6))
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
                    .foregroundStyle(.white.opacity(0.55))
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
                    PlayPauseIcon(playing: timer.running, size: 60)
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
                Text("時間").font(.seed(13, .bold)).foregroundStyle(.white.opacity(0.55))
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
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground { NightBreeze() }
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
    static let size = CGSize(width: 380, height: 290)

    /// 閉じているとき：画面の端から、裾がなめらかに消えていくふくらみ
    static let bump = CGPoint(x: edge, y: 206)
    /// ふくらみの高さ（画面の内側へ出る量）と、上下の広がり（中心から裾まで）
    static let bumpDepth: CGFloat = 34
    static let bumpSpread: CGFloat = 84

    /// 開いたとき：端から離れた縦長のカプセル
    static let capsule = CGPoint(x: edge + 16 + 26, y: 186)
    static let capsuleR = CGSize(width: 26, height: 56)
    static let itemGap: CGFloat = 27
    /// カプセルが出始める位置（ふくらみの中）
    static let seed = CGPoint(x: edge - 4, y: bump.y)
    static let seedR = CGSize(width: 26, height: 46)

    static func item(_ c: CaptureChoice) -> CGPoint {
        CGPoint(x: capsule.x, y: capsule.y + (c == .camera ? -itemGap : itemGap))
    }

    /// 閉じているときのアイコンの位置
    static var handleIcon: CGPoint { CGPoint(x: edge + 15, y: bump.y) }

    static var labelX: CGFloat { capsule.x + capsuleR.width + 14 }

    /// 選べる行（カプセルから文字の先まで）
    static func row(_ c: CaptureChoice) -> CGRect {
        let p = item(c)
        return CGRect(x: capsule.x - capsuleR.width - 6, y: p.y - itemGap, width: 300, height: itemGap * 2)
    }

    /// 閉じているときに押せる範囲
    static var handle: CGRect {
        CGRect(x: edge, y: bump.y - 56, width: 48, height: 112)
    }

    static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }

    /// 端からのふくらみ。中央は平らに近く、上下の裾は細く長く端へ消えていく（ベジェ曲線でつなぐ）
    static func bell(amount: CGFloat, time t: Double, wobble: CGFloat) -> Path {
        let n = 30
        var pts: [CGPoint] = [CGPoint(x: edge - 40, y: bump.y - bumpSpread - 24)]
        for i in 0...n {
            let u = -1 + 2 * CGFloat(i) / CGFloat(n)
            let f = 1 / (1 + pow(abs(u) / 0.44, 4))
            let w = 1 + wobble * CGFloat(sin(Double(u) * 5 + t * 2.3))
            pts.append(CGPoint(x: edge - 4 + bumpDepth * amount * f * w, y: bump.y + u * bumpSpread))
        }
        pts.append(CGPoint(x: edge - 40, y: bump.y + bumpSpread + 24))
        return LiquidPath.closed(pts)
    }
}

/// 液体の本体。Canvas に Path（ベジェ曲線）で描き、ぼかし＋しきい値で溶け合わせる。
/// - progress: 0 で端のふくらみ、1 で離れたカプセル（ばねで 1 を少し越える）
/// - presence: 0 で端へ引っ込んで消える（詳細画面）、1 で出ている
/// - nub: 選びかけの項目の横にできる小さなふくらみ（0〜1）
struct CaptureLiquid: View, Animatable {
    var progress: CGFloat
    var presence: CGFloat
    var nub: CGFloat
    var nubY: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(progress, presence), AnimatablePair(nub, nubY)) }
        set {
            progress = newValue.first.first
            presence = newValue.first.second
            nub = newValue.second.first
            nubY = newValue.second.second
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let g = CaptureGeo.self
        let p = max(0, min(1, progress))
        let s = max(0, min(1, presence))
        // 動いている最中ほど大きく揺れる
        let travel = CGFloat(sin(Double(p) * .pi))
        let retreat = CGFloat(sin(Double(s) * .pi))
        let moving = (progress > 0.001 && progress < 0.999) || (presence > 0.001 && presence < 0.999)
        TimelineView(.animation(minimumInterval: nil, paused: !(moving || progress > 0.5) || reduceMotion)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, _ in
                ctx.addFilter(.alphaThreshold(min: 0.5, color: .primary))
                ctx.addFilter(.blur(radius: 9))
                ctx.drawLayer { l in
                    let fill = GraphicsContext.Shading.color(.black)
                    let wob: CGFloat = reduceMotion ? 0 : 1

                    // 端の帯（画面の外）。カプセルが分かれるとき、ここから糸を引くように切れる
                    l.fill(Path(CGRect(x: 0, y: g.bump.y - 60, width: g.edge - 6, height: 120)), with: fill)

                    // 端のふくらみ（開くと端へ引っ込む。詳細画面でも引っ込む）
                    l.fill(g.bell(amount: s * (1 - 0.85 * p), time: t, wobble: wob * (0.05 * travel + 0.06 * retreat)),
                           with: fill)

                    // 分かれて出ていくカプセル。進む向きに伸び、体積を保つように縦に縮む
                    if progress > 0.001 {
                        let c = CGPoint(x: g.lerp(g.seed.x, g.capsule.x, progress),
                                        y: g.lerp(g.seed.y, g.capsule.y, progress))
                        let rx = g.lerp(g.seedR.width, g.capsuleR.width, progress) + 9 * travel
                        let ry = g.lerp(g.seedR.height, g.capsuleR.height, progress) - 6 * travel
                        l.fill(LiquidPath.blob(center: c, rx: rx, ry: ry, squareness: 2 + 1.4 * p,
                                               time: t, wobble: wob * (0.08 * travel + 0.018 * p), seed: 0.7),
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
        }
        .frame(width: g.size.width, height: g.size.height)
        .allowsHitTesting(false)
    }
}

struct CaptureMenu: View {
    /// false にすると液体が左の端へ引っ込んで消える
    let present: Bool
    let onPick: (CaptureChoice) -> Void
    @Environment(Router.self) private var router
    @State private var progress: CGFloat = 0
    @State private var presence: CGFloat = 1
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
        let s = max(0, min(1, presence))
        let open = router.showCapture
        ZStack(alignment: .topLeading) {
            CaptureLiquid(progress: progress, presence: presence, nub: nub, nubY: nubY)

            // アイコン。カメラのアイコンは、閉じているときはボタンの印で、開くとカメラの項目へ移る
            ForEach(CaptureChoice.allCases, id: \.self) { c in
                let on = hover == c
                let at = g.item(c)
                let from = c == .camera ? g.handleIcon : CGPoint(x: g.seed.x, y: g.seed.y)
                Icon(c.icon, filled: on, size: c == .camera ? g.lerp(21, 24, p) : 24)
                    .foregroundStyle(Color(.systemBackground))
                    .scaleEffect(on ? 1.18 : 1)
                    .position(x: g.lerp(from.x, at.x, progress), y: g.lerp(from.y, at.y, progress))
                    .opacity(c == .camera ? Double(s) : Double(max(0, min(1, p * 2.2 - 1.1))))
                    .allowsHitTesting(false)
            }

            // 右の文字（白）。選びかけの項目は大きくなり、白く光る
            ForEach(CaptureChoice.allCases, id: \.self) { c in
                let on = hover == c
                Text(c.label)
                    .font(.seed(17, .heavy))
                    .foregroundStyle(.white)
                    .shadow(color: .white.opacity(on ? 0.85 : 0), radius: on ? 10 : 0)
                    .scaleEffect(on ? 1.22 : 1, anchor: .leading)
                    .fixedSize()
                    .frame(width: 250, alignment: .leading)
                    .offset(x: (1 - p) * -24)
                    .position(x: g.labelX + 125, y: g.item(c).y)
                    .opacity(Double(max(0, min(1, p * 2.5 - 1.5))))
                    .animation(.spring(response: 0.3, dampingFraction: 0.7), value: on)
                    .allowsHitTesting(false)
            }

            // 閉じているときに押す場所（端のふくらみ）
            if (!open || dragging) && present {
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
        .onAppear { presence = present ? 1 : 0 }
        .onChange(of: present) { _, v in
            withAnimation(v ? .spring(response: 0.55, dampingFraction: 0.62) : .spring(response: 0.45, dampingFraction: 0.85)) {
                presence = v ? 1 : 0
            }
        }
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
