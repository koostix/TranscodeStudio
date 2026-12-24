import SwiftUI
import TranscodeCore

struct JobDetailSheet: View {
    let job: ConversionJob
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(job.sourceURL.lastPathComponent)
                        .font(.title3.bold())
                    Text(job.sourceURL.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let info = job.mediaInfo {
                        GroupBox("Source Stream Info") {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Container: \(info.formatLongName ?? info.formatName) • Duration: \(String(format: "%.2fs", info.duration))")
                                ForEach(info.audioStreams) { stream in
                                    Text("Stream #\(stream.index): \(stream.codecName) • \(stream.sampleRate) Hz • \(stream.bitDepth.map { "\($0)-bit" } ?? "n/a") • \(stream.channels) ch (\(stream.channelLayout ?? "default"))")
                                        .font(.caption)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(4)
                        }
                    }

                    if let loud = job.loudnessMeasured {
                        GroupBox("Loudness Measurement") {
                            Text(String(format: "Integrated: %.2f LUFS • True Peak: %.2f dBTP • LRA: %.2f LU", loud.integratedLUFS, loud.truePeakDBTP, loud.loudnessRangeLU))
                                .font(.caption)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(4)
                        }
                    }

                    if !job.warnings.isEmpty {
                        GroupBox("Warnings") {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(job.warnings, id: \.self) { w in
                                    Label(w, systemImage: "exclamationmark.triangle")
                                        .font(.caption)
                                        .foregroundStyle(.orange)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(4)
                        }
                    }

                    if !job.generatedCommands.isEmpty {
                        GroupBox("Pipeline Command(s)") {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(job.generatedCommands, id: \.self) { cmd in
                                    Text(cmd)
                                        .font(.system(.caption, design: .monospaced))
                                        .textSelection(.enabled)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(4)
                        }
                    }

                    if !job.outputURLs.isEmpty {
                        GroupBox("Output File(s)") {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(job.outputURLs, id: \.self) { url in
                                    HStack {
                                        Text(url.path)
                                            .font(.caption)
                                            .textSelection(.enabled)
                                        Spacer()
                                        Button("Reveal") {
                                            NSWorkspace.shared.activateFileViewerSelecting([url])
                                        }
                                        .controlSize(.small)
                                    }
                                }
                            }
                            .padding(4)
                        }
                    }

                    if let logURL = job.logFileURL {
                        HStack {
                            Text("Job log: \(logURL.lastPathComponent)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Open Log") {
                                NSWorkspace.shared.open(logURL)
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 640, height: 480)
    }
}
