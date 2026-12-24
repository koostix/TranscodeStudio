import AppKit
import SwiftUI
import TranscodeCore

struct WatchFoldersView: View {
    @Environment(AppState.self) private var appState
    @State private var showAddSheet = false
    @State private var newFolderURL: URL?
    @State private var newOutputURL: URL?
    @State private var selectedPresetID: UUID = BuiltInPresets.all[0].id

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Watch Folders")
                    .font(.title2.bold())
                Spacer()
                Button {
                    selectedPresetID = appState.activePreset.id
                    newFolderURL = nil
                    newOutputURL = nil
                    showAddSheet = true
                } label: {
                    Label("Add Watch Folder…", systemImage: "folder.badge.plus")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()

            Divider()

            if appState.watchFolderRules.isEmpty {
                ContentUnavailableView(
                    "No Watch Folders",
                    systemImage: "folder.badge.gearshape",
                    description: Text("Add a folder and preset to automatically convert newly dropped audio files.")
                )
            } else {
                List(appState.watchFolderRules) { rule in
                    HStack(spacing: 12) {
                        Toggle("", isOn: Binding(
                            get: { rule.isEnabled },
                            set: { enabled in
                                var updated = rule
                                updated.isEnabled = enabled
                                appState.updateWatchRule(updated)
                            }
                        ))
                        .labelsHidden()

                        VStack(alignment: .leading, spacing: 3) {
                            Text(rule.folderURL.path)
                                .font(.headline)
                                .lineLimit(1)
                            let presetName = appState.presets.first(where: { $0.id == rule.presetID })?.name ?? "Preset"
                            Text("Preset: \(presetName) • Out: \(rule.outputFolderURL?.lastPathComponent ?? "Default")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button("Open") {
                            NSWorkspace.shared.open(rule.folderURL)
                        }
                        .controlSize(.small)

                        Button("Remove", role: .destructive) {
                            appState.removeWatchRule(id: rule.id)
                        }
                        .controlSize(.small)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .sheet(isPresented: $showAddSheet) {
            VStack(alignment: .leading, spacing: 14) {
                Text("New Watch Folder").font(.title3.bold())

                HStack {
                    Text(newFolderURL?.path ?? "No folder selected")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Button("Choose Folder…") {
                        let p = NSOpenPanel()
                        p.canChooseDirectories = true
                        p.canChooseFiles = false
                        if p.runModal() == .OK {
                            newFolderURL = p.url
                        }
                    }
                }

                Picker("Preset", selection: $selectedPresetID) {
                    ForEach(appState.presets) { preset in
                        Text(preset.name).tag(preset.id)
                    }
                }

                HStack {
                    Text(newOutputURL?.path ?? "Output: Default Destination")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Button("Output Folder…") {
                        let p = NSOpenPanel()
                        p.canChooseDirectories = true
                        p.canChooseFiles = false
                        p.canCreateDirectories = true
                        if p.runModal() == .OK {
                            newOutputURL = p.url
                        }
                    }
                }

                HStack {
                    Spacer()
                    Button("Cancel") { showAddSheet = false }
                    Button("Add") {
                        if let folder = newFolderURL {
                            try? BookmarkStore.shared.saveBookmark(for: folder, identifier: "watch_\(folder.path)")
                            let rule = WatchFolderRule(
                                folderURL: folder,
                                presetID: selectedPresetID,
                                isEnabled: true,
                                outputFolderURL: newOutputURL
                            )
                            appState.addWatchRule(rule)
                            showAddSheet = false
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(newFolderURL == nil)
                }
            }
            .padding(20)
            .frame(width: 460)
        }
    }
}
