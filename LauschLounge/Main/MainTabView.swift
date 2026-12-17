import SwiftUI
import LauschLoungeKit
import StoreKit

/// One tab per connected source, search and the mini player.
struct MainTabView: View {
    @Environment(AppModel.self) private var model
    @State private var showsSettings = false
    @State private var showsHistory = false
    @State private var showsAssistant = false
    @State private var selected = "music"
    @State private var asksSupport = false
    @Environment(\.requestReview) private var requestReview
    @State private var paths: [String: NavigationPath] = [:]
    @AppStorage(PlayerPanel.wantedKey, store: ActiveProfile.defaults) private var wantsPanel = true
    @State private var panelFits = false

    private var showsPanel: Bool {
        PlayerPanel.shows(fits: panelFits, wanted: wantsPanel, playing: model.nowPlaying != nil)
    }

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 0) {
            tabs
                .modifier(MiniPlayerPlacement())
            if showsPanel {
                NowPlayingView()
                    .frame(width: PlayerPanel.width)
                    .overlay(alignment: .leading) { Divider().ignoresSafeArea() }
                    .transition(.move(edge: .trailing))
            }
        }
        .environment(\.playerPanelShown, showsPanel)
        .animation(.smooth(duration: 0.3), value: showsPanel)
        .onGeometryChange(for: Bool.self) { PlayerPanel.fits(width: $0.size.width, height: $0.size.height) } action: { panelFits = $0 }
        .onAppear { keepSelectionShown(); model.appLaunched() }
        .onChange(of: model.showsNowPlaying) { _, shown in if !shown { model.askIfDue() } }
        .onChange(of: model.pendingAsk) { _, ask in
            guard let ask else { return }
            model.asked(ask)
            switch ask {
            case .review: requestReview()
            case .support: asksSupport = true
            }
        }
        .sheet(isPresented: $asksSupport) { SupportView(asking: true) }
        .onChange(of: shownTabs) { keepSelectionShown() }
        .onChange(of: model.openingPage) { _, page in
            guard let page else { return }
            model.openingPage = nil
            show(page)
        }
        // Beside the panel the same player would open twice.
        .sheet(isPresented: Binding { model.showsNowPlaying && !showsPanel } set: { model.showsNowPlaying = $0 }) {
            NowPlayingView()
        }
        .sheet(isPresented: $showsSettings, onDismiss: { model.parentUnlocked = false }) {
            SettingsView()
        }
        // Locked again in the background: the settings must not wait open for the child.
        .onChange(of: model.isLocked) { _, locked in
            if locked { showsSettings = false }
        }
        .sheet(isPresented: $showsHistory) {
            HistoryView()
        }
        .sheet(isPresented: $showsAssistant) {
            AssistantView()
                .presentationDetents([.medium, .large])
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

    @ViewBuilder
    private var tabs: some View {
        if #available(iOS 18, *) {
            currentTabs
        } else {
            classicTabs
        }
    }

    @available(iOS 18, *)
    private var currentTabs: some View {
        TabView(selection: $selected) {
            if model.showsMusic {
                Tab("Music", systemImage: "music.note", value: "music") {
                    tabRoot("music") { MusicView() }
                }
            }
            if model.showsAudiobooks {
                Tab("Audiobooks", systemImage: "book.closed", value: "audiobooks") {
                    tabRoot("audiobooks") { AudiobookShelfView() }
                }
            }
            if model.showsPodcasts {
                Tab("Podcasts", systemImage: "mic", value: "podcasts") {
                    tabRoot("podcasts") { PodcastLibraryView() }
                }
            }
            if model.showsRadio {
                Tab("Radio", systemImage: "dot.radiowaves.left.and.right", value: "radio") {
                    tabRoot("radio") { RadioView() }
                }
            }
            Tab(value: "search", role: .search) {
                tabRoot("search") { SearchView() }
            }
        }
    }

    /// The tab bar before iOS 18, without the search role.
    private var classicTabs: some View {
        TabView(selection: $selected) {
            if model.showsMusic {
                tabRoot("music") { MusicView() }
                    .tabItem { Label("Music", systemImage: "music.note") }.tag("music")
            }
            if model.showsAudiobooks {
                tabRoot("audiobooks") { AudiobookShelfView() }
                    .tabItem { Label("Audiobooks", systemImage: "book.closed") }.tag("audiobooks")
            }
            if model.showsPodcasts {
                tabRoot("podcasts") { PodcastLibraryView() }
                    .tabItem { Label("Podcasts", systemImage: "mic") }.tag("podcasts")
            }
            if model.showsRadio {
                tabRoot("radio") { RadioView() }
                    .tabItem { Label("Radio", systemImage: "dot.radiowaves.left.and.right") }.tag("radio")
            }
            tabRoot("search") { SearchView() }
                .tabItem { Label("Search", systemImage: "magnifyingglass") }.tag("search")
        }
    }

    /// Shows the episode a tapped notification points to, once its podcast is known here.
    private var openingEpisode: Binding<Bool> {
        Binding {
            notifications.opening.flatMap { model.feeds.episode(uri: $0) } != nil
        } set: { shown in
            if !shown { notifications.opening = nil }
        }
    }

    private var shownTabs: [String] {
        [model.showsMusic ? "music" : nil, model.showsAudiobooks ? "audiobooks" : nil,
         model.showsPodcasts ? "podcasts" : nil, model.showsRadio ? "radio" : nil].compactMap { $0 } + ["search"]
    }

    private func keepSelectionShown() {
        if !shownTabs.contains(selected) { selected = shownTabs[0] }
    }

    /// Opens a page the player or the history asked for in the tab it belongs to, or in the one shown when that tab is off.
    private func show(_ page: MediaItem) {
        // A station has no page of its own; its tab is where it lives.
        if page.mediaType == .radio {
            if model.showsRadio { selected = "radio" }
            return
        }
        let home: String? = switch page.mediaType {
        case .album, .artist, .playlist: model.showsMusic ? "music" : nil
        case .podcast, .podcastEpisode: model.showsPodcasts ? "podcasts" : nil
        case .audiobook: model.showsAudiobooks ? "audiobooks" : nil
        default: nil
        }
        let tab = home ?? selected
        selected = tab
        paths[tab, default: NavigationPath()].append(page)
    }

    private func path(_ tab: String) -> Binding<NavigationPath> {
        Binding { paths[tab] ?? NavigationPath() } set: { paths[tab] = $0 }
    }

    private func tabRoot<Content: View>(_ tab: String, @ViewBuilder _ content: () -> Content) -> some View {
        NavigationStack(path: path(tab)) {
            content()
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        BackgroundActivityButton()
                    }
                    ToolbarItem(placement: .topBarLeading) {
                        ProfileButton()
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        if panelFits, model.nowPlaying != nil {
                            Button(wantsPanel ? "Hide Player" : "Show Player", systemImage: "sidebar.right") { wantsPanel.toggle() }
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        AirPlayButton(usesTint: true)
                            .accessibilityLabel("Speaker")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        if AssistantModel.offered, !model.profile.isChild, model.assistant.hasKey {
                            Button("Claude", systemImage: "sparkles") { showsAssistant = true }
                        }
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
        }
        // On the stack, not its first page, so the player stays on every page pushed onto it.
        .modifier(LegacyMiniPlayerInset())
    }
}

/// On iOS 26 the mini player sits in the tab bar accessory, except for children, who keep it in sight.
private struct MiniPlayerPlacement: ViewModifier {
    @Environment(AppModel.self) private var model

    @Environment(\.playerPanelShown) private var panelShown

    func body(content: Content) -> some View {
        if model.profile.isChild {
            content
        } else if #available(iOS 26.1, *) {
            // Switched off rather than left out, so the tabs keep their state when playing starts.
            content.tabViewBottomAccessory(isEnabled: model.nowPlaying != nil && !panelShown) {
                MiniPlayer()
            }
        } else if #available(iOS 26, *) {
            content.tabViewBottomAccessory {
                if model.nowPlaying != nil, !panelShown { MiniPlayer() }
            }
        } else {
            content
        }
    }
}

/// Before iOS 26, and always for children, the mini player floats above the tab bar.
private struct LegacyMiniPlayerInset: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.playerPanelShown) private var panelShown

    func body(content: Content) -> some View {
        if #available(iOS 26, *), !model.profile.isChild {
            content
        } else {
            content.safeAreaInset(edge: .bottom) {
                if model.nowPlaying != nil, !panelShown {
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

extension EnvironmentValues {
    /// The player stands beside the library, so the bar below gives way.
    @Entry var playerPanelShown = false
    /// A child's profile without the parents: no link and no text selection, whose menu offers a web search.
    @Entry var linksLocked = false
}
