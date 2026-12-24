import SwiftUI
import TranscodeCore

struct HistoryView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if appState.historyEntries.isEmpty {
                ContentUnavailableView(
                    "No Batch History Yet",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("Completed conversion batches will appear here.")
                )
            } else {
                List(appState.historyEntries) { entry in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.presetName)
                                .font(.headline)
                            Text("\(entry.finishedAt.formatted(date: .abbreviated, time: .shortened)) • \(entry.succeededCount)/\(entry.totalFiles) succeeded • \(entry.failedCount) failed")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(String(format: "%.1fs", entry.elapsedSeconds))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        if let folder = entry.outputFolderURL {
                            Button("Reveal") {
                                NSWorkspace.shared.open(folder)
                            }
                            .controlSize(.small)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }
}
