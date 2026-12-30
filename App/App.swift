import SwiftUI
import Combine
import UniformTypeIdentifiers

@main
struct KeylineKeyboardApp: App {
    var body: some Scene {
        WindowGroup { LibraryView() }
    }
}

private final class LibraryState: ObservableObject {
    @Published var library = Catalog()
    @Published var draft = ""
    @Published var preview = ""
    @Published var picking = false
    @Published var pending: [Item] = []
    @Published var notice: String?
    @Published var confirmingImport = false
    @Published var confirmingErase = false
    @Published var loaded = false
}

private struct LibraryView: View {
    @Environment(\.scenePhase) private var phase
    @StateObject private var state = LibraryState()

    var body: some View {
        NavigationStack {
            Form {
                Section("Try the keyboard") {
                    Text("In Settings → General → Keyboard → Keyboards, tap Add New Keyboard and choose Keyline Keyboard. No Full Access needed.")
                    TextField("Tap here, then hold the globe key", text: $state.draft, axis: .vertical)
                        .lineLimit(1...4)
                        .autocorrectionDisabled()
                        .privacySensitive()
                    if state.library.entries.isEmpty {
                        Text("Choose Keyline Keyboard and type qr. Tap Quick reply to insert it here.")
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    HStack {
                        PasteButton(payloadType: String.self) { values in
                            if let first = values.first { state.preview = first }
                        }
                        Spacer()
                        Button("Discard") { state.preview = "" }
                            .buttonStyle(.borderless)
                            .disabled(state.preview.isEmpty)
                    }
                    TextField("Paste or type text to save", text: $state.preview, axis: .vertical)
                        .lineLimit(1...5)
                        .autocorrectionDisabled()
                        .privacySensitive()
                    Button("Save clip for 10 minutes") {
                        if update({ try $0.save(state.preview) }) { state.preview = "" }
                    }
                    .disabled(!state.loaded || !Engine.validText(state.preview))
                    ForEach(state.library.clips) { clip in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(clip.value).lineLimit(2).privacySensitive()
                                Text(clip.expires, style: .timer).font(.caption.monospacedDigit())
                            }
                            Spacer()
                            Button(role: .destructive) {
                                update { $0.clips.removeAll { $0.id == clip.id } }
                            } label: { Label("Delete saved clip", systemImage: "trash").labelStyle(.iconOnly) }
                            .buttonStyle(.borderless)
                        }
                    }
                    if !state.library.clips.isEmpty {
                        Button("Clear saved clips", role: .destructive) { update { $0.clips = [] } }
                    }
                } header: {
                    Text("Saved clips · \(state.library.clips.count)/20")
                } footer: {
                    Text("Only text you save is shared with the keyboard. Up to 2,048 UTF-8 bytes per clip. Keyboard selections live separately in memory until cleared, expired or closed by iOS.")
                }
                Section {
                    LabeledContent("Search library", value: state.library.entries.isEmpty ? "Samples" : "\(state.library.entries.count) entries")
                    Button("Import JSON from Files") { state.picking = true }.disabled(!state.loaded)
                    if !state.library.entries.isEmpty {
                        Button("Remove imports", role: .destructive) { state.confirmingErase = true }
                    }
                    DisclosureGroup("Supported JSON") {
                        Text("Use a dictionary of snippets or an array of named entries. Files insert their HTTPS links. Imports replace your local copy and never change the original.")
                        Text(#"{"qr":"Thanks for checking."}"#).font(.caption.monospaced())
                        Text(#"[{"title":"Guide","alias":"gd","url":"https://example.invalid/guide"}]"#).font(.caption.monospaced())
                    }
                } header: {
                    Text("Snippets, links and files")
                } footer: {
                    Text("The app stores a local copy on this phone. Avoid importing passwords or other sensitive text. A keyboard can display its search results in any app that allows it.")
                }
            }
            .navigationTitle("Keyline Keyboard")
            .scrollDismissesKeyboard(.interactively)
            .fileImporter(isPresented: $state.picking, allowedContentTypes: [.json]) { result in
                do {
                    let file = try result.get()
                    let scoped = file.startAccessingSecurityScopedResource()
                    defer { if scoped { file.stopAccessingSecurityScopedResource() } }
                    state.pending = try Catalog.imported(Catalog.readLimited(file, limit: Catalog.byteLimit))
                    state.confirmingImport = true
                } catch {
                    state.notice = "Couldn’t import this file. Check the JSON format, HTTPS links and limits of 5,000 entries and 4 MB."
                }
            }
            .confirmationDialog("Replace the local library with \(state.pending.count) entries?",
                                isPresented: $state.confirmingImport,
                                titleVisibility: .visible) {
                Button("Import \(state.pending.count) entries") {
                    let entries = state.pending
                    if !entries.isEmpty { update { $0.entries = entries } }
                    state.pending = []
                }
                Button("Cancel", role: .cancel) { state.pending = [] }
            }
            .confirmationDialog("Delete the local copy and restore samples?", isPresented: $state.confirmingErase, titleVisibility: .visible) {
                Button("Remove imports", role: .destructive) { update { $0.entries = [] } }
            }
            .alert("Keyline Keyboard", isPresented: Binding(get: { state.notice != nil }, set: { if !$0 { state.notice = nil } })) {
                Button("OK") { state.notice = nil }
            } message: { Text(state.notice ?? "") }
        }
        .overlay { if phase != .active { Color(uiColor: .systemBackground).ignoresSafeArea() } }
        .onAppear { load() }
        .onChange(of: phase) { value in
            if value == .active { load() }
            if value == .background { state.preview = ""; state.draft = "" }
        }
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { now in
            if phase == .active, state.loaded, state.library.clips.contains(where: { $0.expires <= now }) {
                load()
            }
        }
    }

    private func load() {
        do {
            let snapshot = try Catalog.snapshot(at: Catalog.storeURL())
            state.library = try Catalog.decode(snapshot)
            state.loaded = true
            if state.library.clips.contains(where: { $0.expires <= Date() }) { update { _ in } }
        } catch {
            state.library = Catalog()
            state.loaded = false
            state.notice = "Couldn’t read local keyboard storage. Unlock your phone and reopen the app."
        }
    }

    @discardableResult
    private func update(_ edit: (inout Catalog) throws -> Void) -> Bool {
        do {
            let url = try Catalog.storeURL()
            var next = try Catalog.decode(Catalog.snapshot(at: url))
            next.removeExpired()
            try edit(&next)
            try next.write(to: url)
            state.library = next
            return true
        } catch {
            state.library.removeExpired()
            state.notice = "Couldn’t save the change. Check available storage and try again."
            return false
        }
    }
}
