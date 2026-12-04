import SwiftUI
import LampionKit

/// The four listening tabs, search and the mini player.
struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @State private var showsSettings = false
    @State private var showsAssistant = false

    var body: some View {
        @Bindable var model = model
        TabView {
            Tab("Music", systemImage: "music.note") {
                tabRoot { MusicView() }
            }
            Tab("Audiobooks", systemImage: "book.closed") {
                tabRoot { AudiobookShelfView() }
            }
            Tab("Podcasts", systemImage: "mic") {
                tabRoot { PodcastLibraryView() }
            }
            Tab("Radio", systemImage: "dot.radiowaves.left.and.right") {
                tabRoot { RadioView() }
            }
            Tab(role: .search) {
                tabRoot { SearchView() }
            }
        }
        .modifier(MiniPlayerPlacement())
        .sheet(isPresented: $model.showsNowPlaying) {
            if model.offlineInFront { OfflinePlayerView() } else { NowPlayingView() }
        }
        .sheet(isPresented: $showsSettings) {
            SettingsView()
        }
        .sheet(isPresented: $showsAssistant) {
            AssistantView()
                .presentationDetents([.medium, .large])
        }
    }

    private func tabRoot<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        NavigationStack {
            content()
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { ConnectionBadge() }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Claude", systemImage: "sparkles") { showsAssistant = true }
                    }
                    ToolbarItem(placement: .topBarTrailing) { SpeakerButton() }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Settings", systemImage: "gearshape") { showsSettings = true }
                    }
                }
                .navigationDestination(for: MediaItem.self) { CollectionView(item: $0) }
                .modifier(LegacyMiniPlayerInset())
        }
    }
}

/// On iOS 26 the mini player sits in the tab bar accessory.
private struct MiniPlayerPlacement: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.tabViewBottomAccessory {
                if model.nowPlaying != nil || model.isStartingPlayback { MiniPlayer() }
            }
        } else {
            content
        }
    }
}

/// Before iOS 26 the mini player floats above the tab bar.
private struct LegacyMiniPlayerInset: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
        } else {
            content.safeAreaInset(edge: .bottom) {
                if model.nowPlaying != nil || model.isStartingPlayback {
                    MiniPlayer()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.bar, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .padding(.horizontal, 8)
                        .padding(.bottom, 4)
                }
            }
        }
    }
}

/// Shows when the connection is not live.
struct ConnectionBadge: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.state {
        case .connected, .signedOut:
            EmptyView()
        case .connecting:
            ProgressView()
                .accessibilityLabel("Connecting")
        case .failed(let reason):
            Button {
                Task { await model.connect() }
            } label: {
                Image(systemName: "wifi.exclamationmark")
                    .foregroundStyle(.orange)
            }
            .accessibilityLabel(Text("Offline: \(reason). Tap to retry."))
        case .needsSignIn:
            Button {
                model.signOut()
            } label: {
                Image(systemName: "person.crop.circle.badge.exclamationmark")
                    .foregroundStyle(.orange)
            }
            .accessibilityLabel("Sign in again")
        }
    }
}

/// One button for the speaker: shows where it plays, opens the picker.
struct SpeakerButton: View {
    @Environment(AppModel.self) private var model
    @State private var showsPicker = false

    private var speakerName: String { model.selectedPlayer?.name ?? String(localized: "none") }

    var body: some View {
        Button {
            showsPicker = true
        } label: {
            Label(model.selectedPlayer?.name ?? String(localized: "Speaker"), systemImage: "hifispeaker")
                .labelStyle(.iconOnly)
                .symbolEffect(.variableColor.iterative, options: .repeating, isActive: model.isPlaying)
        }
        .accessibilityLabel(Text("Speaker: \(speakerName)"))
        .sheet(isPresented: $showsPicker) {
            PlayerPickerView()
                .presentationDetents([.medium, .large])
        }
    }
}
