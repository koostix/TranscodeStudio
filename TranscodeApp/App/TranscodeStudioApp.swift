import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct TranscodeStudioApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup("Transcode Studio") {
            ContentView()
                .environment(appState)
                .onAppear {
                    appDelegate.appState = appState
                }
                .frame(minWidth: 960, minHeight: 620)
        }
        .commands {
            CommandGroup(after: .newItem) {
                Button("Add Files or Folder...") {
                    presentOpenPanel()
                }
                .keyboardShortcut("o", modifiers: [.command])
            }
            CommandMenu("Queue") {
                Button("Start Conversion") {
                    appState.startQueue()
                }
                .keyboardShortcut("r", modifiers: [.command])
                .disabled(appState.snapshot.jobs.isEmpty)

                Button(appState.snapshot.isPaused ? "Resume Queue" : "Pause Queue") {
                    appState.pauseOrResumeQueue()
                }
                .keyboardShortcut("p", modifiers: [.command, .option])
                .disabled(!appState.snapshot.isRunning)

                Button("Cancel All") {
                    appState.cancelAll()
                }
                .keyboardShortcut(".", modifiers: [.command])
                .disabled(!appState.snapshot.isRunning)
            }
        }

        Settings {
            SettingsView()
                .environment(appState)
        }

        WindowGroup("Tag Editor", id: "tag-editor") {
            TagEditorView(viewModel: TagEditorViewModel())
                .frame(minWidth: 760, minHeight: 500)
        }

        MenuBarExtra("Transcode Studio", systemImage: "waveform.circle", isInserted: $appState.showMenuBarExtra) {
            MenuBarContentView()
                .environment(appState)
        }
        .menuBarExtraStyle(.window)
    }

    private func presentOpenPanel() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.prompt = "Add to Queue"
        if panel.runModal() == .OK {
            appState.addFilesAndFolders(panel.urls)
        }
    }
}
