import AppKit
import SwiftUI
import TranscodeCore

struct ContentView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var state = appState
        NavigationSplitView {
            SidebarView()
        } detail: {
            mainWorkspace
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .inspector(isPresented: Binding(
            get: { state.showInspector && state.selectedSection == .queue },
            set: { state.showInspector = $0 }
        )) {
            InspectorView()
                .inspectorColumnWidth(min: 280, ideal: 310, max: 380)
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    presentAddFilesPanel()
                } label: {
                    Label("Add Files", systemImage: "plus")
                }
                .help("Add Files or Folder")
                .accessibilityLabel("Add files to queue")
            }

            ToolbarItem(placement: .principal) {
                Picker("Preset", selection: Binding(
                    get: { state.activePreset.id },
                    set: { newID in
                        if let match = state.presets.first(where: { $0.id == newID }) {
                            state.selectPreset(match)
                        }
                    }
                )) {
                    ForEach(state.presets) { preset in
                        Text(preset.name).tag(preset.id)
                    }
                }
                .labelsHidden()
                .frame(minWidth: 200, idealWidth: 240, maxWidth: 280)
                .accessibilityLabel("Active conversion preset")
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    state.startQueue()
                } label: {
                    Label("Start", systemImage: "play.fill")
                }
                .disabled(state.snapshot.jobs.isEmpty)
                .help("Start Conversion (⌘R)")
                .accessibilityLabel("Start conversion")

                Button {
                    state.pauseOrResumeQueue()
                } label: {
                    Label(
                        state.snapshot.isPaused ? "Resume" : "Pause",
                        systemImage: state.snapshot.isPaused ? "play.circle" : "pause.fill"
                    )
                }
                .disabled(!state.snapshot.isRunning)
                .help(state.snapshot.isPaused ? "Resume Queue" : "Pause Queue")
                .accessibilityLabel(state.snapshot.isPaused ? "Resume queue" : "Pause queue")

                Button {
                    state.clearCompleted()
                } label: {
                    Label("Clear Completed", systemImage: "trash")
                }
                .disabled(state.snapshot.completedCount == 0)
                .help("Clear Completed Jobs")
                .accessibilityLabel("Clear completed jobs")

                Button {
                    state.revealLastOutput()
                } label: {
                    Label("Reveal Output", systemImage: "folder")
                }
                .help("Reveal Output in Finder")
                .accessibilityLabel("Reveal output folder in Finder")

                Button {
                    state.showInspector.toggle()
                } label: {
                    Label("Inspector", systemImage: "sidebar.right")
                }
                .help("Toggle Inspector")
                .accessibilityLabel("Toggle Inspector panel")
            }
        }
        .sheet(item: $state.inspectedJob) { job in
            JobDetailSheet(job: job)
        }
        .sheet(isPresented: $state.showBatchSummary) {
            if let summary = state.lastBatchSummary {
                BatchSummarySheet(
                    summary: summary,
                    onRevealOutput: { state.revealLastOutput() },
                    onRetryFailed: { state.retryFailed() }
                )
            }
        }
        .alert("Resume Unfinished Batch?", isPresented: $state.showResumePrompt) {
            Button("Resume") { state.resumeSavedQueue() }
            Button("Discard", role: .destructive) { state.discardSavedQueue() }
        } message: {
            Text("Transcode Studio closed while a batch was still queued. Would you like to restore the remaining jobs?")
        }
    }

    @ViewBuilder
    private var mainWorkspace: some View {
        switch appState.selectedSection {
        case .queue:
            QueueView(onAddFilesClicked: presentAddFilesPanel)
        case .tagEditor:
            TagEditorView(viewModel: appState.tagEditorViewModel)
        case .presets:
            PresetsView()
        case .watchFolders:
            WatchFoldersView()
        case .history:
            HistoryView()
        }
    }

    private func presentAddFilesPanel() {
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
