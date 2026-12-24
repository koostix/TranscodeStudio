import AppKit
import SwiftUI
import TranscodeCore
import UniformTypeIdentifiers

struct TagEditorView: View {
    var viewModel: TagEditorViewModel
    @Environment(\.openWindow) private var openWindow
    @State private var showFindReplace = false
    @State private var showPatterns = false
    @State private var showCleanup = false
    @State private var showSwap = false
    @State private var showColumnsPopover = false
    @State private var lookupTargetRow: TagFileRow?
    @State private var isDropTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            tagToolbar
            Divider()

            HStack(spacing: 0) {
                if viewModel.rows.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "tablecells.badge.ellipsis")
                            .font(.system(size: 46, weight: .light))
                            .foregroundStyle(.secondary)
                        Text("Drop Audio Files to Edit Tags")
                            .font(.title3.weight(.medium))
                        Button("Add Audio Files…") {
                            presentOpenFiles()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .dropDestination(for: URL.self) { urls, _ in
                        viewModel.loadFiles(urls)
                        return !urls.isEmpty
                    } isTargeted: { targeted in
                        isDropTargeted = targeted
                    }
                } else {
                    TagSpreadsheetView(viewModel: viewModel)
                        .dropDestination(for: URL.self) { urls, _ in
                            viewModel.loadFiles(urls)
                            return !urls.isEmpty
                        } isTargeted: { targeted in
                            isDropTargeted = targeted
                        }
                }

                if viewModel.showArtworkPanel {
                    Divider()
                    ArtworkPanelView(viewModel: viewModel)
                }
            }

            Divider()
            HStack {
                Text("\(viewModel.rows.count) files • \(viewModel.selectedRowIDs.count) selected")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if viewModel.hasUnsavedChanges {
                    Text("• Unsaved changes (highlighted)")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Spacer()
                if let msg = viewModel.statusMessage {
                    Text(msg)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.bar)
        }
        .sheet(isPresented: $showFindReplace) { FindReplaceSheet(viewModel: viewModel) }
        .sheet(isPresented: $showPatterns) { PatternSheet(viewModel: viewModel) }
        .sheet(isPresented: $showCleanup) { CleanupSheet(viewModel: viewModel) }
        .sheet(isPresented: $showSwap) { SwapFieldsSheet(viewModel: viewModel) }
        .sheet(item: $lookupTargetRow) { row in
            LookupReviewSheet(viewModel: viewModel, targetRow: row)
        }
    }

    private var tagToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button { presentOpenFiles() } label: { Label("Add Files", systemImage: "plus") }
                    .accessibilityLabel("Add audio files to Tag Editor")
                Button { viewModel.saveAll() } label: { Label("Save", systemImage: "square.and.arrow.down") }
                    .buttonStyle(.borderedProminent)
                    .disabled(!viewModel.hasUnsavedChanges)
                    .keyboardShortcut("s", modifiers: [.command])
                    .accessibilityLabel("Save modified tags to disk")

                Button { viewModel.revertAll() } label: { Text("Revert") }
                    .disabled(!viewModel.hasUnsavedChanges)
                    .accessibilityLabel("Revert all unsaved tag edits")

                Divider().frame(height: 18)

                Button { viewModel.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .disabled(!viewModel.canUndo)
                    .help("Undo")
                    .keyboardShortcut("z", modifiers: [.command])
                    .accessibilityLabel("Undo last tag edit")

                Button { viewModel.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                    .disabled(!viewModel.canRedo)
                    .help("Redo")
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .accessibilityLabel("Redo tag edit")

                Divider().frame(height: 18)

                Button("Find & Replace") { showFindReplace = true }
                Button("Patterns") { showPatterns = true }
                Button("Cleanup") { showCleanup = true }
                Button("Swap") { showSwap = true }
                Button("Auto #") { viewModel.autoNumberTracks() }
                Button {
                    lookupTargetRow = viewModel.targetRowsForBatch.first
                } label: {
                    Label("Look Up Online", systemImage: "globe")
                }
                .disabled(viewModel.targetRowsForBatch.isEmpty)

                Menu("Edit") {
                    Button("Copy Selection as TSV") { viewModel.copySelectionAsTSV() }
                    Button("Paste TSV / CSV") { viewModel.pasteTSVFromClipboard() }
                    Divider()
                    Button("Clear Selected Visible Fields") { viewModel.clearFields(viewModel.visibleFields) }
                    Button("Remove All Tags", role: .destructive) { viewModel.stripAllTags() }
                }

                Menu("More") {
                    Button("Import from Music App") { viewModel.importFromMusicApp() }
                    Button("Export Selection to Music Playlist…") { exportToMusicPlaylist() }
                    Button("Export CSV…") { exportCSV() }
                    Button("Export .m3u8 Playlist…") { exportM3U8() }
                    Divider()
                    Button("Open in New Window") { openWindow(id: "tag-editor") }
                }

                Button("Columns") { showColumnsPopover.toggle() }
                    .popover(isPresented: $showColumnsPopover) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(TagField.allCases) { field in
                                    Toggle(field.displayName, isOn: Binding(
                                        get: { viewModel.visibleFields.contains(field) },
                                        set: { shown in
                                            if shown {
                                                if !viewModel.visibleFields.contains(field) {
                                                    viewModel.visibleFields.append(field)
                                                }
                                            } else {
                                                viewModel.visibleFields.removeAll { $0 == field }
                                            }
                                        }
                                    ))
                                }
                            }
                            .padding()
                        }
                        .frame(width: 220, height: 320)
                    }

                Button {
                    viewModel.showArtworkPanel.toggle()
                } label: {
                    Label("Artwork", systemImage: "photo")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private func presentOpenFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        if panel.runModal() == .OK {
            viewModel.loadFiles(panel.urls)
        }
    }

    private func exportCSV() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "tags.csv"
        if panel.runModal() == .OK, let url = panel.url {
            let csv = TagExporter.exportCSV(rows: viewModel.rows, fields: viewModel.visibleFields)
            try? csv.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func exportM3U8() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "playlist.m3u8"
        if panel.runModal() == .OK, let url = panel.url {
            let urls = viewModel.targetRowsForBatch.map(\.url)
            let m3u8 = TagExporter.exportM3U8(urls: urls)
            try? m3u8.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func exportToMusicPlaylist() {
        let urls = viewModel.targetRowsForBatch.map(\.url)
        guard !urls.isEmpty else { return }
        let name = "Transcode Studio \(Date().formatted(date: .abbreviated, time: .shortened))"
        Task {
            do {
                try await MusicAppBridge.addToPlaylist(fileURLs: urls, playlistName: name)
                viewModel.statusMessage = "Added \(urls.count) track(s) to Music playlist '\(name)'"
            } catch {
                viewModel.statusMessage = error.localizedDescription
            }
        }
    }
}
