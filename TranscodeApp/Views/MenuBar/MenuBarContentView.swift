import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MenuBarContentView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.openWindow) private var openWindow
    @State private var isDropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "waveform.circle.fill")
                    .foregroundStyle(Color.accentColor)
                Text("Transcode Studio")
                    .font(.headline)
                Spacer()
                if appState.snapshot.isRunning {
                    Text("\(appState.snapshot.activeCount) active")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if appState.snapshot.isRunning {
                ProgressView(value: appState.snapshot.overallProgress, total: 1.0)
                Text("\(appState.snapshot.completedCount)/\(appState.snapshot.jobs.count) completed")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Drop audio/video files here to convert with \(appState.activePreset.name)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .frame(height: 52)
                .overlay(
                    Label("Drop Files to Convert", systemImage: "arrow.down.doc")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                )
                .dropDestination(for: URL.self) { urls, _ in
                    appState.addFilesAndFolders(urls)
                    appState.startQueue()
                    return !urls.isEmpty
                } isTargeted: { targeted in
                    isDropTargeted = targeted
                }

            HStack {
                if appState.snapshot.isRunning {
                    Button(appState.snapshot.isPaused ? "Resume" : "Pause") {
                        appState.pauseOrResumeQueue()
                    }
                    Button("Cancel") {
                        appState.cancelAll()
                    }
                }
                Spacer()
                Button("Open Window") {
                    NSApp.activate(ignoringOtherApps: true)
                    if let win = NSApp.windows.first(where: { $0.canBecomeMain }) {
                        win.makeKeyAndOrderFront(nil)
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 280)
    }
}
