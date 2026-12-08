import SwiftUI
import LampionKit

/// Origin, format and size of what plays.
struct MediaInfoSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var facts: MediaFacts?
    @State private var loading = true

    var body: some View {
        NavigationStack {
            List {
                if let facts {
                    LabeledContent("Source") { Text(facts.isDownload ? "Downloaded" : "Network") }
                    if let codec = facts.codec { LabeledContent("Codec") { Text(verbatim: codec) } }
                    if let container = facts.container { LabeledContent("Container") { Text(verbatim: container) } }
                    if let bitrate = facts.bitrate { LabeledContent("Bitrate") { Text("\(bitrate / 1000) kbit/s") } }
                    if let channels = facts.channels { LabeledContent("Channels") { Text(verbatim: "\(channels)") } }
                    if let rate = facts.sampleRate, rate > 0 {
                        LabeledContent("Sample Rate") { Text(verbatim: (rate / 1000).formatted(.number.precision(.fractionLength(0...1))) + " kHz") }
                    }
                    if let bytes = facts.bytes, bytes > 0 { LabeledContent("File Size") { Text(bytes.formatted(.byteCount(style: .file))) } }
                } else if loading {
                    ProgressView()
                } else {
                    Text("Nothing to show while nothing plays.")
                }
            }
            .navigationTitle("Media Info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task {
                facts = await model.mediaFacts()
                loading = false
            }
        }
        .presentationDetents([.medium])
    }
}
