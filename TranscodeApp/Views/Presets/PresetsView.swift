import AppKit
import SwiftUI
import TranscodeCore
import UniformTypeIdentifiers

struct PresetsView: View {
    @Environment(AppState.self) private var appState
    @State private var newPresetName = ""
    @State private var showSaveSheet = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Presets")
                    .font(.title2.bold())
                Spacer()
                Button("Save Active as Preset…") {
                    newPresetName = "\(appState.activePreset.name) Copy"
                    showSaveSheet = true
                }
                Button("Import JSON…") {
                    importPreset()
                }
            }
            .padding()

            Divider()

            List(appState.presets) { preset in
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(preset.name).font(.headline)
                            if preset.isBuiltIn {
                                Text("Built-in")
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.quaternary, in: Capsule())
                            }
                            if preset.outputs.count > 1 {
                                Text("\(preset.outputs.count) outputs")
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.15), in: Capsule())
                            }
                        }
                        Text(preset.summary.isEmpty ? preset.outputs.map(\.label).joined(separator: " + ") : preset.summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Export…") {
                        exportPreset(preset)
                    }
                    .controlSize(.small)

                    Button("Duplicate") {
                        duplicatePreset(preset)
                    }
                    .controlSize(.small)

                    if !preset.isBuiltIn {
                        Button("Delete", role: .destructive) {
                            try? appState.presetStore.deleteUserPreset(id: preset.id)
                            appState.presets = appState.presetStore.allPresets()
                        }
                        .controlSize(.small)
                    }

                    Button("Use") {
                        appState.selectPreset(preset)
                        appState.selectedSection = .queue
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(.vertical, 4)
            }
        }
        .sheet(isPresented: $showSaveSheet) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Save Preset").font(.headline)
                TextField("Preset Name", text: $newPresetName)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Button("Cancel") { showSaveSheet = false }
                    Button("Save") {
                        var copy = appState.activePreset
                        copy = Preset(
                            id: UUID(),
                            name: newPresetName.isEmpty ? "Custom Preset" : newPresetName,
                            summary: copy.outputs.map(\.label).joined(separator: " + "),
                            isBuiltIn: false,
                            outputs: copy.outputs,
                            effects: copy.effects,
                            tags: copy.tags,
                            destination: copy.destination
                        )
                        try? appState.presetStore.saveOrUpdate(copy)
                        appState.presets = appState.presetStore.allPresets()
                        appState.selectPreset(copy)
                        showSaveSheet = false
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(20)
            .frame(width: 360)
        }
    }

    private func duplicatePreset(_ preset: Preset) {
        let copy = Preset(
            id: UUID(),
            name: "\(preset.name) Copy",
            summary: preset.summary,
            isBuiltIn: false,
            outputs: preset.outputs,
            effects: preset.effects,
            tags: preset.tags,
            destination: preset.destination
        )
        try? appState.presetStore.saveOrUpdate(copy)
        appState.presets = appState.presetStore.allPresets()
    }

    private func exportPreset(_ preset: Preset) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\(OutputNamer.sanitizeFilenameComponent(preset.name)).json"
        if panel.runModal() == .OK, let url = panel.url {
            try? appState.presetStore.exportPreset(preset, to: url)
        }
    }

    private func importPreset() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            _ = try? appState.presetStore.importPreset(from: url)
            appState.presets = appState.presetStore.allPresets()
        }
    }
}
