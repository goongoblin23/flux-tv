import IPTVCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct AddSourceView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(CatalogStore.self) private var store
    @AppStorage(AppStorageKey.userAgent) private var userAgent = LumenUserAgent.fallback

    @State private var kind: DraftKind = .url
    @State private var name = ""
    @State private var playlistURL = ""
    @State private var epgURL = ""
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var preferHLS = true
    @State private var importing = false
    @State private var importedText: String?
    @State private var importedLabel = ""
    @State private var working = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Picker("Source", selection: $kind) {
                    ForEach(DraftKind.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)

                Section("Name") {
                    TextField("Living room playlist", text: $name)
                        .textInputAutocapitalization(.words)
                }

                switch kind {
                case .url:
                    Section("Playlist") {
                        TextField("https://example.com/playlist.m3u", text: $playlistURL)
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                            .autocorrectionDisabled()
                    }
                    epgSection
                case .file:
                    Section("Playlist file") {
                        Button(importedText == nil ? "Choose M3U file" : importedLabel) { importing = true }
                        if importedText != nil {
                            Text("\(importedText?.split(whereSeparator: \.isNewline).count ?? 0) lines ready to import.")
                                .font(.footnote)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    epgSection
                case .xtream:
                    Section("Xtream Codes") {
                        TextField("http://example.com:8080", text: $server)
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                            .autocorrectionDisabled()
                        TextField("Username", text: $username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField("Password", text: $password)
                        Toggle("Prefer HLS for live TV", isOn: $preferHLS)
                    }
                    Section {
                        Text("The password is stored in the Keychain on this device. Xtream playback addresses include it because that is how those servers authorize a stream.")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }

                if let error {
                    Section {
                        Text(error)
                            .foregroundStyle(Theme.live)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Add source")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(working)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if working {
                        ProgressView()
                    } else {
                        Button("Add") { Task { await save() } }
                            .disabled(!canSave)
                    }
                }
            }
            .fileImporter(
                isPresented: $importing,
                allowedContentTypes: Self.playlistTypes,
                allowsMultipleSelection: false
            ) { result in
                loadFile(result)
            }
            .interactiveDismissDisabled(working)
        }
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }

    private var epgSection: some View {
        Section("TV guide") {
            TextField("XMLTV URL, optional", text: $epgURL)
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .autocorrectionDisabled()
            Text("If you leave this blank, Lumen uses a guide address from the playlist header when there is one.")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
        }
    }

    private var canSave: Bool {
        switch kind {
        case .url: return URL(string: playlistURL.trimmingCharacters(in: .whitespacesAndNewlines))?.scheme != nil
        case .file: return importedText?.isEmpty == false
        case .xtream:
            return XtreamURLBuilder.normalizeServer(server) != nil && !username.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty
        }
    }

    private func save() async {
        working = true
        error = nil
        defer { working = false }
        let id = UUID()
        let agent = userAgent.isEmpty ? LumenUserAgent.fallback : userAgent
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let record: MediaSourceRecord
            switch kind {
            case .url:
                guard let url = URL(string: playlistURL.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                    throw SourceError.missingPlaylist
                }
                record = MediaSourceRecord(
                    uuid: id,
                    name: trimmedName.isEmpty ? (url.host ?? "Playlist") : trimmedName,
                    kind: .m3uURL,
                    playlistURL: url.absoluteString,
                    epgURL: optionalURL(epgURL)
                )
            case .file:
                guard let importedText, !importedText.isEmpty else { throw SourceError.missingPlaylist }
                _ = try SnapshotStore.live().writePlaylist(importedText, sourceID: id)
                record = MediaSourceRecord(
                    uuid: id,
                    name: trimmedName.isEmpty ? importedLabel : trimmedName,
                    kind: .m3uFile,
                    fileName: "\(id.uuidString).m3u",
                    epgURL: optionalURL(epgURL)
                )
            case .xtream:
                guard let serverURL = XtreamURLBuilder.normalizeServer(server) else { throw XtreamError.invalidServerURL }
                try KeychainStore.save(secret: password, account: KeychainStore.sourceAccount(id))
                record = MediaSourceRecord(
                    uuid: id,
                    name: trimmedName.isEmpty ? (serverURL.host ?? "Xtream") : trimmedName,
                    kind: .xtream,
                    serverURL: serverURL.absoluteString,
                    username: username.trimmingCharacters(in: .whitespacesAndNewlines),
                    preferHLS: preferHLS
                )
            }
            guard let request = record.makeRequest(
                password: kind == .xtream ? password : nil,
                userAgent: agent,
                playlistFile: kind == .file ? SnapshotStore.live().playlistURL(id) : nil
            ) else { throw SourceError.missingPlaylist }
            let results = await store.refresh([request])
            switch results[id] {
            case .success(let info):
                record.lastRefreshedAt = Date()
                record.accountStatus = info.status
                record.accountExpiration = info.expiration
                context.insert(record)
                do {
                    try context.save()
                } catch {
                    context.delete(record)
                    throw error
                }
                dismiss()
            case .failure(let failure):
                store.remove(sourceID: id)
                if kind == .xtream { KeychainStore.delete(account: KeychainStore.sourceAccount(id)) }
                error = failure.message
            case .none:
                store.remove(sourceID: id)
                error = "The source could not be added."
            }
        } catch {
            store.remove(sourceID: id)
            if kind == .xtream { KeychainStore.delete(account: KeychainStore.sourceAccount(id)) }
            self.error = error.localizedDescription
        }
    }

    private func optionalURL(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme != nil else { return nil }
        return url.absoluteString
    }

    private func loadFile(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
            guard !text.isEmpty else {
                error = "That file could not be read as text."
                return
            }
            importedText = text
            importedLabel = url.lastPathComponent
            if name.trimmingCharacters(in: .whitespaces).isEmpty {
                name = url.deletingPathExtension().lastPathComponent
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private static var playlistTypes: [UTType] {
        var types: [UTType] = [.plainText, .data]
        if let m3u = UTType(filenameExtension: "m3u") { types.append(m3u) }
        if let m3u8 = UTType(filenameExtension: "m3u8") { types.append(m3u8) }
        return types
    }
}

private enum DraftKind: String, CaseIterable, Identifiable {
    case url, file, xtream
    var id: String { rawValue }
    var title: String {
        switch self {
        case .url: "URL"
        case .file: "File"
        case .xtream: "Xtream"
        }
    }
}
