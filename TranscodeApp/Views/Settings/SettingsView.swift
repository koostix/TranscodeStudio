import SwiftUI
import TranscodeCore

struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @State private var acoustIDKey: String = KeychainStore.shared.readKeychainOnly(for: .acoustID) ?? ""
    @State private var discogsToken: String = KeychainStore.shared.readKeychainOnly(for: .discogs) ?? ""
    @State private var accountSaveNotice: String?

    var body: some View {
        @Bindable var state = appState
        TabView {
            Form {
                Stepper("Parallel Workers: \(state.concurrencyCount)", value: $state.concurrencyCount, in: 1...max(1, ProcessInfo.processInfo.activeProcessorCount))
                Toggle("Verify decoded output after conversion", isOn: $state.verifyOutputs)
                Toggle("Show macOS notification on batch completion", isOn: $state.notificationsEnabled)
                Toggle("Show Menu Bar Status Icon (supports Watch Folders in background)", isOn: $state.showMenuBarExtra)
                Picker("CUE Sheet Pre-gap (INDEX 00)", selection: $state.cuePregapPolicy) {
                    Text("Discard").tag(CuePregapPolicy.discard)
                    Text("Append to Previous Track").tag(CuePregapPolicy.appendToPrevious)
                    Text("Prepend to Next Track").tag(CuePregapPolicy.prependToNext)
                }
                HStack {
                    Text("Default Output Folder")
                    Spacer()
                    Text(state.defaultOutputDirectory.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Button("Choose…") {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        panel.canCreateDirectories = true
                        if panel.runModal() == .OK, let url = panel.url {
                            state.defaultOutputDirectory = url
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("General", systemImage: "gear") }

            Form {
                Text("Per-format defaults are configured per Preset in the Inspector or Presets tab.")
                    .foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            .tabItem { Label("Formats", systemImage: "waveform") }

            Form {
                SecureField("AcoustID API Key", text: $acoustIDKey)
                SecureField("Discogs Personal Token", text: $discogsToken)
                HStack {
                    Button("Save to Keychain") {
                        do {
                            try KeychainStore.shared.saveCredential(acoustIDKey, for: .acoustID)
                            try KeychainStore.shared.saveCredential(discogsToken, for: .discogs)
                            accountSaveNotice = "Saved credentials securely to Keychain."
                        } catch {
                            accountSaveNotice = "Keychain save failed: \(error.localizedDescription)"
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    if let accountSaveNotice {
                        Text(accountSaveNotice)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Text("MusicBrainz requires no account (rate-limited to 1 req/sec). Online lookups only run when you click Look Up Online.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            .tabItem { Label("Lookup Accounts", systemImage: "person.crop.circle") }

            Form {
                if let report = state.toolReport {
                    LabeledContent("FFmpeg") {
                        Text(report.ffmpeg.path ?? "Not found")
                            .font(.caption)
                            .foregroundStyle(report.ffmpeg.path == nil ? .red : .secondary)
                    }
                    LabeledContent("FFmpeg Build") {
                        Text(report.isFFmpegLGPLBundled ? "Bundled LGPL" : "Development System Binary")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    LabeledContent("FFprobe", value: report.ffprobe.path ?? "Not found")
                    LabeledContent("AudioToolbox Helper", value: report.atHelper.path ?? "Not found")
                    LabeledContent("fpcalc (Chromaprint)", value: report.fpcalc.path ?? "Not found")
                    LabeledContent("FluidSynth", value: report.fluidsynth.path ?? "Not found")
                    LabeledContent("SoundFont", value: report.soundFontPath ?? "Default not bundled yet")
                }
                HStack {
                    TextField("Custom SoundFont (.sf2 / .sf3)", text: $state.customSoundFontPath)
                    Button("Browse…") {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = true
                        panel.canChooseDirectories = false
                        if panel.runModal() == .OK, let url = panel.url {
                            state.customSoundFontPath = url.path
                        }
                    }
                }
                Button("Refresh Tool Versions") {
                    appState.refreshToolReport()
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("Engine", systemImage: "cpu") }

            Form {
                LabeledContent("Logs Directory", value: JobLogger.defaultLogsDirectory.path)
                Button("Open Logs Folder") {
                    try? FileManager.default.createDirectory(at: JobLogger.defaultLogsDirectory, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(JobLogger.defaultLogsDirectory)
                }
            }
            .formStyle(.grouped)
            .tabItem { Label("Advanced", systemImage: "wrench.and.screwdriver") }
        }
        .padding(16)
        .frame(width: 580, height: 380)
    }
}
