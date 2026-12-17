import SwiftUI
import StoreKit
import LauschLoungeKit

/// Sources, tabs, playback, downloads, storage, support and the app footer.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(ProfileSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var showSupport = false
    @AppStorage(AppModel.badgeKey) private var badge = false
    @AppStorage(SkipSetting.backKey, store: ActiveProfile.defaults) private var skipBack = 15
    @AppStorage(FinishSetting.audiobookKey, store: ActiveProfile.defaults) private var finishAudiobook = 100
    @AppStorage(FinishSetting.episodeKey, store: ActiveProfile.defaults) private var finishEpisode = 100
    @AppStorage(SkipSetting.forwardKey, store: ActiveProfile.defaults) private var skipForward = 30
    @AppStorage(BookStore.seriesKeepKey, store: ActiveProfile.defaults) private var seriesKeepWeeks = 0

    /// The privacy policy in the language the app shows.
    private static var privacyPolicy: URL {
        let german = Bundle.main.preferredLocalizations.first == "de"
        return URL(string: german ? "https://simonluthe.de/apps/lauschlounge/datenschutz/" : "https://simonluthe.de/apps/lauschlounge/privacy/")!
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        showSupport = true
                    } label: {
                        HStack(spacing: 16) {
                            ZStack {
                                Circle()
                                    .fill(LinearGradient(colors: [.pink, .orange], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 44, height: 44)
                                Image(systemName: "heart.fill")
                                    .font(.title2)
                                    .foregroundStyle(.white)
                            }
                            Text("settings.support.title")
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Link(destination: URL(string: "https://apps.apple.com/app/id6842652031?action=write-review")!) {
                        Label("Write a Review", systemImage: "star.bubble")
                    }
                }
                if model.profile.isMain {
                    ProfilesSection()
                    if session.registry.others.contains(where: \.isChild) { ParentPinSection() }
                } else {
                    ProfileSection()
                }
                PlexSettingsSection()
                SubsonicSettingsSection()
                JellyfinSettingsSection()
                AudiobookshelfSettingsSection()
                TabSettingsSection()
                if model.profile.isMain { CloudSyncSection() }
                AppearanceSection()
                if AssistantModel.offered, !model.profile.isChild { ClaudeSettingsSection() }
                Section {
                    Picker("Skip Back", selection: $skipBack) {
                        ForEach(SkipSetting.backChoices, id: \.self) { Text("\($0) s").tag($0) }
                    }
                    Picker("Skip Forward", selection: $skipForward) {
                        ForEach(SkipSetting.forwardChoices, id: \.self) { Text("\($0) s").tag($0) }
                    }
                    Picker("Audiobook Finished", selection: $finishAudiobook) {
                        ForEach(FinishRule.choices, id: \.self) { FinishChoice(percent: $0).tag($0) }
                    }
                    Picker("Episode Finished", selection: $finishEpisode) {
                        ForEach(FinishRule.choices, id: \.self) { FinishChoice(percent: $0).tag($0) }
                    }
                    Picker("Continue Series", selection: $seriesKeepWeeks) {
                        ForEach(SeriesShelf.keepChoices, id: \.self) { weeks in
                            if weeks == 0 { Text("Always").tag(weeks) } else { Text("\(weeks) Weeks Without Listening").tag(weeks) }
                        }
                    }
                    Toggle("New Episodes on App Icon", isOn: Binding(get: { badge }, set: { on in
                        badge = on
                        Task {
                            if on, await !EpisodeNotifications.shared.allow() { badge = false }
                            model.updateBadge()
                        }
                    }))
                } header: {
                    Text("Audiobooks and Podcasts")
                } footer: {
                    Text("A book or episode counts as heard from this share on, so credits and outros need not play through. Series begun stay in “Continue Series” until heard to the end, or until the time chosen passes without listening.")
                }
                Section {
                    NavigationLink {
                        PlaybackOptionsView()
                    } label: {
                        Label("Playback Options", systemImage: "slider.horizontal.3")
                    }
                    NavigationLink {
                        MusicSettingsView()
                    } label: {
                        Label("Music Playback", systemImage: "music.note")
                    }
                }
                Section {
                    NavigationLink {
                        StorageView()
                    } label: {
                        Label("Storage and Downloads", systemImage: "internaldrive")
                    }
                } footer: {
                    Text("Downloads per kind of media, automatic downloads, and lists and covers kept on this device.")
                }
                Section {
                    NavigationLink {
                        PlaybackJournalView()
                    } label: {
                        Label("Playback Journal", systemImage: "list.bullet.rectangle")
                    }
                } footer: {
                    Text("When playback stopped and why, to find the cause of interruptions.")
                }
                Section {
                    NavigationLink {
                        CreditsView()
                    } label: {
                        Label("Credits and Licenses", systemImage: "doc.text")
                    }
                    Link(destination: Self.privacyPolicy) {
                        Label("Privacy Policy", systemImage: "hand.raised")
                    }
                } footer: {
                    VStack(spacing: 4) {
                        Text(verbatim: "\(String(localized: "Listen Lounge")) v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")")
                        Text("Made with \(Text(Image(systemName: "bird")).foregroundColor(.red)) in Hennstedt")
                            // Sonst liest VoiceOver den Symbolnamen „Vogel“ mitten im Satz.
                            .accessibilityLabel(Text("Made with Spirit in Hennstedt"))
                        Text("Friede. Schalom. Salam.")
                            .font(.caption2)
                            .italic()
                            .foregroundStyle(.tertiary)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 16)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .sheet(isPresented: $showSupport) { SupportView() }
        }
    }
}

/// The voluntary tip jar, identical across the author's apps.
struct SupportView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    /// Shown by itself after a while of use, with a way to say later or no.
    var asking = false
    @State private var products: [Product] = []
    @State private var loading = true
    @State private var thanked = false
    @State private var failure: String?

    private static let productIds = ["de.godsapp.lampion.support.small", "de.godsapp.lampion.support.medium", "de.godsapp.lampion.support.large"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 12) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 50))
                            .foregroundStyle(.pink)
                        Group {
                            if asking { Text("support.ask.header") } else { Text("support.header") }
                        }
                        .font(.title2)
                        .fontWeight(.bold)
                        Group {
                            if asking { Text("support.ask.message") } else { Text("support.message") }
                        }
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }
                    .padding(.top)

                    if loading {
                        ProgressView().padding(40)
                    } else if products.isEmpty {
                        ContentUnavailableView("support.unavailable", systemImage: "exclamationmark.triangle", description: Text("support.unavailable.description"))
                    } else {
                        VStack(spacing: 12) {
                            ForEach(products, id: \.id) { product in
                                SupportButton(product: product) { await buy(product) }
                            }
                        }
                        .padding(.horizontal)
                    }

                    Text("support.footer")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.top)
                    if asking {
                        Button("support.ask.later") { model.answerSupport(.later); dismiss() }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("support.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task {
                let loaded = (try? await Product.products(for: Self.productIds)) ?? []
                products = loaded.sorted { $0.price < $1.price }
                loading = false
            }
            .alert("support.thankyou.title", isPresented: $thanked) {
                Button("Done") {}
            } message: {
                Text("support.thankyou.message")
            }
            .alert("support.error", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(failure ?? "")
            }
        }
    }

    private func buy(_ product: Product) async {
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                await transaction.finish()
                model.answerSupport(.supported)
                thanked = true
            case .success(.unverified):
                failure = String(localized: "support.error.unverified")
            case .pending:
                failure = String(localized: "support.error.pending")
            default:
                break
            }
        } catch {
            failure = error.localizedDescription
        }
    }
}

private struct SupportButton: View {
    let product: Product
    let action: () async -> Void

    var body: some View {
        Button {
            Task { await action() }
        } label: {
            HStack(spacing: 16) {
                ZStack {
                    Circle().fill(tier.color).frame(width: 44, height: 44)
                    Image(systemName: tier.symbol)
                        .font(.system(size: 20))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(tier.name).font(.headline)
                    Text(product.description).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(product.displayPrice)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Theme.fill)
                    .clipShape(Capsule())
            }
            .padding()
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private var tier: (name: LocalizedStringKey, color: Color, symbol: String) {
        if product.id.hasSuffix(".large") { return ("support.large", .orange, "sparkles") }
        if product.id.hasSuffix(".medium") { return ("support.medium", .purple, "gift.fill") }
        return ("support.small", .blue, "cup.and.saucer.fill")
    }
}

/// Accent color and cover size.
private struct AppearanceSection: View {
    var body: some View {
        @Bindable var look = Appearance.shared
        Section {
            Picker(selection: $look.accent) {
                ForEach(Appearance.Accent.allCases) { accent in
                    Label {
                        Text(accent.name)
                    } icon: {
                        Image(systemName: "circle.fill").foregroundStyle(accent.color)
                    }
                    .tag(accent)
                }
            } label: {
                Text("Main Color")
            }
            .pickerStyle(.navigationLink)
            if look.accent == .custom {
                ColorPicker("Own Color", selection: $look.customColor, supportsOpacity: false)
            }
            Picker("Cover Size", selection: $look.coverSize) {
                ForEach(Appearance.CoverSize.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)
            Toggle("Player in Cover Color", isOn: $look.coverColoredPlayer)
            Toggle("Hide Status Bar", isOn: $look.hidesStatusBar)
        } header: {
            Text("Appearance")
        } footer: {
            Text("The main color marks only what plays, acts or is switched on, so it stands out against the calm rest.")
        }
    }
}

/// "At the End" or the share from which it counts, as a picker choice.
struct FinishChoice: View {
    let percent: Int

    var body: some View {
        if percent >= 100 {
            Text("At the End")
        } else {
            Text("From \(Double(percent) / 100, format: .percent)")
        }
    }
}
