import SwiftUI
import LauschLoungeKit

/// The bookmarks of what plays: set one here, jump to one, change its note or remove it.
struct BookmarksSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var editing: Bookmark?
    @State private var note = ""
    @State private var busy = false

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Group {
                if let item = model.player.item {
                    list(item)
                } else {
                    ContentUnavailableView("Nothing is playing", systemImage: "bookmark")
                }
            }
            .navigationTitle("Bookmarks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .alert("Note", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
                TextField("Note", text: $note)
                Button("Save") { saveNote() }
                Button("Cancel", role: .cancel) { editing = nil }
            }
            .alert("Bookmark not saved", isPresented: Binding(get: { model.bookmarkError != nil }, set: { if !$0 { model.bookmarkError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.bookmarkError ?? "")
            }
        }
        .task(id: model.player.item?.uri) {
            if let item = model.player.item { await model.refreshBookmarks(of: item) }
        }
    }

    private func list(_ item: MediaItem) -> some View {
        let marks = model.bookmarks.of(item.uri)
        return List {
            Section {
                Button {
                    busy = true
                    Task {
                        if let mark = await model.addBookmark() { edit(mark) }
                        busy = false
                    }
                } label: {
                    Label("Add Bookmark at \(formatDuration(model.position))", systemImage: "bookmark.fill")
                }
                .disabled(busy)
            } footer: {
                if item.audiobookshelfId != nil {
                    Text("Bookmarks of this book are kept on your Audiobookshelf server.")
                } else if item.uri.hasPrefix("feed://episode/") {
                    Text("Bookmarks of episodes go to your other devices through iCloud.")
                }
            }
            if !marks.isEmpty {
                Section {
                    ForEach(marks) { mark in
                        Button {
                            model.seek(to: Double(mark.time))
                            dismiss()
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(formatDuration(Double(mark.time)))
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(Theme.accent)
                                    .frame(minWidth: 64, alignment: .leading)
                                Text(verbatim: mark.note.isEmpty ? " " : mark.note)
                                    .foregroundStyle(.primary)
                                    .lineLimit(3)
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                Task { await model.removeBookmark(mark, from: item) }
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            Button {
                                edit(mark)
                            } label: {
                                Label("Edit Note", systemImage: "pencil")
                            }
                        }
                        .contextMenu {
                            Button("Edit Note", systemImage: "pencil") { edit(mark) }
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                Task { await model.removeBookmark(mark, from: item) }
                            }
                        }
                    }
                }
            }
        }
    }

    private func edit(_ mark: Bookmark) {
        note = mark.note
        editing = mark
    }

    private func saveNote() {
        guard var mark = editing, let item = model.player.item else { return }
        editing = nil
        mark.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        Task { await model.save(mark, in: item, isNew: false) }
    }
}
