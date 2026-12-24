import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ArtworkResizePreset: Int, CaseIterable, Sendable {
    case px600 = 600
    case px1000 = 1000
    case px1400 = 1400
    case px3000 = 3000
}

public enum ArtworkProcessorError: LocalizedError, Sendable {
    case invalidImageData
    case encodeFailed

    public var errorDescription: String? {
        switch self {
        case .invalidImageData: return "Could not decode image data."
        case .encodeFailed: return "Could not encode output image."
        }
    }
}

public enum ArtworkProcessor {
    public static func resizeAndConvert(
        data: Data,
        maxDimension: Int? = nil,
        targetMimeType: String = "image/jpeg",
        jpegQuality: Double = 0.90
    ) throws -> ArtworkItem {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ArtworkProcessorError.invalidImageData
        }

        let finalImage: CGImage
        if let maxDim = maxDimension, max(cgImage.width, cgImage.height) > maxDim {
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxDim
            ]
            guard let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary) else {
                throw ArtworkProcessorError.invalidImageData
            }
            finalImage = thumb
        } else {
            finalImage = cgImage
        }

        let utType: UTType = (targetMimeType == "image/png") ? .png : .jpeg
        let outData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(outData, utType.identifier as CFString, 1, nil) else {
            throw ArtworkProcessorError.encodeFailed
        }
        var destProps: [CFString: Any] = [:]
        if utType == .jpeg {
            destProps[kCGImageDestinationLossyCompressionQuality] = jpegQuality
        }
        CGImageDestinationAddImage(dest, finalImage, destProps as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw ArtworkProcessorError.encodeFailed
        }

        return ArtworkItem(
            mimeType: targetMimeType,
            pictureType: "Front Cover",
            description: "",
            data: outData as Data
        )
    }

    public static func imageDimensions(for data: Data) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else {
            return nil
        }
        return (w, h)
    }

    public static func findLocalSidecarArtwork(near audioURL: URL) -> URL? {
        let dir = audioURL.deletingLastPathComponent()
        let fm = FileManager.default
        let candidates = [
            "cover.jpg", "cover.jpeg", "cover.png",
            "folder.jpg", "folder.jpeg", "folder.png",
            "front.jpg", "front.jpeg", "front.png",
            "artwork.jpg", "artwork.png"
        ]
        for name in candidates {
            let url = dir.appendingPathComponent(name)
            if fm.fileExists(atPath: url.path) {
                return url
            }
        }
        // Fallback: any single jpg/png in the folder
        if let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            return items.first { ["jpg", "jpeg", "png"].contains($0.pathExtension.lowercased()) }
        }
        return nil
    }

    public static func exportAsJPEG(_ item: ArtworkItem, to url: URL) throws {
        let converted = try resizeAndConvert(data: item.data, maxDimension: nil, targetMimeType: "image/jpeg")
        try converted.data.write(to: url, options: .atomic)
    }
}
