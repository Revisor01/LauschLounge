import SwiftUI

/// The round play button on a cover: plays, or pauses what already plays.
struct CoverPlayButton: View {
    let isPlaying: Bool
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Theme.accent, in: Circle())
                .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .padding(8)
        .accessibilityLabel(isPlaying ? Text("Pause") : Text("Play \(name)"))
    }
}
