import SwiftUI
import LampionKit

/// Credits and licenses, readable offline.
struct CreditsView: View {
    var body: some View {
        List {
            Section {
                Text("© 2026 Simon Luthe. All rights reserved.")
            } header: {
                Text("Listen Lounge")
            }
            Section("Code") {
                if Credits.libraries.isEmpty {
                    Text("Listen Lounge uses only Apple's own frameworks and no third-party libraries.")
                } else {
                    ForEach(Credits.libraries, id: \.name) { library in
                        DisclosureGroup {
                            Text(library.text).font(.caption.monospaced())
                        } label: {
                            LabeledContent(library.name, value: library.license)
                        }
                    }
                }
            }
            Section("Pictures") {
                LabeledContent("App icon", value: "Simon Luthe")
                Text("Covers, chapter pictures, show notes and streams belong to their publishers and appear as they deliver them.")
            }
            Section("Services") {
                credit("Radio Browser", Text("Station directory, run by its community."), "https://www.radio-browser.info")
                credit("Apple Podcasts", Text("Podcast search through Apple's search service."), "https://podcasts.apple.com")
                credit("Podcast Index", Text("Chapters and other details follow the open Podcasting 2.0 namespace."), "https://podcastindex.org/namespace/1.0")
                credit("Last.fm", Text("Scrobbling, if switched on."), "https://www.last.fm")
                credit("ListenBrainz", Text("Scrobbling by the MetaBrainz Foundation, if switched on."), "https://listenbrainz.org")
                credit("LRCLIB", Text("Song lyrics from an open database, run by its community."), "https://lrclib.net")
                credit("Anthropic (Claude)", Text("The assistant, with your own API key, if set up."), "https://www.anthropic.com")
            }
            Section {
                Text("Plex, Jellyfin, Navidrome, Audiobookshelf, Music Assistant, Last.fm, ListenBrainz, Apple Podcasts, Radio Browser, LRCLIB, Anthropic and Claude are names of their respective owners. Listen Lounge is an independent project and not affiliated with them.")
            } header: {
                Text("Trademarks")
            }
        }
        .font(.callout)
        .navigationTitle("Credits and Licenses")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func credit(_ name: String, _ detail: Text, _ link: String) -> some View {
        Link(destination: URL(string: link)!) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name).foregroundStyle(.primary)
                detail.font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
