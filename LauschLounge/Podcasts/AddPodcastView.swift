import SwiftUI
import UniformTypeIdentifiers
import LauschLoungeKit

/// Finds a podcast by name or takes a feed address, and brings in lists from other podcast apps.
struct AddPodcastView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [PodcastSearch.Result] = []
    @State private var searching = false
    @State private var adding: URL?
    @State private var failure: String?
    @State private var importing = false
    @State private var imported: Int?

    private var feeds: LocalPodcastStore { model.feeds }

    /// A pasted address is followed directly; anything else is a search.
    private var typedFeed: URL? {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host() != nil else { return nil }
        return url
    }

    var body: some View {
        NavigationStack {
            List {
                if let typedFeed {
                    Section {
                        Button {
                            add(typedFeed)
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Follow This Feed")
                                    Text(verbatim: typedFeed.absoluteString)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            } icon: {
                                addingIcon(for: typedFeed)
                            }
                        }
                        .disabled(adding != nil)
                    }
                }
                if let failure {
                    Section {
                        Label(failure, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.secondary)
                    }
                }
                if !results.isEmpty {
                    Section("Results") {
                        ForEach(results) { result in
                            resultRow(result)
                        }
                    }
                }
                if query.isEmpty {
                    Section {
                        Button("Import OPML File", systemImage: "square.and.arrow.down") { importing = true }
                        if let imported {
                            Text(imported == 0 ? LocalizedStringKey("No new podcasts in the file.") : LocalizedStringKey("\(imported) podcasts added."))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } footer: {
                        Text("Other podcast apps export their subscriptions as an OPML file, for example in their settings.")
                    }
                }
            }
            .overlay {
                if searching, results.isEmpty { ProgressView() }
            }
            .navigationTitle("Add Podcast")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Name or feed address"))
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .task(id: query) { await search() }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: Self.opmlTypes) { picked in
                Task { await importFile(picked) }
            }
        }
    }

    private static let opmlTypes: [UTType] = [UTType(filenameExtension: "opml"), .xml].compactMap(\.self)

    private func resultRow(_ result: PodcastSearch.Result) -> some View {
        HStack(spacing: 12) {
            ArtworkView(url: result.artwork, mediaType: .podcast, cornerRadius: 6)
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(result.name).lineLimit(2)
                Text(result.author)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if feeds.isSubscribed(result.feed) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Theme.accent)
                    .accessibilityLabel("Following")
            } else {
                Button {
                    add(result.feed)
                } label: {
                    addingIcon(for: result.feed)
                        .font(.title2)
                }
                .buttonStyle(.borderless)
                .disabled(adding != nil)
                .accessibilityLabel(Text("Follow \(result.name)"))
            }
        }
    }

    @ViewBuilder
    private func addingIcon(for feed: URL) -> some View {
        if adding == feed {
            ProgressView()
        } else {
            Image(systemName: "plus.circle.fill")
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Theme.accent)
        }
    }

    private func search() async {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        failure = nil
        guard term.count >= 2, typedFeed == nil else {
            results = []
            return
        }
        // Waits for a pause in typing, so not every letter becomes a request.
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        searching = true
        defer { searching = false }
        do {
            let found = try await PodcastSearch.search(term)
            guard !Task.isCancelled else { return }
            results = found
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled { failure = error.localizedDescription }
        }
    }

    private func add(_ feed: URL) {
        adding = feed
        failure = nil
        Task {
            defer { adding = nil }
            do {
                try await feeds.subscribe(feed)
                if typedFeed == feed { query = "" }
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    private func importFile(_ picked: Result<URL, Error>) async {
        do {
            let url = try picked.get()
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let entries = try OPML.entries(in: Data(contentsOf: url))
            imported = await feeds.subscribe(entries)
        } catch {
            failure = error.localizedDescription
        }
    }
}
