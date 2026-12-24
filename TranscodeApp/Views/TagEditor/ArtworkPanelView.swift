import AppKit
import SwiftUI
import TranscodeCore
import UniformTypeIdentifiers

struct ArtworkPanelView: View {
    let viewModel: TagEditorViewModel
    @State private var isDropTargeted = false

    private var activeRow: TagFileRow? {
        viewModel.targetRowsForBatch.first
    }

    private var activeArtwork: ArtworkItem? {
        activeRow?.currentTags.artworks.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Cover Artwork")
                .font(.headline)

            Group {
                if let art = activeArtwork, let nsImg = NSImage(data: art.data) {
                    Image(nsImage: nsImg)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 210)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "photo")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("Drop image here")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 160)
                    .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.accentColor, lineWidth: isDropTargeted ? 2 : 0)
            )
            .dropDestination(for: URL.self) { urls, _ in
                guard let imgURL = urls.first, let data = try? Data(contentsOf: imgURL) else { return false }
                let mime = imgURL.pathExtension.lowercased() == "png" ? "image/png" : "image/jpeg"
                viewModel.setArtwork([ArtworkItem(mimeType: mime, pictureType: "Front Cover", data: data)])
                return true
            } isTargeted: { targeted in
                isDropTargeted = targeted
            }

            if let art = activeArtwork {
                let dims = ArtworkProcessor.imageDimensions(for: art.data)
                let sizeKB = art.data.count / 1024
                Text("\(art.mimeType) • \(dims.map { "\($0.width)×\($0.height)" } ?? "?") • \(sizeKB) KB")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button("Replace…") {
                    chooseImage()
                }
                Button("Remove", role: .destructive) {
                    viewModel.setArtwork([])
                }
                .disabled(activeArtwork == nil)
            }

            Button("Load from Local Folder") {
                loadFromLocalFolder()
            }
            .disabled(viewModel.targetRowsForBatch.isEmpty)

            if let art = activeArtwork {
                Divider()
                Menu("Resize Max Dimension") {
                    ForEach(ArtworkResizePreset.allCases, id: \.rawValue) { preset in
                        Button("\(preset.rawValue) px") {
                            if let resized = try? ArtworkProcessor.resizeAndConvert(
                                data: art.data,
                                maxDimension: preset.rawValue,
                                targetMimeType: art.mimeType
                            ) {
                                viewModel.setArtwork([resized])
                            }
                        }
                    }
                }
                HStack {
                    Button("To JPEG") {
                        if let conv = try? ArtworkProcessor.resizeAndConvert(data: art.data, targetMimeType: "image/jpeg") {
                            viewModel.setArtwork([conv])
                        }
                    }
                    Button("To PNG") {
                        if let conv = try? ArtworkProcessor.resizeAndConvert(data: art.data, targetMimeType: "image/png") {
                            viewModel.setArtwork([conv])
                        }
                    }
                }
                Button("Export as JPEG…") {
                    exportJPEG(art)
                }
            }

            Spacer()
        }
        .padding()
        .frame(width: 240)
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.jpeg, .png]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) {
            let mime = url.pathExtension.lowercased() == "png" ? "image/png" : "image/jpeg"
            viewModel.setArtwork([ArtworkItem(mimeType: mime, pictureType: "Front Cover", data: data)])
        }
    }

    private func loadFromLocalFolder() {
        var matched = 0
        var artChanges: [(UUID, [ArtworkItem], [ArtworkItem])] = []
        for row in viewModel.targetRowsForBatch {
            if let sidecar = ArtworkProcessor.findLocalSidecarArtwork(near: row.url),
               let data = try? Data(contentsOf: sidecar) {
                let mime = sidecar.pathExtension.lowercased() == "png" ? "image/png" : "image/jpeg"
                let art = ArtworkItem(mimeType: mime, pictureType: "Front Cover", data: data)
                artChanges.append((row.id, row.currentTags.artworks, [art]))
                matched += 1
            }
        }
        viewModel.history.apply(TagEditBatch(label: "Load Local Cover Art", artworkChanges: artChanges))
        viewModel.syncFromHistory()
        viewModel.statusMessage = "Loaded local artwork for \(matched) file(s)"
    }

    private func exportJPEG(_ art: ArtworkItem) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.jpeg]
        panel.nameFieldStringValue = "cover.jpg"
        if panel.runModal() == .OK, let url = panel.url {
            try? ArtworkProcessor.exportAsJPEG(art, to: url)
        }
    }
}
