import SwiftUI
import TranscodeCore
import UniformTypeIdentifiers

struct QueueView: View {
    @Environment(AppState.self) private var appState
    let onAddFilesClicked: () -> Void
    @State private var isDropTargeted = false

    var body: some View {
        @Bindable var state = appState
        VStack(spacing: 0) {
            if appState.snapshot.jobs.isEmpty {
                DropZoneView(
                    onAddFilesClicked: onAddFilesClicked,
                    onDropURLs: { appState.addFilesAndFolders($0) }
                )
            } else {
                Table(of: ConversionJob.self, selection: $state.selectedJobIDs) {
                    TableColumn("File") { job in
                        HStack(spacing: 8) {
                            Image(systemName: iconName(for: job))
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(displayTitle(for: job))
                                    .lineLimit(1)
                                if let info = job.mediaInfo, info.audioStreams.count > 1, job.status == .queued {
                                    Menu("Audio Stream #\(job.selectedStreamIndex ?? info.audioStreams[0].index)") {
                                        ForEach(info.audioStreams) { stream in
                                            Button("Stream #\(stream.index) (\(stream.codecName), \(stream.channels)ch, \(stream.language ?? "und"))") {
                                                Task { await appState.batchEngine.setSelectedStream(jobID: job.id, streamIndex: stream.index) }
                                            }
                                        }
                                    }
                                    .menuStyle(.borderlessButton)
                                    .font(.caption2)
                                }
                                if let err = job.errorMessage {
                                    Text(err)
                                        .font(.caption)
                                        .foregroundStyle(job.status == .skipped ? .orange : .red)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                    .width(min: 180, ideal: 240)

                    TableColumn("Source") { job in
                        Text(sourceSummary(job))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 120, ideal: 160)

                    TableColumn("Target") { job in
                        Text(targetSummary(job))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 90, ideal: 120)

                    TableColumn("Status") { job in
                        statusBadge(for: job)
                    }
                    .width(min: 90, ideal: 105)

                    TableColumn("Progress") { job in
                        ProgressView(value: job.progress, total: 1.0)
                            .progressViewStyle(.linear)
                            .accessibilityValue("\(Int(job.progress * 100)) percent")
                    }
                    .width(min: 80, ideal: 110)

                    TableColumn("Elapsed / Actions") { job in
                        HStack(spacing: 6) {
                            if let elapsed = job.elapsedSeconds {
                                Text(formatDuration(elapsed))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("—")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            Spacer()
                            Button {
                                appState.inspectedJob = job
                            } label: {
                                Image(systemName: "info.circle")
                            }
                            .buttonStyle(.borderless)
                            .help("Inspect job details and FFmpeg command")
                            .accessibilityLabel("Inspect \(job.sourceURL.lastPathComponent)")
                        }
                    }
                    .width(min: 100, ideal: 120)
                } rows: {
                    ForEach(appState.snapshot.jobs) { job in
                        TableRow(job)
                            .contextMenu {
                                Button("Details…") {
                                    appState.inspectedJob = job
                                }
                                if job.status == .converting || job.status == .analyzing {
                                    Button("Pause") {
                                        Task { await appState.batchEngine.pauseJob(id: job.id) }
                                    }
                                } else if job.status == .paused {
                                    Button("Resume") {
                                        Task { await appState.batchEngine.resumeJob(id: job.id) }
                                    }
                                }
                                if job.status == .queued || job.status == .converting || job.status == .paused {
                                    Button("Cancel") {
                                        Task { await appState.batchEngine.cancelJob(id: job.id) }
                                    }
                                }
                                if let firstOut = job.outputURLs.first {
                                    Button("Reveal Output in Finder") {
                                        NSWorkspace.shared.activateFileViewerSelecting([firstOut])
                                    }
                                }
                                Divider()
                                Button("Remove", role: .destructive) {
                                    Task { await appState.batchEngine.removeJob(id: job.id) }
                                }
                            }
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.accentColor, lineWidth: isDropTargeted ? 2 : 0)
                )
                .dropDestination(for: URL.self) { items, _ in
                    appState.addFilesAndFolders(items)
                    return !items.isEmpty
                } isTargeted: { targeted in
                    isDropTargeted = targeted
                }

                queueFooterBar
            }
        }
    }

    private var queueFooterBar: some View {
        HStack(spacing: 16) {
            let snap = appState.snapshot
            Text("\(snap.completedCount)/\(snap.jobs.count) files")
                .font(.caption.monospacedDigit())
            Text("In: \(ByteCountFormatter.string(fromByteCount: snap.totalInputBytes, countStyle: .file))")
                .font(.caption)
                .foregroundStyle(.secondary)
            if snap.totalOutputBytes > 0 {
                Text("Out: \(ByteCountFormatter.string(fromByteCount: snap.totalOutputBytes, countStyle: .file))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if snap.isRunning {
                ProgressView(value: snap.overallProgress, total: 1.0)
                    .frame(width: 140)
                if let eta = snap.estimatedRemainingSeconds {
                    Text("ETA \(formatDuration(eta))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func displayTitle(for job: ConversionJob) -> String {
        if let cue = job.cueSegment {
            let t = cue.cueTags.title ?? "Track \(cue.trackNumber)"
            return String(format: "%02d. %@ (%@)", cue.trackNumber, t, job.sourceURL.lastPathComponent)
        }
        return job.sourceURL.lastPathComponent
    }

    private func iconName(for job: ConversionJob) -> String {
        if job.isMidiSource { return "pianokeys" }
        if job.mediaInfo?.hasVideoStream == true { return "film" }
        return "music.note"
    }

    private func sourceSummary(_ job: ConversionJob) -> String {
        guard let stream = job.mediaInfo?.primaryAudioStream else {
            return job.sourceURL.pathExtension.uppercased()
        }
        let codec = stream.codecName.uppercased()
        let sr = stream.sampleRate > 0 ? "\(stream.sampleRate / 1000)kHz" : ""
        let ch = stream.channels == 1 ? "Mono" : (stream.channels == 2 ? "Stereo" : "\(stream.channels)ch")
        let dur = job.mediaInfo.map { formatDuration($0.duration) } ?? ""
        return [codec, sr, ch, dur].filter { !$0.isEmpty }.joined(separator: " • ")
    }

    private func targetSummary(_ job: ConversionJob) -> String {
        if job.wasPassThrough {
            return "Pass-through"
        }
        let labels = appState.activePreset.outputs.map(\.label)
        return labels.joined(separator: " + ")
    }

    @ViewBuilder
    private func statusBadge(for job: ConversionJob) -> some View {
        switch job.status {
        case .queued:
            Label("Queued", systemImage: "clock").font(.caption).foregroundStyle(.secondary)
        case .analyzing:
            Label("Analyzing", systemImage: "magnifyingglass").font(.caption).foregroundStyle(.blue)
        case .converting:
            Label("Converting", systemImage: "arrow.triangle.2.circlepath").font(.caption).foregroundStyle(.blue)
        case .verifying:
            Label("Verifying", systemImage: "checkmark.shield").font(.caption).foregroundStyle(.teal)
        case .paused:
            Label("Paused", systemImage: "pause.circle").font(.caption).foregroundStyle(.orange)
        case .done:
            Label("Done", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
        case .skipped:
            Label("Skipped", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
        case .failed:
            Label("Failed", systemImage: "xmark.octagon.fill").font(.caption).foregroundStyle(.red)
        case .cancelled:
            Label("Cancelled", systemImage: "slash.circle").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func formatDuration(_ secs: Double) -> String {
        let total = Int(secs.rounded())
        let m = total / 60
        let s = total % 60
        return String(format: "%d:%02d", m, s)
    }
}
