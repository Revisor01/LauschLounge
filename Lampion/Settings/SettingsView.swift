import SwiftUI
import StoreKit
import LampionKit

/// Server, account, support and the app footer.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showSupport = false
    @State private var confirmsSignOut = false
    @State private var remoteText = ""
    @State private var remoteInvalid = false
    @State private var claudeKey = ""
    @State private var absServer = ""
    @State private var absKey = ""
    @State private var absMessage: String?
    @State private var absChecking = false
    @AppStorage(SkipSetting.backKey) private var skipBack = 15
    @AppStorage(SkipSetting.forwardKey) private var skipForward = 30

    var body: some View {
        NavigationStack {
            List {
                Section("Server") {
                    LabeledContent("Name", value: model.serverInfo?.name ?? model.account?.serverName ?? "–")
                    LabeledContent("Address", value: model.address?.baseURL.absoluteString ?? "–")
                    LabeledContent("Version", value: model.serverInfo?.serverVersion ?? "–")
                    LabeledContent("Status", value: statusText)
                }
                Section {
                    TextField("https://music.example.org", text: $remoteText)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit { remoteInvalid = !model.setRemoteAddress(remoteText) }
                    if remoteInvalid {
                        Text("This is not a valid address.")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    LabeledContent("Connected via", value: model.isAway ? String(localized: "Away address") : String(localized: "Home address"))
                } header: {
                    Text("Away from Home")
                } footer: {
                    Text("Lampion tries the home address first and switches to this one when it does not answer: the HTTPS address of a reverse proxy, or the home address over a VPN.")
                }
                Section {
                    SecureField(model.hasClaudeKey ? String(localized: "Key saved") : "sk-ant-…", text: $claudeKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit(saveClaudeKey)
                    if model.hasClaudeKey {
                        Button("Remove Key", role: .destructive) {
                            claudeKey = ""
                            model.saveClaudeKey("")
                        }
                    }
                    Link("Create a key in the Claude Console", destination: URL(string: "https://console.anthropic.com/settings/keys")!)
                } header: {
                    Text("Claude")
                } footer: {
                    Text("With your own API key, Claude searches and plays for you: tap the sparkles at the top. Requests go from this iPhone straight to Anthropic, with your wish, speaker names and search results, and are billed to your account. The key stays in this iPhone's keychain.")
                }
                Section {
                    TextField("https://audiobookshelf.example", text: $absServer)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField(model.hasAudiobookshelfKey ? String(localized: "Key saved") : String(localized: "API key"), text: $absKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !absKey.isEmpty {
                        Button {
                            Task { await saveAudiobookshelf() }
                        } label: {
                            HStack {
                                Text("Check and Save")
                                if absChecking { Spacer(); ProgressView() }
                            }
                        }
                        .disabled(absChecking)
                    }
                    if let absMessage {
                        Text(absMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                    if model.hasAudiobookshelfKey {
                        Button("Remove Key", role: .destructive) {
                            absKey = ""
                            model.removeAudiobookshelfKey()
                            absServer = model.audiobookshelfServer?.absoluteString ?? ""
                        }
                    }
                } header: {
                    Text("Audiobookshelf")
                } footer: {
                    Text("To download books onto this iPhone, Lampion fetches them straight from Audiobookshelf, because Music Assistant only streams them. Create an API key in Audiobookshelf under Settings › API Keys. It stays in this iPhone's keychain.")
                }
                PlexSettingsSection()
                Section("Audiobooks and Podcasts") {
                    Picker("Skip Back", selection: $skipBack) {
                        ForEach(SkipSetting.backChoices, id: \.self) { Text("\($0) s").tag($0) }
                    }
                    Picker("Skip Forward", selection: $skipForward) {
                        ForEach(SkipSetting.forwardChoices, id: \.self) { Text("\($0) s").tag($0) }
                    }
                }
                Section {
                    NavigationLink {
                        StorageView()
                    } label: {
                        Label("Storage", systemImage: "internaldrive")
                    }
                } footer: {
                    Text("Lists and covers kept on this iPhone, and how much space they take.")
                }
                Section("Account") {
                    LabeledContent("User", value: model.account?.username ?? "–")
                    Button("Sign Out", role: .destructive) { confirmsSignOut = true }
                }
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
                } footer: {
                    VStack(spacing: 4) {
                        Text(verbatim: "Lampion v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")")
                        HStack(spacing: 4) {
                            Text("Made with")
                            Image(systemName: "bird")
                                .foregroundStyle(.red)
                            Text("in Hennstedt")
                        }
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
            .confirmationDialog("Sign out of this server?", isPresented: $confirmsSignOut, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) {
                    dismiss()
                    model.signOut()
                }
            }
            .sheet(isPresented: $showSupport) { SupportView() }
            .onAppear {
                remoteText = model.account?.remoteAddress?.baseURL.absoluteString ?? ""
                absServer = model.audiobookshelfServer?.absoluteString ?? ""
            }
            .onDisappear {
                saveClaudeKey()
                if remoteText != (model.account?.remoteAddress?.baseURL.absoluteString ?? "") { _ = model.setRemoteAddress(remoteText) }
            }
        }
    }

    private func saveAudiobookshelf() async {
        absChecking = true
        defer { absChecking = false }
        absMessage = await model.saveAudiobookshelf(server: absServer, key: absKey)
        if absMessage == nil { absKey = "" }
    }

    private func saveClaudeKey() {
        guard !claudeKey.isEmpty else { return }
        model.saveClaudeKey(claudeKey)
        claudeKey = ""
    }

    private var statusText: String {
        switch model.state {
        case .connected: String(localized: "Connected")
        case .connecting: String(localized: "Connecting")
        case .failed(let reason): reason
        case .needsSignIn: String(localized: "Sign in again")
        case .signedOut: "–"
        }
    }
}

/// The voluntary tip jar, identical across the author's apps.
struct SupportView: View {
    @Environment(\.dismiss) private var dismiss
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
                        Text("support.header")
                            .font(.title2)
                            .fontWeight(.bold)
                        Text("support.message")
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
                    .background(Color.accentColor)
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
