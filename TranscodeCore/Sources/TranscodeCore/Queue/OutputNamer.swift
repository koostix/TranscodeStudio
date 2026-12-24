import Foundation

public struct OutputNamingContext: Sendable {
    public let sourceURL: URL
    public let relativeRootURL: URL?
    public let presetName: String
    public let targetExtension: String
    public let sampleRate: Int?
    public let bitDepth: Int?
    public let tags: TagRecord?
    public let counter: Int
    public let cueTrackNumber: Int?
    public let cueTrackTitle: String?
    public let streamIndexSuffix: String?

    public init(
        sourceURL: URL,
        relativeRootURL: URL? = nil,
        presetName: String = "Custom",
        targetExtension: String,
        sampleRate: Int? = nil,
        bitDepth: Int? = nil,
        tags: TagRecord? = nil,
        counter: Int = 1,
        cueTrackNumber: Int? = nil,
        cueTrackTitle: String? = nil,
        streamIndexSuffix: String? = nil
    ) {
        self.sourceURL = sourceURL
        self.relativeRootURL = relativeRootURL
        self.presetName = presetName
        self.targetExtension = targetExtension
        self.sampleRate = sampleRate
        self.bitDepth = bitDepth
        self.tags = tags
        self.counter = counter
        self.cueTrackNumber = cueTrackNumber
        self.cueTrackTitle = cueTrackTitle
        self.streamIndexSuffix = streamIndexSuffix
    }
}

public enum OutputNamer {
    public static func resolveOutputURL(
        destination: DestinationConfig,
        context: OutputNamingContext,
        templateOverride: String? = nil
    ) -> URL {
        let baseDir = resolveOutputDirectory(destination: destination, context: context)
        let template = templateOverride ?? destination.filenameTemplate

        var stem: String
        if let template, !template.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            stem = applyTemplate(template, context: context)
        } else {
            let originalStem = context.sourceURL.deletingPathExtension().lastPathComponent
            if let num = context.cueTrackNumber {
                let titlePart = (context.cueTrackTitle?.isEmpty == false) ? " - \(context.cueTrackTitle!)" : ""
                stem = String(format: "%02d - %@%@", num, originalStem, titlePart)
            } else {
                stem = originalStem
            }
        }

        if let suffix = context.streamIndexSuffix, !suffix.isEmpty {
            stem += suffix
        }

        let sanitizedStem = sanitizeFilenameComponent(stem)
        let finalStem = sanitizedStem.isEmpty ? "output_\(context.counter)" : sanitizedStem
        let url = baseDir.appendingPathComponent("\(finalStem).\(context.targetExtension)")
        if url.standardizedFileURL == context.sourceURL.standardizedFileURL {
            return baseDir.appendingPathComponent("\(finalStem) (converted).\(context.targetExtension)")
        }
        return url
    }

    public static func resolveOutputDirectory(destination: DestinationConfig, context: OutputNamingContext) -> URL {
        let rootDir: URL
        switch destination.mode {
        case .sameAsSource:
            rootDir = context.sourceURL.deletingLastPathComponent()
        case .customFolder, .removableVolume:
            rootDir = destination.customFolderURL ?? context.sourceURL.deletingLastPathComponent()
        }

        if destination.replicateFolderStructure,
           destination.mode != .sameAsSource,
           let relativeRoot = context.relativeRootURL {
            let rootPath = relativeRoot.standardizedFileURL.path
            let sourceDirPath = context.sourceURL.deletingLastPathComponent().standardizedFileURL.path
            if sourceDirPath.hasPrefix(rootPath) {
                var rel = String(sourceDirPath.dropFirst(rootPath.count))
                rel = rel.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if !rel.isEmpty {
                    return rootDir.appendingPathComponent(rel, isDirectory: true)
                }
            }
        }
        return rootDir
    }

    public static func applyTemplate(_ template: String, context: OutputNamingContext) -> String {
        let tags = context.tags
        let fallbackTitle = context.cueTrackTitle ?? context.sourceURL.deletingPathExtension().lastPathComponent
        let trackStr: String = {
            if let num = context.cueTrackNumber ?? tags?.trackNumber {
                return String(format: "%02d", num)
            }
            return "00"
        }()

        let replacements: [(String, String)] = [
            ("%artist%", tags?.artist ?? "Unknown Artist"),
            ("%albumartist%", tags?.albumArtist ?? tags?.artist ?? "Unknown Artist"),
            ("%album%", tags?.album ?? "Unknown Album"),
            ("%title%", tags?.title ?? fallbackTitle),
            ("%track%", trackStr),
            ("%genre%", tags?.genre ?? "Unknown"),
            ("%date%", tags?.date ?? ""),
            ("%format%", context.targetExtension.uppercased()),
            ("%samplerate%", context.sampleRate.map { "\($0)" } ?? ""),
            ("%bitdepth%", context.bitDepth.map { "\($0)bit" } ?? ""),
            ("%preset%", context.presetName),
            ("%counter%", String(format: "%03d", context.counter)),
            ("%filename%", context.sourceURL.deletingPathExtension().lastPathComponent)
        ]

        var result = template
        for (token, value) in replacements {
            result = result.replacingOccurrences(of: token, with: sanitizeFilenameComponent(value))
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func sanitizeFilenameComponent(_ raw: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\*?\"<>|\0")
        let parts = raw.components(separatedBy: invalid)
        let joined = parts.joined(separator: "_")
        return joined.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
    }
}
