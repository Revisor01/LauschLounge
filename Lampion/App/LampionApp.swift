import SwiftUI
import LampionKit

/// Entry point of Lampion.
@main
struct LampionApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(Theme.accent)
                .onOpenURL { url in
                    if url.host() == "now-playing", model.account != nil { model.showsNowPlaying = true }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            model.scenePhaseChanged(phase)
        }
        // The model's download session takes the finished files; the system only needs the app awake.
        .backgroundTask(.urlSession(DownloadManager.sessionIdentifier)) {}
    }
}

/// Shows sign-in until an account exists, then the tabs.
struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            if model.account == nil {
                OnboardingView()
            } else {
                MainTabView()
            }
        }
        .alert(
            "Something went wrong",
            isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }),
            presenting: model.errorMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }
}
