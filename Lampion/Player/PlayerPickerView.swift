import SwiftUI
import LampionKit

/// Choose the speaker, set its volume, or move what plays to another one.
struct PlayerPickerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if model.localPlayer != nil || model.localPlaybackStatus != .off {
                    Section { localRow }
                        .listRowBackground(Theme.accent.opacity(0.12))
                }
                Section {
                    if speakers.isEmpty {
                        ContentUnavailableView(
                            "No speakers",
                            systemImage: "hifispeaker.slash",
                            description: Text("Add speakers in Music Assistant under Settings › Players.")
                        )
                    }
                    ForEach(speakers) { player in
                        PlayerRow(player: player, isLocal: false, isSelected: player.playerId == model.selectedPlayerId) {
                            model.choosePlayer(player)
                            dismiss()
                        } moveHere: {
                            model.choosePlayer(player, moving: true)
                            dismiss()
                        }
                    }
                }
                if let leader = model.selectedPlayer, !model.groupCandidates.isEmpty {
                    groupSection(leader)
                }
            }
            .navigationTitle("Speakers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    /// Which speakers play the chosen music together; each keeps its own volume.
    private func groupSection(_ leader: Player) -> some View {
        let members = model.groupPlayers.filter { model.playsAlong($0) }
        return Section {
            ForEach(model.groupPlayers) { player in
                GroupMemberRow(
                    player: player,
                    isLeader: player.playerId == leader.playerId,
                    isLocal: player.playerId == model.localPlayerId,
                    // The last one playing cannot leave; there would be nothing left to play on.
                    isLast: members.count == 1 && model.playsAlong(player)
                )
            }
            HStack {
                Button("All Speakers") { model.setAllPlayAlong(true) }
                Spacer()
                Button("Only \(leader.name)") { model.setAllPlayAlong(false) }
                    .disabled(leader.followers.isEmpty)
            }
            .buttonStyle(.borderless)
        } header: {
            Text("Play together")
        } footer: {
            Text("Ticked speakers play the same, in sync. Untick the one that leads and the music moves on to another one.")
        }
    }

    @ViewBuilder private var localRow: some View {
        if let player = model.localPlayer {
            PlayerRow(player: player, isLocal: true, isSelected: player.playerId == model.selectedPlayerId) {
                model.choosePlayer(player)
                dismiss()
            } moveHere: {
                model.choosePlayer(player, moving: true)
                dismiss()
            }
        } else {
            LocalPlayerPlaceholder(status: model.localPlaybackStatus)
        }
    }

    /// The other speakers; this device has its own row on top.
    private var speakers: [Player] {
        model.selectablePlayers.filter { $0.playerId != model.localPlayerId }
    }
}

/// The name of this device's row, by kind of device.
@MainActor private var localPlayerTitle: LocalizedStringKey {
    UIDevice.current.userInterfaceIdiom == .pad ? "This iPad" : "This iPhone"
}

/// A speaker in the group list: ticked when it plays along, with its own volume while it does.
private struct GroupMemberRow: View {
    @Environment(AppModel.self) private var model
    let player: Player
    let isLeader: Bool
    let isLocal: Bool
    let isLast: Bool

    @State private var volume: Double?

    var body: some View {
        let along = model.playsAlong(player)
        VStack(alignment: .leading, spacing: 8) {
            Button {
                model.setPlaysAlong(player, !along)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: along ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(along ? Theme.accent : .secondary)
                        .contentTransition(.symbolEffect(.replace))
                    Image(systemName: isLocal ? (UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone") : "hifispeaker")
                        .foregroundStyle(.secondary)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        isLocal ? Text(localPlayerTitle) : Text(player.name)
                        if isLeader, along {
                            Text("Leads the group")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if !player.available {
                            Text("Unavailable")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isLast || (!player.available && !along))
            if along, let level = model.volumeLevel(of: player), player.available {
                Slider(
                    value: Binding(get: { volume ?? Double(level) }, set: { volume = $0 }),
                    in: 0...100
                ) { editing in
                    if !editing, let target = volume {
                        model.setVolume(Int(target.rounded()), for: player.playerId)
                        volume = nil
                    }
                }
                .padding(.leading, 68)
                .accessibilityLabel(Text("Volume \(player.name)"))
            }
        }
        .opacity(player.available || along ? 1 : 0.45)
        .sensoryFeedback(.selection, trigger: along)
    }
}

/// Stands in for this device while the server does not list it as a player.
private struct LocalPlayerPlaceholder: View {
    let status: LocalPlayback.Status

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone")
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(localPlayerTitle)
                Text(status == .unavailable ? "This server does not offer playback on this device." : "Connecting…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .opacity(0.6)
    }
}

private struct PlayerRow: View {
    @Environment(AppModel.self) private var model
    let player: Player
    let isLocal: Bool
    let isSelected: Bool
    let select: () -> Void
    let moveHere: () -> Void

    @State private var volume: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: select) {
                HStack(spacing: 12) {
                    Image(systemName: symbol)
                        .font(.title3)
                        .foregroundStyle(isSelected ? Theme.accent : .secondary)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        (isLocal ? Text(localPlayerTitle) : Text(player.name))
                            .font(.body.weight(isSelected ? .semibold : .regular))
                        if let detail {
                            Text(detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark")
                            .foregroundStyle(Theme.accent)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!player.available)

            if let level = model.volumeLevel(of: player), player.available {
                Slider(
                    value: Binding(get: { volume ?? Double(level) }, set: { volume = $0 }),
                    in: 0...100
                ) { editing in
                    if !editing, let target = volume {
                        model.setVolume(Int(target.rounded()), for: player.playerId)
                        volume = nil
                    }
                }
                .padding(.leading, 40)
                .accessibilityLabel(Text("Volume \(player.name)"))
            }
        }
        .opacity(player.available ? 1 : 0.45)
        .swipeActions(edge: .trailing) {
            if !isSelected, model.isPlaying, player.available {
                Button("Move here", systemImage: "arrow.right.circle", action: moveHere)
                    .tint(Theme.accent)
            }
        }
        .contextMenu {
            if !isSelected, model.isPlaying, player.available {
                Button("Continue listening here", systemImage: "arrow.right.circle", action: moveHere)
            }
        }
    }

    private var symbol: String {
        if isLocal { return UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone" }
        return player.groupMembers.count > 1 ? "hifispeaker.2" : "hifispeaker"
    }

    private var detail: String? {
        if !player.available { return String(localized: "Unavailable") }
        if player.playbackState == .playing, let title = player.currentMedia?.title { return title }
        if player.playbackState == .paused { return String(localized: "Paused") }
        return isLocal ? player.name : nil
    }
}
