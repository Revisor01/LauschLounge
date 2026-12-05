import SwiftUI
import LampionKit

/// The profile listening now; a tap switches, leaving a child's profile asks for the owner first.
struct ProfileButton: View {
    @Environment(ProfileSession.self) private var session

    var body: some View {
        if !session.registry.others.isEmpty {
            let active = session.active
            Menu {
                ForEach(session.registry.profiles) { profile in
                    Button {
                        Task { await session.activate(profile.id) }
                    } label: {
                        if profile.id == active.id {
                            Label(profile.title, systemImage: "checkmark")
                        } else {
                            Label(profile.title, systemImage: profile.symbol)
                        }
                    }
                }
            } label: {
                if active.isMain {
                    Label("Profiles", systemImage: "person.crop.circle")
                } else {
                    Label(active.title, systemImage: active.symbol).labelStyle(.titleAndIcon)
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

    var symbol: String { isChild ? "figure.and.child.holdinghands" : "person.crop.circle" }
}

/// The owner's settings: profiles for other people and children, to add, change and remove.
struct ProfilesSection: View {
    @Environment(ProfileSession.self) private var session
    @State private var adding = false

    var body: some View {
        Section {
            ForEach(session.registry.others) { profile in
                NavigationLink {
                    ProfileDetailView(profile: profile)
                } label: {
                    Label { Text(verbatim: profile.name) } icon: { Image(systemName: profile.symbol) }
                }
            }
            Button("Add Profile", systemImage: "plus") { adding = true }
        } header: {
            Text("Profiles")
        } footer: {
            Text("Each profile has its own accounts, podcasts, stations and history. A child's profile is locked: leaving it or opening its settings asks for Face ID or the device code.")
        }
        .sheet(isPresented: $adding) { NewProfileView() }
    }
}

/// Name and kind of a new profile.
struct NewProfileView: View {
    @Environment(ProfileSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var isChild = true

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                Picker("For", selection: $isChild) {
                    Text("A Child").tag(true)
                    Text("Another Person").tag(false)
                }
                .pickerStyle(.inline)
            }
            .navigationTitle("New Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        session.add(named: name, isChild: isChild)
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

/// One profile, seen from the owner's: name, kind, switching over, removing.
struct ProfileDetailView: View {
    @Environment(ProfileSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    let profile: ListenerProfile
    @State private var name = ""
    @State private var confirmsRemoval = false

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $name)
                    .onSubmit { session.rename(profile.id, to: name) }
                Toggle("Child's Profile", isOn: Binding(
                    get: { session.registry.profile(profile.id)?.isChild ?? profile.isChild },
                    set: { session.setChild(profile.id, $0) }
                ))
            } footer: {
                Text("A child's profile is locked and plays only what you choose for it.")
            }
            Section {
                Button("Switch to This Profile", systemImage: "arrow.right.circle") {
                    Task { await session.activate(profile.id) }
                }
            } footer: {
                Text("Then add the profile's servers, podcasts and stations in its settings.")
            }
            Section {
                Button("Remove Profile", systemImage: "trash", role: .destructive) { confirmsRemoval = true }
            }
        }
        .navigationTitle(Text(verbatim: profile.name))
        .onAppear { name = profile.name }
        .onDisappear {
            if !name.trimmingCharacters(in: .whitespaces).isEmpty, name != profile.name { session.rename(profile.id, to: name) }
        }
        .confirmationDialog("Remove this profile?", isPresented: $confirmsRemoval, titleVisibility: .visible) {
            Button("Remove Profile", role: .destructive) {
                session.remove(profile.id)
                dismiss()
            }
        } message: {
            Text("Its accounts, downloads and listening history on this iPhone go with it. The servers keep their accounts.")
        }
    }
}

/// Inside another profile: what it plays, and the way back.
struct ProfileSection: View {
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
            Button("Leave Profile", systemImage: "rectangle.portrait.and.arrow.right") {
                Task { await session.activate(ListenerProfile.mainId) }
            }
        } header: {
            Text(verbatim: model.profile.name)
        } footer: {
            if model.profile.isChild {
                Text("Music and audiobooks come from the accounts below: give this profile an account on your server that sees only the children's libraries.")
            } else {
                Text("Music and audiobooks come from the accounts below.")
            }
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
