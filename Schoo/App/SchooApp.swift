import SwiftUI
import SwiftData

@main
struct SchooApp: App {
    @State private var router = Router()
    @State private var toast = ToastCenter()
    @State private var timer = FocusTimer()

    init() {
        Theme.configureAppearance()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(router)
                .environment(toast)
                .environment(timer)
                .font(.seed(16))
        }
        .modelContainer(for: Store.models)
    }
}
