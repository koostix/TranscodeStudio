import SwiftUI
import UniformTypeIdentifiers

struct DropZoneView: View {
    let onAddFilesClicked: () -> Void
    let onDropURLs: ([URL]) -> Void
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "waveform.badge.plus")
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(isTargeted ? Color.accentColor : Color.secondary)

            Text("Drop audio, video, MIDI, or CUE files")
                .font(.title2.weight(.medium))

            Text("Supports 200+ formats • Batch convert, normalize, and tag in parallel")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Button("Add Files or Folder…", action: onAddFilesClicked)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityLabel("Add files or folder to conversion queue")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    isTargeted ? Color.accentColor : Color.secondary.opacity(0.25),
                    style: StrokeStyle(lineWidth: 2, dash: [8, 6])
                )
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(isTargeted ? Color.accentColor.opacity(0.08) : Color.clear)
                )
                .padding(24)
        )
        .dropDestination(for: URL.self) { items, _ in
            onDropURLs(items)
            return !items.isEmpty
        } isTargeted: { targeted in
            isTargeted = targeted
        }
    }
}
