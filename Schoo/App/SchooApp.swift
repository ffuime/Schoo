import SwiftUI
import SwiftData

@main
struct SchooApp: App {
    @State private var router = Router()
    @State private var toast = ToastCenter()
    @State private var timer = FocusTimer()
    @AppStorage("appearance") private var appearance = Appearance.system.rawValue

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
                .preferredColorScheme((Appearance(rawValue: appearance) ?? .system).scheme)
        }
        .modelContainer(for: Store.models)
    }
}
