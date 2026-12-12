import SwiftUI
import SwiftData
import PhotosUI

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toast
    @Query(sort: \Subject.order) private var subjects: [Subject]
    @Query private var allTasks: [TaskItem]

    @State private var showCamera = false
    @State private var showPhotos = false
    @State private var photoItem: PhotosPickerItem?
    @State private var reading = false

    var body: some View {
        @Bindable var router = router
        ZStack {
            ForEach(AppTab.allCases) { t in
                let on = router.tab == t
                content(t)
                    .opacity(on ? 1 : 0)
                    .offset(x: on ? 0 : (t.rawValue < router.tab.rawValue ? -28 : 28))
                    .scaleEffect(on ? 1 : 0.98)
                    .allowsHitTesting(on)
                    .accessibilityHidden(!on)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 10) {
                TimerAccessory()
                TabBar()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 2)
        }
        .overlay(alignment: .leading) {
            CaptureBlob { openCapture() }
                .offset(y: 70)
                .opacity(router.showCapture ? 0 : 1)
        }
        .overlay {
            if router.showCapture {
                CaptureOverlay(
                    onCamera: { closeCapture(); showCamera = true },
                    onLibrary: { closeCapture(); showPhotos = true },
                    onClose: { closeCapture() }
                )
                .transition(.opacity)
            }
        }
        .overlay(alignment: .top) {
            ToastView().padding(.top, 4)
        }
        .sheet(isPresented: $router.showSettings) { SettingsView() }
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
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Reminders.refresh(allTasks) }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: router.showCapture)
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

    private func openCapture() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { router.showCapture = true }
    }

    private func closeCapture() {
        withAnimation(.snappy) { router.showCapture = false }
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
        withAnimation(.snappy) { router.tab = .tasks }
        toast.show(text.isEmpty ? "文字を読み取れませんでした。取り込み待ちで直してください" : "取り込み待ちに追加しました")
    }
}

// MARK: - タブバー（選択中は塗りアイコン）

struct TabBar: View {
    @Environment(Router.self) private var router

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { t in
                let on = router.tab == t
                Button {
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { router.tab = t }
                } label: {
                    Icon(t.icon, filled: on, size: 28)
                        .foregroundStyle(on ? Color.primary : Color.secondary)
                        .phaseAnimator([1.0, 1.24, 1.0], trigger: on) { view, scale in
                            view.scaleEffect(on ? scale : 1)
                        } animation: { _ in
                            .spring(response: 0.2, dampingFraction: 0.5)
                        }
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal, 6)
        .glassEffect(.regular.interactive(), in: .capsule)
        .sensoryFeedback(.selection, trigger: router.tab)
    }
}

// MARK: - タイマー（背景のグラデーションで残りの長さを表す）

struct TimerAccessory: View {
    @Environment(FocusTimer.self) private var timer
    @State private var showSheet = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let left = timer.remaining(at: ctx.date)
            let ended = timer.running && left <= 0
            HStack(spacing: 10) {
                Button { showSheet = true } label: {
                    HStack(spacing: 10) {
                        Icon("Stopwatch", size: 22)
                        Text(timer.name)
                            .font(.seed(15, .bold))
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(ended ? "終了" : FocusTimer.format(left))
                            .font(.seed(15, .bold))
                            .monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("タイマー、\(timer.name)、残り\(FocusTimer.format(left))")
                .accessibilityHint("設定を開きます")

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
            .frame(height: 52)
            .background(alignment: .leading) {
                GeometryReader { g in
                    LinearGradient(
                        colors: ended
                            ? [Color.danger.opacity(0.35), Color.danger.opacity(0.2)]
                            : [Color.brand.opacity(0.55), Color.brand.opacity(0.32), Color.brand.opacity(0.18)],
                        startPoint: .leading, endPoint: .trailing)
                    .frame(width: g.size.width * (ended ? 1 : timer.fraction(at: ctx.date)))
                    .animation(.linear(duration: 1), value: left)
                }
            }
            .clipShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
        }
        .sheet(isPresented: $showSheet) {
            TimerSheet().presentationDetents([.medium, .large])
        }
        .sensoryFeedback(.selection, trigger: timer.running)
    }
}

struct TimerSheet: View {
    @Environment(FocusTimer.self) private var timer
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var timer = timer
        NavigationStack {
            Form {
                Section {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        VStack(spacing: 12) {
                            Text(FocusTimer.format(timer.remaining(at: ctx.date)))
                                .font(.seed(56, .heavy))
                                .monospacedDigit()
                                .frame(maxWidth: .infinity)
                            ProgressBar(value: timer.fraction(at: ctx.date), color: .brand, height: 8)
                        }
                        .padding(.vertical, 8)
                    }
                    .listRowBackground(Color.clear)
                }
                Section("やること") {
                    TextField("やること", text: $timer.name)
                }
                Section("時間") {
                    Picker("時間", selection: Binding(
                        get: { Int(timer.total / 60) },
                        set: { timer.set(minutes: $0) })) {
                        ForEach([5, 10, 15, 25, 45, 60], id: \.self) { Text("\($0)分").tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                Section {
                    Button(timer.running ? "一時停止" : "開始する") { timer.toggle() }
                    Button("最初から") { timer.reset() }
                }
            }
            .navigationTitle("タイマー")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完了") { dismiss() } }
            }
        }
    }
}

// MARK: - 左端の取り込みボタン

struct BlobShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addCurve(to: CGPoint(x: r.minX + w, y: r.minY + h * 0.5),
                   control1: CGPoint(x: r.minX, y: r.minY + h * 0.23),
                   control2: CGPoint(x: r.minX + w, y: r.minY + h * 0.26))
        p.addCurve(to: CGPoint(x: r.minX, y: r.maxY),
                   control1: CGPoint(x: r.minX + w, y: r.minY + h * 0.74),
                   control2: CGPoint(x: r.minX, y: r.minY + h * 0.77))
        p.closeSubpath()
        return p
    }
}

struct CaptureBlob: View {
    let open: () -> Void

    var body: some View {
        Icon("Camera", size: 20)
            .offset(x: -8)
            .frame(width: 40, height: 130)
            .contentShape(BlobShape())
            .glassEffect(.regular.interactive(), in: BlobShape())
            .onTapGesture(perform: open)
            .gesture(DragGesture(minimumDistance: 8).onChanged { v in
                if v.translation.width > 24 { open() }
            })
            .accessibilityElement()
            .accessibilityLabel("課題を取り込む")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { open() }
    }
}

struct CaptureOverlay: View {
    let onCamera: () -> Void
    let onLibrary: () -> Void
    let onClose: () -> Void
    @State private var appear = false

    var body: some View {
        ZStack(alignment: .leading) {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color.black.opacity(0.18))
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)
                .accessibilityLabel("閉じる")
                .accessibilityAddTraits(.isButton)

            VStack(alignment: .leading, spacing: 16) {
                Text("課題を取り込む").font(.seed(24, .heavy))
                Text("スクショや配布プリントから\n題名・科目・期限を読み取ります")
                    .font(.seed(14))
                    .foregroundStyle(.secondary)
                GlassEffectContainer(spacing: 20) {
                    HStack(spacing: 20) {
                        big("Camera", "カメラで撮る", onCamera)
                        big("Gallery", "ライブラリから\n取り込む", onLibrary)
                    }
                }
            }
            .padding(.leading, 28)
            .padding(.trailing, 20)
            .scaleEffect(appear ? 1 : 0.5, anchor: .leading)
            .opacity(appear ? 1 : 0)
        }
        .onAppear {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.72)) { appear = true }
        }
    }

    private func big(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Icon(icon, filled: true, size: 32)
                    .frame(width: 84, height: 84)
                    .glassEffect(.regular.interactive(), in: .circle)
                Text(label)
                    .font(.seed(13, .bold))
                    .multilineTextAlignment(.center)
            }
        }
        .buttonStyle(.plain)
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
