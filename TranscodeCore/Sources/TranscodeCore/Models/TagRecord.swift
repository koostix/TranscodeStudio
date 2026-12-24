import Foundation

public struct ArtworkItem: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: UUID
    public var mimeType: String
    public var pictureType: String
    public var description: String
    public var data: Data

    public init(
        id: UUID = UUID(),
        mimeType: String = "image/jpeg",
        pictureType: String = "Front Cover",
        description: String = "",
        data: Data
    ) {
        self.id = id
        self.mimeType = mimeType
        self.pictureType = pictureType
        self.description = description
        self.data = data
    }
}

public enum TagField: String, CaseIterable, Codable, Sendable, Identifiable {
    case title
    case artist
    case album
    case albumArtist
    case composer
    case genre
    case date
    case trackNumber
    case trackTotal
    case discNumber
    case discTotal
    case comment
    case lyrics
    case grouping
    case bpm
    case rating
    case isrc
    case isCompilation
    case copyright
    case encoder
    case musicBrainzTrackID
    case musicBrainzAlbumID
    case musicBrainzArtistID
    case musicBrainzReleaseGroupID
    case replayGainTrackGain
    case replayGainTrackPeak
    case replayGainAlbumGain
    case replayGainAlbumPeak

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .title: return "Title"
        case .artist: return "Artist"
        case .album: return "Album"
        case .albumArtist: return "Album Artist"
        case .composer: return "Composer"
        case .genre: return "Genre"
        case .date: return "Year / Date"
        case .trackNumber: return "Track #"
        case .trackTotal: return "Track Total"
        case .discNumber: return "Disc #"
        case .discTotal: return "Disc Total"
        case .comment: return "Comment"
        case .lyrics: return "Lyrics"
        case .grouping: return "Grouping"
        case .bpm: return "BPM"
        case .rating: return "Rating"
        case .isrc: return "ISRC"
        case .isCompilation: return "Compilation"
        case .copyright: return "Copyright"
        case .encoder: return "Encoder"
        case .musicBrainzTrackID: return "MB Track ID"
        case .musicBrainzAlbumID: return "MB Album ID"
        case .musicBrainzArtistID: return "MB Artist ID"
        case .musicBrainzReleaseGroupID: return "MB Release Group ID"
        case .replayGainTrackGain: return "RG Track Gain"
        case .replayGainTrackPeak: return "RG Track Peak"
        case .replayGainAlbumGain: return "RG Album Gain"
        case .replayGainAlbumPeak: return "RG Album Peak"
        }
    }
}

public struct TagRecord: Codable, Sendable, Equatable {
    public var title: String?
    public var artist: String?
    public var album: String?
    public var albumArtist: String?
    public var composer: String?
    public var genre: String?
    public var date: String?
    public var trackNumber: Int?
    public var trackTotal: Int?
    public var discNumber: Int?
    public var discTotal: Int?
    public var comment: String?
    public var lyrics: String?
    public var grouping: String?
    public var bpm: Int?
    public var rating: Int?
    public var isrc: String?
    public var isCompilation: Bool?
    public var copyright: String?
    public var encoder: String?
    public var musicBrainzTrackID: String?
    public var musicBrainzAlbumID: String?
    public var musicBrainzArtistID: String?
    public var musicBrainzReleaseGroupID: String?
    public var replayGainTrackGain: String?
    public var replayGainTrackPeak: String?
    public var replayGainAlbumGain: String?
    public var replayGainAlbumPeak: String?
    public var artworks: [ArtworkItem]

    public init(
        title: String? = nil,
        artist: String? = nil,
        album: String? = nil,
        albumArtist: String? = nil,
        composer: String? = nil,
        genre: String? = nil,
        date: String? = nil,
        trackNumber: Int? = nil,
        trackTotal: Int? = nil,
        discNumber: Int? = nil,
        discTotal: Int? = nil,
        comment: String? = nil,
        lyrics: String? = nil,
        grouping: String? = nil,
        bpm: Int? = nil,
        rating: Int? = nil,
        isrc: String? = nil,
        isCompilation: Bool? = nil,
        copyright: String? = nil,
        encoder: String? = nil,
        musicBrainzTrackID: String? = nil,
        musicBrainzAlbumID: String? = nil,
        musicBrainzArtistID: String? = nil,
        musicBrainzReleaseGroupID: String? = nil,
        replayGainTrackGain: String? = nil,
        replayGainTrackPeak: String? = nil,
        replayGainAlbumGain: String? = nil,
        replayGainAlbumPeak: String? = nil,
        artworks: [ArtworkItem] = []
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.albumArtist = albumArtist
        self.composer = composer
        self.genre = genre
        self.date = date
        self.trackNumber = trackNumber
        self.trackTotal = trackTotal
        self.discNumber = discNumber
        self.discTotal = discTotal
        self.comment = comment
        self.lyrics = lyrics
        self.grouping = grouping
        self.bpm = bpm
        self.rating = rating
        self.isrc = isrc
        self.isCompilation = isCompilation
        self.copyright = copyright
        self.encoder = encoder
        self.musicBrainzTrackID = musicBrainzTrackID
        self.musicBrainzAlbumID = musicBrainzAlbumID
        self.musicBrainzArtistID = musicBrainzArtistID
        self.musicBrainzReleaseGroupID = musicBrainzReleaseGroupID
        self.replayGainTrackGain = replayGainTrackGain
        self.replayGainTrackPeak = replayGainTrackPeak
        self.replayGainAlbumGain = replayGainAlbumGain
        self.replayGainAlbumPeak = replayGainAlbumPeak
        self.artworks = artworks
    }

    public func value(for field: TagField) -> String {
        switch field {
        case .title: return title ?? ""
        case .artist: return artist ?? ""
        case .album: return album ?? ""
        case .albumArtist: return albumArtist ?? ""
        case .composer: return composer ?? ""
        case .genre: return genre ?? ""
        case .date: return date ?? ""
        case .trackNumber: return trackNumber.map(String.init) ?? ""
        case .trackTotal: return trackTotal.map(String.init) ?? ""
        case .discNumber: return discNumber.map(String.init) ?? ""
        case .discTotal: return discTotal.map(String.init) ?? ""
        case .comment: return comment ?? ""
        case .lyrics: return lyrics ?? ""
        case .grouping: return grouping ?? ""
        case .bpm: return bpm.map(String.init) ?? ""
        case .rating: return rating.map(String.init) ?? ""
        case .isrc: return isrc ?? ""
        case .isCompilation: return isCompilation == true ? "1" : (isCompilation == false ? "0" : "")
        case .copyright: return copyright ?? ""
        case .encoder: return encoder ?? ""
        case .musicBrainzTrackID: return musicBrainzTrackID ?? ""
        case .musicBrainzAlbumID: return musicBrainzAlbumID ?? ""
        case .musicBrainzArtistID: return musicBrainzArtistID ?? ""
        case .musicBrainzReleaseGroupID: return musicBrainzReleaseGroupID ?? ""
        case .replayGainTrackGain: return replayGainTrackGain ?? ""
        case .replayGainTrackPeak: return replayGainTrackPeak ?? ""
        case .replayGainAlbumGain: return replayGainAlbumGain ?? ""
        case .replayGainAlbumPeak: return replayGainAlbumPeak ?? ""
        }
    }

    public mutating func setValue(_ raw: String, for field: TagField) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let opt: String? = trimmed.isEmpty ? nil : raw
        switch field {
        case .title: title = opt
        case .artist: artist = opt
        case .album: album = opt
        case .albumArtist: albumArtist = opt
        case .composer: composer = opt
        case .genre: genre = opt
        case .date: date = opt
        case .trackNumber: trackNumber = Int(trimmed)
        case .trackTotal: trackTotal = Int(trimmed)
        case .discNumber: discNumber = Int(trimmed)
        case .discTotal: discTotal = Int(trimmed)
        case .comment: comment = opt
        case .lyrics: lyrics = opt
        case .grouping: grouping = opt
        case .bpm: bpm = Int(trimmed)
        case .rating: rating = Int(trimmed)
        case .isrc: isrc = opt
        case .isCompilation:
            if trimmed.isEmpty { isCompilation = nil }
            else { isCompilation = (trimmed == "1" || trimmed.lowercased() == "true" || trimmed.lowercased() == "yes") }
        case .copyright: copyright = opt
        case .encoder: encoder = opt
        case .musicBrainzTrackID: musicBrainzTrackID = opt
        case .musicBrainzAlbumID: musicBrainzAlbumID = opt
        case .musicBrainzArtistID: musicBrainzArtistID = opt
        case .musicBrainzReleaseGroupID: musicBrainzReleaseGroupID = opt
        case .replayGainTrackGain: replayGainTrackGain = opt
        case .replayGainTrackPeak: replayGainTrackPeak = opt
        case .replayGainAlbumGain: replayGainAlbumGain = opt
        case .replayGainAlbumPeak: replayGainAlbumPeak = opt
        }
    }
}
