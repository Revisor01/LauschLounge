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
    @State private var removing: ListenerProfile?

    private var ownerName: Binding<String> {
        Binding(
            get: { session.registry.profile(ListenerProfile.mainId)?.name ?? "" },
            set: { session.rename(ListenerProfile.mainId, to: $0) }
        )
    }

    var body: some View {
        Section {
            LabeledContent {
                TextField("Me", text: ownerName)
                    .multilineTextAlignment(.trailing)
            } label: {
                Label("My Profile", systemImage: "person.crop.circle.fill")
            }
            ForEach(session.registry.others) { profile in
                NavigationLink {
                    ProfileDetailView(profile: profile)
                } label: {
                    Label { Text(verbatim: profile.name) } icon: { Image(systemName: profile.symbol) }
                }
                .swipeActions {
                    Button("Remove", systemImage: "trash", role: .destructive) { removing = profile }
                }
            }
            Button("Add Profile", systemImage: "plus") { adding = true }
                .sheet(isPresented: $adding) { NewProfileView() }
                .confirmationDialog("Remove this profile?", isPresented: Binding(
                    get: { removing != nil },
                    set: { if !$0 { removing = nil } }
                ), titleVisibility: .visible, presenting: removing) { profile in
                    Button("Remove Profile", role: .destructive) { session.remove(profile.id) }
                } message: { _ in
                    Text("Its accounts, downloads and listening history on this iPhone go with it. The servers keep their accounts.")
                }
        } header: {
            Text("Profiles")
        } footer: {
            Text("Each profile has its own accounts, podcasts, stations and history. A child's profile is locked: leaving it or opening its settings asks for Face ID or the device code.")
        }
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
                ProfilePodcastsView()
            } label: {
                LabeledContent {
                    Text(verbatim: "\(model.feeds.subscriptions.count)")
                } label: {
                    Label("Podcasts", systemImage: "mic")
                }
            }
            NavigationLink {
                ProfileStationsView()
            } label: {
                LabeledContent {
                    Text(verbatim: "\(model.radio.favorites.count)")
                } label: {
                    Label("Radio", systemImage: "dot.radiowaves.left.and.right")
                }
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

/// The podcasts of the profile open now: added here, taken over from the owner, or dropped.
struct ProfilePodcastsView: View {
    @Environment(AppModel.self) private var model
    @State private var adding = false

    var body: some View {
        List {
            Section {
                ForEach(model.feeds.podcasts) { podcast in
                    Text(verbatim: podcast.name)
                        .swipeActions {
                            Button("Unfollow", role: .destructive) { model.feeds.unsubscribe(podcast) }
                        }
                }
            }
            Section {
                Button("Add Podcast", systemImage: "magnifyingglass") { adding = true }
                NavigationLink {
                    OwnerPodcastPicker()
                } label: {
                    Label("Podcasts from My Profile", systemImage: "person.crop.circle")
                }
            }
        }
        .navigationTitle("Podcasts")
        .sheet(isPresented: $adding) { AddPodcastView() }
    }
}

/// The stations of the profile open now: found, added by link, suggested for children, or taken over from the owner.
struct ProfileStationsView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var results: [MediaItem] = []
    @State private var addingLink = false

    private var radio: RadioStore { model.radio }

    var body: some View {
        List {
            if query.isEmpty {
                if !radio.favorites.isEmpty {
                    Section("Favorites") {
                        ForEach(radio.favorites) { StationRow(station: $0) }
                    }
                }
                if model.profile.isChild {
                    Section("Children's Stations") {
                        if !radio.childrenLoaded {
                            ProgressView().frame(maxWidth: .infinity)
                        } else if radio.children.isEmpty {
                            Text("The radio directory does not answer.").foregroundStyle(.secondary)
                        }
                        ForEach(radio.children.filter { !radio.isFavorite($0) }) { StationRow(station: $0) }
                    }
                }
                Section {
                    Button("Add Station by Link", systemImage: "link") { addingLink = true }
                    NavigationLink {
                        OwnerStationPicker()
                    } label: {
                        Label("Stations from My Favorites", systemImage: "person.crop.circle")
                    }
                }
            } else {
                ForEach(results) { StationRow(station: $0) }
            }
        }
        .navigationTitle("Radio")
        .searchable(text: $query, prompt: Text("Find a station"))
        .task { if model.profile.isChild { await radio.loadChildren() } }
        .task(id: query) {
            let needle = query.trimmingCharacters(in: .whitespaces)
            guard needle.count >= 2 else { results = []; return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            results = (try? await radio.search(needle)) ?? []
        }
        .sheet(isPresented: $addingLink) { AddStationView() }
    }
}
