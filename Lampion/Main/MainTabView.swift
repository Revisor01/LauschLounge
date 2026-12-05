import SwiftUI
import LampionKit

/// One tab per connected source, search and the mini player.
struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @State private var showsSettings = false
    @State private var showsHistory = false

    var body: some View {
        @Bindable var model = model
        TabView {
            if model.showsMusic {
                Tab("Music", systemImage: "music.note") {
                    tabRoot { MusicView() }
                }
            }
            if model.showsAudiobooks {
                Tab("Audiobooks", systemImage: "book.closed") {
                    tabRoot { AudiobookShelfView() }
                }
            }
            if model.showsPodcasts {
                Tab("Podcasts", systemImage: "mic") {
                    tabRoot { PodcastLibraryView() }
                }
            }
            if model.showsRadio {
                Tab("Radio", systemImage: "dot.radiowaves.left.and.right") {
                    tabRoot { RadioView() }
                }
            }
            Tab(role: .search) {
                tabRoot { SearchView() }
            }
        }
        .modifier(MiniPlayerPlacement())
        .sheet(isPresented: $model.showsNowPlaying) {
            NowPlayingView()
        }
        .sheet(isPresented: $showsSettings, onDismiss: { model.parentUnlocked = false }) {
            SettingsView()
        }
        .sheet(isPresented: $showsHistory) {
            HistoryView()
        }
        .sheet(isPresented: openingEpisode) {
            if let uri = notifications.opening, let episode = model.feeds.episode(uri: uri) {
                NavigationStack {
                    EpisodeDetailView(episode: episode, podcast: model.feeds.podcast(of: episode))
                }
            }
        }
    }

    private var notifications: EpisodeNotifications { .shared }

    /// Shows the episode a tapped notification points to, once its podcast is known here.
    private var openingEpisode: Binding<Bool> {
        Binding {
            notifications.opening.flatMap { model.feeds.episode(uri: $0) } != nil
        } set: { shown in
            if !shown { notifications.opening = nil }
        }
    }

    private func tabRoot<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        NavigationStack {
            content()
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        BackgroundActivityButton()
                    }
                    ToolbarItem(placement: .topBarLeading) {
                        ProfileButton()
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        AirPlayButton(usesTint: true)
                            .accessibilityLabel("Speaker")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("History", systemImage: "clock.arrow.circlepath") { showsHistory = true }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        if model.isLocked {
                            Button("For Parents", systemImage: "lock") {
                                Task { if await model.unlockForParents() { showsSettings = true } }
                            }
                        } else {
                            Button("Settings", systemImage: "gearshape") { showsSettings = true }
                        }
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
        if #available(iOS 26.1, *) {
            // Switched off rather than left out, so the tabs keep their state when playing starts.
            content.tabViewBottomAccessory(isEnabled: model.nowPlaying != nil) {
                MiniPlayer()
            }
        } else if #available(iOS 26, *) {
            content.tabViewBottomAccessory {
                if model.nowPlaying != nil { MiniPlayer() }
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
                if model.nowPlaying != nil {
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
