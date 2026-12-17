import SwiftUI
import LauschLoungeKit

/// Radio: favorites, the stations heard last, the country's most liked ones and a search of the directory.
struct RadioView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var results: [MediaItem] = []
    @State private var searching = false
    @State private var searchError: String?
    @State private var addingLink = false

    private var radio: RadioStore { model.radio }

    var body: some View {
        if model.isLocked {
            lockedList
        } else {
            openList
        }
    }

    /// A locked child's profile plays only the stations its parents kept.
    private var lockedList: some View {
        List {
            ForEach(radio.favorites) { StationRow(station: $0) }
        }
        .listStyle(.insetGrouped)
        .overlay {
            if radio.favorites.isEmpty {
                ContentUnavailableView("No stations yet", systemImage: "dot.radiowaves.left.and.right",
                                       description: Text("Parents choose the stations for this profile in the settings."))
            }
        }
        .navigationTitle("Radio")
    }

    private var openList: some View {
        List {
            if query.isEmpty {
                if model.profile.isChild, !radio.children.isEmpty {
                    Section("Children's Stations") {
                        ForEach(radio.children.filter { !radio.isFavorite($0) }) { StationRow(station: $0) }
                    }
                }
                if !radio.favorites.isEmpty {
                    Section("Favorites") {
                        ForEach(radio.favorites) { StationRow(station: $0) }
                            .onMove { radio.moveFavorites(from: $0, to: $1) }
                    }
                }
                if !radio.recent.isEmpty {
                    Section("Recently Played") {
                        ForEach(radio.recent.filter { !radio.isFavorite($0) }.prefix(8)) { StationRow(station: $0) }
                    }
                }
                Section("Popular Stations") {
                    if radio.top.isEmpty {
                        if let failed = radio.topError {
                            Text(failed).foregroundStyle(.secondary)
                        } else {
                            ProgressView().frame(maxWidth: .infinity)
                        }
                    }
                    ForEach(radio.top) { StationRow(station: $0) }
                }
            } else {
                ForEach(results) { StationRow(station: $0) }
            }
        }
        .listStyle(.insetGrouped)
        .overlay {
            if !query.isEmpty, results.isEmpty, !searching {
                if let searchError {
                    ContentUnavailableView {
                        Label("Could not load", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(searchError)
                    } actions: {
                        Button("Try Again") { Task { await search() } }
                    }
                } else {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
        .navigationTitle("Radio")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Add Station by Link", systemImage: "plus") { addingLink = true }
            }
        }
        .sheet(isPresented: $addingLink) { AddStationView() }
        .searchable(text: $query, prompt: Text("Find a station"))
        .task { await radio.loadTop() }
        .task { if model.profile.isChild { await radio.loadChildren() } }
        .task(id: query) { await search() }
    }

    private func search() async {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard needle.count >= 2 else { results = []; return }
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        searching = true
        defer { searching = false }
        do {
            results = try await radio.search(needle)
            searchError = nil
        } catch is CancellationError {
        } catch {
            searchError = error.localizedDescription
            results = []
        }
    }
}

/// One station; a tap plays it, the heart keeps it.
struct StationRow: View {
    @Environment(AppModel.self) private var model
    let station: MediaItem

    var body: some View {
        HStack(spacing: 12) {
            Button { model.play(station) } label: {
                HStack(spacing: 12) {
                    ItemArtwork(item: station, size: 120, cornerRadius: 6, showsSource: false)
                        .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(station.name).lineLimit(1)
                        let line = [station.publisher, station.details.genres.prefix(2).joined(separator: ", ")]
                            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
                        if !line.isEmpty {
                            Text(line).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                    if model.isCurrent(station), model.isPlaying {
                        Image(systemName: "waveform")
                            .symbolEffect(.variableColor.iterative, options: .repeating)
                            .foregroundStyle(Theme.accent)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if !model.isLocked {
                Button {
                    model.radio.toggleFavorite(station)
                } label: {
                    Image(systemName: model.radio.isFavorite(station) ? "heart.fill" : "heart")
                        .foregroundStyle(model.radio.isFavorite(station) ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.secondary))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(model.radio.isFavorite(station) ? Text("Remove from Favorites") : Text("Add to Favorites"))
            }
        }
    }
}

/// A station outside the directory, added by the address of its stream.
struct AddStationView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var name = ""
    @State private var checking = false
    @State private var message: String?

    private var url: URL? {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text.contains("://") ? text : "https://" + text), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host() != nil else { return nil }
        return url
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://stream.example/live.mp3", text: $address)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Name", text: $name)
                } footer: {
                    Text("The address of the stream itself, or of a .pls or .m3u file. Stations often list it on their website for other players.")
                }
                if let message {
                    Text(message).font(.footnote).foregroundStyle(.red)
                }
            }
            .navigationTitle("Add Station")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if checking {
                        ProgressView()
                    } else {
                        Button("Add") { Task { await add() } }
                            .disabled(url == nil)
                    }
                }
            }
        }
    }

    private func add() async {
        guard let url else { return }
        checking = true
        defer { checking = false }
        do {
            let stream = try await RadioStore.stream(behind: url)
            model.radio.addFavorite(CustomStation.item(name: name, stream: stream))
            dismiss()
        } catch {
            message = error.localizedDescription
        }
    }
}
