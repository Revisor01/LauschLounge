import SwiftUI
import Intents
import UserNotifications
import LauschLoungeKit

/// Entry point of Lausch Lounge.
@main
struct LauschLoungeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var session = ProfileSession.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Set before launch ends, so a tap that opened the app still reaches it.
        UNUserNotificationCenter.current().delegate = EpisodeNotifications.shared
        TipTransactions.listen()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                // A new profile starts with fresh screens, so nothing of the one before stays open.
                .id(session.active.id)
                .environment(session.model)
                .environment(session)
                .onOpenURL { url in
                    if url.host() == "now-playing", session.model.isSetUp { session.model.showsNowPlaying = true }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            session.model.scenePhaseChanged(phase)
            // Asked while the app is open, because a request from the car must not wait for the phone.
            if phase == .active, session.model.isSetUp, INPreferences.siriAuthorizationStatus() == .notDetermined {
                INPreferences.requestSiriAuthorization { _ in }
            }
        }
        // Kehrt dies zurück, friert das System die App ein; also erst, wenn die fertigen Dateien abgelegt sind.
        .backgroundTask(.urlSession(DownloadManager.sessionIdentifier)) { await AppModel.shared.downloads.backgroundEventsHandled() }
        .backgroundTask(.appRefresh(AppModel.refreshTask)) { await AppModel.shared.backgroundRefresh() }
    }
}

/// Shows the welcome until it was seen once, then the tabs.
struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            if !model.isSetUp {
                OnboardingView()
            } else {
                MainTabView()
            }
        }
        .tint(Theme.accent)
        .environment(\.linksLocked, model.isLocked)
        // Every link and linked text goes through here, sheets included.
        .environment(\.openURL, OpenURLAction { [locked = model.isLocked] url in
            LinkPolicy.opens(url, locked: locked) ? .systemAction : .discarded
        })
        .statusBarHidden(Appearance.shared.hidesStatusBar)
        // Menus, pickers and sheets take the window's tint, which SwiftUI does not update when the accent changes.
        .onChange(of: Theme.accent, initial: true) { _, color in
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                for window in scene.windows { window.tintColor = UIColor(color) }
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
