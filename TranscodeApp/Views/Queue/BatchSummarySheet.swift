import SwiftUI
import TranscodeCore

struct BatchSummarySheet: View {
    let summary: BatchSummary
    let onRevealOutput: () -> Void
    let onRetryFailed: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: summary.failedCount > 0 ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.title)
                    .foregroundStyle(summary.failedCount > 0 ? .orange : .green)
                VStack(alignment: .leading) {
                    Text(summary.failedCount > 0 ? "Batch Finished with Failures" : "Batch Conversion Complete")
                        .font(.title3.bold())
                    Text("Elapsed: \(String(format: "%.1fs", summary.elapsedSeconds)) • \(summary.succeededCount) succeeded • \(summary.skippedCount) skipped • \(summary.failedCount) failed")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if !summary.failures.isEmpty {
                GroupBox("Failed Files") {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(summary.failures, id: \.jobID) { item in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.fileName).font(.callout.bold())
                                    Text(item.reason).font(.caption).foregroundStyle(.red)
                                }
                                Divider()
                            }
                        }
                        .padding(6)
                    }
                    .frame(maxHeight: 200)
                }
            }

            HStack {
                Button("Reveal in Finder") {
                    onRevealOutput()
                }
                if summary.failedCount > 0 {
                    Button("Retry Failed") {
                        dismiss()
                        onRetryFailed()
                    }
                }
                Spacer()
                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(22)
        .frame(width: 520)
    }
}
