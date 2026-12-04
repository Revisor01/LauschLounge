import SwiftUI
import LampionKit

/// A conversation with Claude, which finds and plays things on the chosen speakers.
struct AssistantView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if model.assistantLines.isEmpty { intro }
                        ForEach(model.assistantLines) { line in
                            bubble(line).id(line.id)
                        }
                        if model.assistantWorking {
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
                .onChange(of: model.assistantLines.count) {
                    withAnimation { proxy.scrollTo(model.assistantLines.last?.id, anchor: .bottom) }
                }
            }
            .safeAreaInset(edge: .bottom) { inputBar }
            .navigationTitle("Claude")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("New Conversation", systemImage: "square.and.pencil") { model.resetAssistant() }
                        .disabled(model.assistantLines.isEmpty || model.assistantWorking)
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .onAppear { focused = model.hasClaudeKey }
        }
    }

    @ViewBuilder private var intro: some View {
        if model.hasClaudeKey {
            VStack(alignment: .leading, spacing: 8) {
                Text("Tell Claude what you want to hear.")
                    .font(.headline)
                Text("For example: “Something calm by Max Raabe in the kitchen”, “Continue my audiobook on all speakers” or “Quieter”.")
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 8)
        } else {
            ContentUnavailableView(
                "No API key", systemImage: "key",
                description: Text("Add your Claude API key in Settings. Requests go from this iPhone straight to Anthropic and are billed to your account.")
            )
        }
    }

    private func bubble(_ line: AppModel.AssistantLine) -> some View {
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
            .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || model.assistantWorking || !model.hasClaudeKey)
            .accessibilityLabel("Send")
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func send() {
        let wish = text
        text = ""
        Task { await model.askClaude(wish) }
    }
}
