import Foundation

public struct TagConfig: Codable, Sendable, Equatable {
    public var transferTags: Bool
    public var copyEmbeddedArtwork: Bool
    public var copySidecarArtwork: Bool
    public var copySidecarLyrics: Bool
    public var fillMissingFromPathPattern: String?
    public var openInTagEditorAfterBatch: Bool

    public init(
        transferTags: Bool = true,
        copyEmbeddedArtwork: Bool = true,
        copySidecarArtwork: Bool = false,
        copySidecarLyrics: Bool = false,
        fillMissingFromPathPattern: String? = nil,
        openInTagEditorAfterBatch: Bool = false
    ) {
        self.transferTags = transferTags
        self.copyEmbeddedArtwork = copyEmbeddedArtwork
        self.copySidecarArtwork = copySidecarArtwork
        self.copySidecarLyrics = copySidecarLyrics
        self.fillMissingFromPathPattern = fillMissingFromPathPattern
        self.openInTagEditorAfterBatch = openInTagEditorAfterBatch
    }
}

public enum DestinationMode: String, Codable, CaseIterable, Sendable {
    case sameAsSource
    case customFolder
    case removableVolume
}

public enum CollisionPolicy: String, Codable, CaseIterable, Sendable {
    case ask
    case skip
    case overwrite
    case autoRename
    case overwriteIfSourceNewer

    public var displayName: String {
        switch self {
        case .ask: return "Ask"
        case .skip: return "Skip existing"
        case .overwrite: return "Overwrite"
        case .autoRename: return "Auto-rename (name (1).ext)"
        case .overwriteIfSourceNewer: return "Overwrite if source is newer"
        }
    }
}

public struct DestinationConfig: Codable, Sendable, Equatable {
    public var mode: DestinationMode
    public var customFolderURL: URL?
    public var replicateFolderStructure: Bool
    public var filenameTemplate: String? // nil = keep original filename
    public var collisionPolicy: CollisionPolicy
    public var moveOriginalsToTrashAfterVerification: Bool
    public var preserveFileDates: Bool
    public var addToMusicPlaylistName: String?

    public init(
        mode: DestinationMode = .customFolder,
        customFolderURL: URL? = nil,
        replicateFolderStructure: Bool = true,
        filenameTemplate: String? = nil,
        collisionPolicy: CollisionPolicy = .autoRename,
        moveOriginalsToTrashAfterVerification: Bool = false,
        preserveFileDates: Bool = true,
        addToMusicPlaylistName: String? = nil
    ) {
        self.mode = mode
        self.customFolderURL = customFolderURL
        self.replicateFolderStructure = replicateFolderStructure
        self.filenameTemplate = filenameTemplate
        self.collisionPolicy = collisionPolicy
        self.moveOriginalsToTrashAfterVerification = moveOriginalsToTrashAfterVerification
        self.preserveFileDates = preserveFileDates
        self.addToMusicPlaylistName = addToMusicPlaylistName
    }
}
