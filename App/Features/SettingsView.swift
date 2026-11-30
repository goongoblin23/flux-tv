import IPTVCore
import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(CatalogStore.self) private var store
    @Environment(\.addSource) private var addSource
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @Query(sort: \MediaSourceRecord.addedAt) private var sources: [MediaSourceRecord]
    @Query(sort: \FavoriteItem.addedAt, order: .reverse) private var favorites: [FavoriteItem]
    @Query(sort: \WatchEntry.updatedAt, order: .reverse) private var history: [WatchEntry]
    @Query private var follows: [SeriesFollow]
    @AppStorage(AppStorageKey.activeProfile) private var activeProfileID = ""
    @AppStorage(AppStorageKey.userAgent) private var userAgent = LumenUserAgent.fallback

    @State private var newProfileName = ""
    @State private var addingProfile = false
    @State private var pinSheet: PinPurpose?
    @State private var pinDraft = ""
    @State private var pinError: String?
    @State private var refreshing = false

    private var profile: Profile? { LibraryActions.profile(in: profiles, activeID: activeProfileID) }

    var body: some View {
        NavigationStack {
            List {
                profileSection
                sourceSection
                playbackSection
                aboutSection
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Settings")
            .alert("New profile", isPresented: $addingProfile) {
                TextField("Name", text: $newProfileName)
                Button("Add") { addProfile() }
                Button("Cancel", role: .cancel) { newProfileName = "" }
            } message: {
                Text("Favorites, history, and the adult-category setting stay with each profile.")
            }
            .sheet(item: $pinSheet) { purpose in
                PinSheet(purpose: purpose, pin: $pinDraft, error: $pinError) {
                    submitPin(purpose)
                }
            }
        }
    }

    private var profileSection: some View {
        Section {
            ForEach(profiles) { item in
                Button {
                    activeProfileID = item.uuid.uuidString
                } label: {
                    HStack {
                        Text(item.name)
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        if item.uuid.uuidString == activeProfileID {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Theme.accent)
                        }
                    }
                }
                .swipeActions {
                    if profiles.count > 1 {
                        Button("Delete", role: .destructive) {
                            delete(item)
                        }
                    }
                }
            }
            Button("Add profile") { addingProfile = true }
            if let profile {
                Toggle("Hide adult categories", isOn: Binding(
                    get: { profile.hideAdultContent },
                    set: { setAdultHidden($0, profile: profile) }
                ))
                Button("Clear watch history", role: .destructive) {
                    LibraryActions.clearHistory(context: context, history: history, profileID: profile.uuid)
                }
            }
        } header: {
            Text("Profiles")
        } footer: {
            Text("Adult categories are hidden until you turn this off with a 4-digit PIN. Adult Swim is left visible. A category named only “Adult” is hidden.")
        }
    }

    private var sourceSection: some View {
        Section {
            if sources.isEmpty {
                Text("No sources yet.")
                    .foregroundStyle(Theme.textSecondary)
            }
            ForEach(sources) { source in
                VStack(alignment: .leading, spacing: 4) {
                    Text(source.name)
                        .font(.body.weight(.semibold))
                    Text(source.kind.label)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                    if let refreshed = source.lastRefreshedAt {
                        Text("Updated \(refreshed.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption2)
                            .foregroundStyle(Theme.textTertiary)
                    }
                    if let status = source.accountStatus, !status.isEmpty {
                        Text(statusLine(source))
                            .font(.caption2)
                            .foregroundStyle(Theme.textTertiary)
                    }
                    if let lastError = source.lastError {
                        Text(lastError)
                            .font(.caption)
                            .foregroundStyle(Theme.live)
                    }
                    if source.kind == .xtream {
                        Toggle("Prefer HLS", isOn: Binding(
                            get: { source.preferHLS },
                            set: { newValue in
                                source.preferHLS = newValue
                                try? context.save()
                            }
                        ))
                        .font(.subheadline)
                    }
                }
                .padding(.vertical, 4)
                .swipeActions {
                    Button("Refresh") { Task { await refresh(source) } }
                        .tint(Theme.accent)
                    Button("Delete", role: .destructive) { deleteSource(source) }
                }
            }
            Button("Add source") { addSource() }
            Button(refreshing ? "Refreshing…" : "Refresh all") {
                Task { await refreshAll() }
            }
            .disabled(sources.isEmpty || refreshing)
        } header: {
            Text("Sources")
        } footer: {
            Text("Lumen ships with no channels or playlists. Refresh downloads your sources again and keeps favorites on this device.")
        }
    }

    private var playbackSection: some View {
        Section {
            TextField("User-Agent", text: $userAgent)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        } header: {
            Text("Playback")
        } footer: {
            Text("Sent with playlist downloads and stream requests. Picture in Picture and AirPlay use AVPlayer. Raw MPEG-TS may need the VLC fallback described in Docs/VLCKit.md.")
        }
    }

    private var aboutSection: some View {
        Section {
            LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
            VStack(alignment: .leading, spacing: 8) {
                Text("Lumen is a media player only. It does not include, host, or sell channels, playlists, or content. You are responsible for the sources you add.")
                Text("Credentials stay in the Keychain. Favorites, history, and guide data stay on this device. Playback goes directly to the addresses in your playlist.")
            }
            .font(.footnote)
            .foregroundStyle(Theme.textSecondary)
            .padding(.vertical, 4)
        } header: {
            Text("About")
        }
    }

    private func statusLine(_ source: MediaSourceRecord) -> String {
        if let expiration = source.accountExpiration {
            return "\(source.accountStatus ?? "Active") · until \(expiration.formatted(date: .abbreviated, time: .omitted))"
        }
        return source.accountStatus ?? ""
    }

    private func addProfile() {
        let trimmed = newProfileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let profile = Profile(name: trimmed, hideAdultContent: true, sortIndex: profiles.count)
        context.insert(profile)
        try? context.save()
        activeProfileID = profile.uuid.uuidString
        newProfileName = ""
    }

    private func delete(_ profile: Profile) {
        let wasActive = profile.uuid.uuidString == activeProfileID
        LibraryActions.deleteProfile(profile, context: context, favorites: favorites, history: history, follows: follows)
        if wasActive, let remaining = profiles.first(where: { $0.uuid != profile.uuid }) {
            activeProfileID = remaining.uuid.uuidString
        }
    }

    private func setAdultHidden(_ hidden: Bool, profile: Profile) {
        if hidden {
            profile.hideAdultContent = true
            try? context.save()
            return
        }
        pinDraft = ""
        pinError = nil
        let hasPIN = (try? KeychainStore.secret(account: KeychainStore.pinAccount(profile.uuid))) != nil
        pinSheet = hasPIN ? .unlock : .create
    }

    private func submitPin(_ purpose: PinPurpose) {
        guard let profile, pinDraft.count == 4, pinDraft.allSatisfy(\.isNumber) else {
            pinError = "Use 4 digits."
            return
        }
        let account = KeychainStore.pinAccount(profile.uuid)
        switch purpose {
        case .create:
            do {
                try KeychainStore.save(secret: pinDraft, account: account)
                profile.hideAdultContent = false
                try? context.save()
                pinSheet = nil
            } catch {
                pinError = error.localizedDescription
            }
        case .unlock:
            let stored = try? KeychainStore.secret(account: account)
            guard stored == pinDraft else {
                pinError = "That PIN does not match."
                return
            }
            profile.hideAdultContent = false
            try? context.save()
            pinSheet = nil
        }
    }

    private func deleteSource(_ source: MediaSourceRecord) {
        KeychainStore.delete(account: KeychainStore.sourceAccount(source.uuid))
        store.remove(sourceID: source.uuid)
        context.delete(source)
        try? context.save()
    }

    private func refresh(_ source: MediaSourceRecord) async {
        refreshing = true
        defer { refreshing = false }
        await LibraryActions.refreshAll(
            context: context,
            store: store,
            sources: [source],
            userAgent: userAgent.isEmpty ? LumenUserAgent.fallback : userAgent
        )
    }

    private func refreshAll() async {
        refreshing = true
        defer { refreshing = false }
        await LibraryActions.refreshAll(
            context: context,
            store: store,
            sources: sources,
            userAgent: userAgent.isEmpty ? LumenUserAgent.fallback : userAgent
        )
    }
}

private enum PinPurpose: String, Identifiable {
    case create
    case unlock
    var id: String { rawValue }
}

private struct PinSheet: View {
    var purpose: PinPurpose
    @Binding var pin: String
    @Binding var error: String?
    var submit: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text(purpose == .create
                     ? "Create a PIN before showing adult categories on this profile."
                     : "Enter the PIN for this profile to show adult categories.")
                    .foregroundStyle(Theme.textSecondary)
                SecureField("4-digit PIN", text: $pin)
                    .keyboardType(.numberPad)
                    .textContentType(.password)
                    .padding(12)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .onChange(of: pin) { _, newValue in
                        let digits = newValue.filter(\.isNumber)
                        pin = String(digits.prefix(4))
                    }
                if let error {
                    Text(error).font(.footnote).foregroundStyle(Theme.live)
                }
                Spacer()
            }
            .padding(20)
            .lumenScreen()
            .navigationTitle(purpose == .create ? "Create PIN" : "Enter PIN")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(purpose == .create ? "Save" : "Unlock", action: submit)
                        .disabled(pin.count != 4)
                }
            }
        }
        .presentationDetents([.medium])
        .preferredColorScheme(.dark)
    }
}
