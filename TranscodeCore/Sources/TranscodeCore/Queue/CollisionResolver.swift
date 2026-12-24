import Foundation

public enum CollisionResolution: Sendable, Equatable {
    case write(URL)
    case skip(reason: String)
    case needsUserPrompt(URL)
}

public enum CollisionResolver {
    public static func resolve(
        proposedURL: URL,
        sourceURL: URL,
        policy: CollisionPolicy,
        fileManager: FileManager = .default
    ) -> CollisionResolution {
        guard fileManager.fileExists(atPath: proposedURL.path) else {
            return .write(proposedURL)
        }

        switch policy {
        case .overwrite:
            return .write(proposedURL)

        case .skip:
            return .skip(reason: "Output already exists: \(proposedURL.lastPathComponent)")

        case .ask:
            return .needsUserPrompt(proposedURL)

        case .autoRename:
            let dir = proposedURL.deletingLastPathComponent()
            let stem = proposedURL.deletingPathExtension().lastPathComponent
            let ext = proposedURL.pathExtension
            var counter = 1
            while true {
                let candidateName = ext.isEmpty ? "\(stem) (\(counter))" : "\(stem) (\(counter)).\(ext)"
                let candidate = dir.appendingPathComponent(candidateName)
                if !fileManager.fileExists(atPath: candidate.path) {
                    return .write(candidate)
                }
                counter += 1
            }

        case .overwriteIfSourceNewer:
            let srcDate = (try? fileManager.attributesOfItem(atPath: sourceURL.path)[.modificationDate] as? Date) ?? .distantPast
            let dstDate = (try? fileManager.attributesOfItem(atPath: proposedURL.path)[.modificationDate] as? Date) ?? .distantFuture
            if srcDate > dstDate {
                return .write(proposedURL)
            } else {
                return .skip(reason: "Existing output is newer than source")
            }
        }
    }
}
