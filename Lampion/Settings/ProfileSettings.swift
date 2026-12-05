import SwiftUI
import LampionKit

/// The profile listening now; a tap switches, leaving a child's profile asks for the owner first.
struct ProfileButton: View {
    @Environment(ProfileSession.self) private var session

    var body: some View {
        if !session.registry.children.isEmpty {
            let active = session.active
            Menu {
                ForEach(session.registry.profiles) { profile in
                    Button {
                        Task { await session.activate(profile.id) }
                    } label: {
                        if profile.id == active.id {
                            Label(profile.title, systemImage: "checkmark")
                        } else {
                            Text(profile.title)
                        }
                    }
                }
            } label: {
                if active.isChild {
                    Label(active.title, systemImage: "figure.and.child.holdinghands").labelStyle(.titleAndIcon)
                } else {
                    Label("Profiles", systemImage: "person.crop.circle")
                }
            }
        }
    }
}

extension ListenerProfile {
    var title: String {
        if isMain, name.isEmpty { return String(localized: "Me") }
        return name
    }
}

/// The owner's settings: children's profiles to add, rename and remove.
struct ProfilesSection: View {
    @Environment(ProfileSession.self) private var session
    @State private var naming = false
    @State private var name = ""

    var body: some View {
        Section {
            ForEach(session.registry.children) { child in
                NavigationLink {
                    ChildProfileView(child: child)
                } label: {
                    Label { Text(verbatim: child.name) } icon: { Image(systemName: "figure.and.child.holdinghands") }
                }
            }
            Button("Add Children's Profile", systemImage: "plus") {
                name = ""
                naming = true
            }
        } header: {
            Text("Profiles")
        } footer: {
            Text("A children's profile plays only what you choose for it and has accounts of its own. Leaving it asks for Face ID or the device code.")
        }
        .alert("New Children's Profile", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Add") { session.addChild(named: name) }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) {}
        }
    }
}

/// One child's profile, seen from the owner's: name, switching over, removing.
struct ChildProfileView: View {
    @Environment(ProfileSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let child: ListenerProfile
    @State private var name = ""
    @State private var confirmsRemoval = false

    var body: some View {
        Form {
            Section("Name") {
                TextField("Name", text: $name)
                    .onSubmit { session.rename(child.id, to: name) }
            }
            Section {
                Button("Switch to This Profile", systemImage: "arrow.right.circle") {
                    Task { await session.activate(child.id) }
                }
            } footer: {
                Text("Then open the lock at the top right to add the profile's servers, podcasts and stations.")
            }
            Section {
                Button("Remove Profile", systemImage: "trash", role: .destructive) { confirmsRemoval = true }
            }
        }
        .navigationTitle(Text(verbatim: child.name))
        .onAppear { name = child.name }
        .onDisappear {
            if !name.trimmingCharacters(in: .whitespaces).isEmpty, name != child.name { session.rename(child.id, to: name) }
        }
        .confirmationDialog("Remove this profile?", isPresented: $confirmsRemoval, titleVisibility: .visible) {
            Button("Remove Profile", role: .destructive) {
                session.remove(child.id)
                dismiss()
            }
        } message: {
            Text("Its accounts, downloads and listening history on this iPhone go with it. The servers keep their accounts.")
        }
    }
}

/// Inside an opened child's profile: what it may play, and the way back.
struct ChildProfileSection: View {
    @Environment(AppModel.self) private var model
    @Environment(ProfileSession.self) private var session

    var body: some View {
        Section {
            NavigationLink {
                OwnerPodcastPicker()
            } label: {
                Label("Podcasts from My Profile", systemImage: "mic")
            }
            NavigationLink {
                OwnerStationPicker()
            } label: {
                Label("Stations from My Favorites", systemImage: "dot.radiowaves.left.and.right")
            }
            Button("Leave Children's Profile", systemImage: "rectangle.portrait.and.arrow.right") {
                Task { await session.activate(ListenerProfile.mainId) }
            }
        } header: {
            Text(verbatim: model.profile.name)
        } footer: {
            Text("Music and audiobooks come from the accounts below: give this profile an account on your server that sees only the children's libraries.")
        }
    }
}

/// The owner's shows, each one switched on or off for the child's profile.
struct OwnerPodcastPicker: View {
    @Environment(AppModel.self) private var model
    @State private var owned: [PodcastSubscription] = []
    @State private var loaded = false

    var body: some View {
        List(owned) { show in
            Toggle(isOn: Binding(
                get: { model.feeds.isSubscribed(show.feed) },
                set: { on in
                    if on {
                        Task { await model.feeds.subscribe([OPML.Entry(title: show.title, feed: show.feed)]) }
                    } else {
                        model.feeds.unsubscribe(feed: show.feed)
                    }
                }
            )) {
                Text(verbatim: show.title)
            }
        }
        .overlay {
            if loaded, owned.isEmpty {
                ContentUnavailableView("No podcasts in your profile", systemImage: "mic")
            }
        }
        .navigationTitle("Podcasts")
        .task {
            owned = await Task.detached { LocalPodcastStore.ownerSubscriptions() }.value.sorted { $0.title < $1.title }
            loaded = true
        }
    }
}

/// The owner's favorite stations, each one switched on or off for the child's profile.
struct OwnerStationPicker: View {
    @Environment(AppModel.self) private var model
    @State private var owned: [MediaItem] = []

    var body: some View {
        List(owned) { station in
            Toggle(isOn: Binding(
                get: { model.radio.isFavorite(station) },
                set: { on in if on != model.radio.isFavorite(station) { model.radio.toggleFavorite(station) } }
            )) {
                Text(verbatim: station.name)
            }
        }
        .overlay {
            if owned.isEmpty {
                ContentUnavailableView("No favorite stations in your profile", systemImage: "dot.radiowaves.left.and.right")
            }
        }
        .navigationTitle("Stations")
        .onAppear { owned = RadioStore.ownerFavorites() }
    }
}
