import SwiftUI
import LauschLoungeKit

/// The series taken out of "Continue Series", each with a way back.
struct HiddenSeriesView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let hidden = model.books.series.filter { model.books.hiddenSeries.contains($0.id) }
        List {
            Section {
                ForEach(hidden) { series in
                    HStack(spacing: 12) {
                        if let cover = series.cover {
                            ItemArtwork(item: cover, size: 200, cornerRadius: 6, showsSource: false)
                                .frame(width: 44, height: 44)
                        }
                        Text(series.name)
                        Spacer(minLength: 0)
                        Button("Show Again") {
                            Task { await model.books.setHidden(series, false) }
                        }
                        .buttonStyle(.borderless)
                    }
                }
            } footer: {
                Text("Hidden series stay in the library and in Audiobookshelf; they only leave the shelf of series to continue, on every device.")
            }
        }
        .navigationTitle("Hidden Series")
        .overlay {
            if hidden.isEmpty { ContentUnavailableView("No Hidden Series", systemImage: "rectangle.stack") }
        }
    }
}
