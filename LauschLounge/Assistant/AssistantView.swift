import SwiftUI
import LauschLoungeKit

/// A conversation with Claude, which finds and plays from the person's library.
struct AssistantView: View {
    @Environment(AppModel.self) private var app
    private var model: AssistantModel { app.assistant }
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var asksConsent = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if model.lines.isEmpty { intro }
                        ForEach(model.lines) { line in
                            bubble(line).id(line.id)
                        }
                        if model.working {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("Claude is on it…").foregroundStyle(.secondary)
                            }
                            .font(.subheadline)
                            .id("working")
                        }
                    }
                    .padding()
                }
                .onChange(of: model.lines.count) {
                    withAnimation { proxy.scrollTo(model.lines.last?.id, anchor: .bottom) }
                }
            }
            .safeAreaInset(edge: .bottom) { inputBar }
            .navigationTitle("Claude")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("New Conversation", systemImage: "square.and.pencil") { model.reset() }
                        .disabled(model.lines.isEmpty || model.working)
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .onAppear { focused = model.hasKey }
            .alert("Send to Anthropic?", isPresented: $asksConsent) {
                Button("Agree") {
                    model.giveConsent()
                    send()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your request, the time, what is playing, which sources are connected and matching titles from your library with how far you have listened go from this device straight to Anthropic, which runs Claude. Anthropic's privacy policy applies, and the requests are billed to your API key.")
            }
        }
    }

    @ViewBuilder private var intro: some View {
        if model.hasKey {
            VStack(alignment: .leading, spacing: 8) {
                Text("Tell Claude what you want to hear.")
                    .font(.headline)
                Text("For example: “Something calm for reading”, “Music to get going” or “An audiobook for the drive”.")
                    .foregroundStyle(.secondary)
                Button("Playlist for Today", systemImage: "sparkles") {
                    model.askForDailyPlaylist()
                    focused = true
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.working)
                .padding(.top, 4)
                Text("Your new podcast episodes with music in between. Claude first asks what music suits you today.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 8)
        } else {
            ContentUnavailableView(
                "No API key", systemImage: "key",
                description: Text("Add your Claude API key in Settings. Requests go from this device straight to Anthropic and are billed to your account.")
            )
        }
    }

    private func bubble(_ line: AssistantModel.Line) -> some View {
        let isPerson = line.kind == .person
        return HStack {
            if isPerson { Spacer(minLength: 40) }
            Text(line.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .foregroundStyle(isPerson ? .white : line.kind == .failure ? .red : .primary)
                .background(isPerson ? Theme.accent : Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
                .textSelection(.enabled)
            if !isPerson { Spacer(minLength: 40) }
        }
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            TextField("What would you like to hear?", text: $text, axis: .vertical)
                .lineLimit(1...4)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit(send)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 20))
            Button(action: send) {
                Image(systemName: "arrow.up.circle.fill").font(.title)
            }
            .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || model.working || !model.hasKey)
            .accessibilityLabel("Send")
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func send() {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard model.hasConsent else {
            asksConsent = true
            return
        }
        let wish = text
        text = ""
        Task { await model.ask(wish) }
    }
}
