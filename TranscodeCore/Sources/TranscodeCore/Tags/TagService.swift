import CTagLibBridge
import Foundation

public struct TagWriteOptions: Sendable, Equatable {
    public var id3v2Version: ID3v2Version
    public var writeID3v1: Bool
    public var wavMetadataMode: WAVMetadataMode
    public var replaceArtworks: Bool

    public init(
        id3v2Version: ID3v2Version = .v2_4,
        writeID3v1: Bool = true,
        wavMetadataMode: WAVMetadataMode = .both,
        replaceArtworks: Bool = true
    ) {
        self.id3v2Version = id3v2Version
        self.writeID3v1 = writeID3v1
        self.wavMetadataMode = wavMetadataMode
        self.replaceArtworks = replaceArtworks
    }
}

public enum TagServiceError: LocalizedError, Sendable {
    case readFailed(String)
    case writeFailed(String)
    case stripFailed(String)

    public var errorDescription: String? {
        switch self {
        case .readFailed(let msg): return "Tag read failed: \(msg)"
        case .writeFailed(let msg): return "Tag write failed: \(msg)"
        case .stripFailed(let msg): return "Tag strip failed: \(msg)"
        }
    }
}

public final class TagService: Sendable {
    public init() {}

    public func read(url: URL) throws -> TagRecord {
        var cRec = TSTagRecord()
        var errPtr: UnsafeMutablePointer<CChar>? = nil
        let ok = url.path.withCString { cPath in
            ts_tag_read(cPath, &cRec, &errPtr)
        }
        defer {
            ts_tag_free_record(&cRec)
            if let errPtr { ts_tag_free_string(errPtr) }
        }

        guard ok else {
            let msg = errPtr.map { String(cString: $0) } ?? "Unknown error"
            throw TagServiceError.readFailed(msg)
        }

        var artworks: [ArtworkItem] = []
        if cRec.artworkCount > 0, let ptr = cRec.artworks {
            for i in 0..<cRec.artworkCount {
                let item = ptr[i]
                if let bytes = item.data, item.dataLength > 0 {
                    let data = Data(bytes: bytes, count: item.dataLength)
                    let mime = item.mimeType.map { String(cString: $0) } ?? "image/jpeg"
                    let picType = item.pictureType.map { String(cString: $0) } ?? "Front Cover"
                    let desc = item.description.map { String(cString: $0) } ?? ""
                    artworks.append(ArtworkItem(mimeType: mime, pictureType: picType, description: desc, data: data))
                }
            }
        }

        return TagRecord(
            title: optString(cRec.title),
            artist: optString(cRec.artist),
            album: optString(cRec.album),
            albumArtist: optString(cRec.albumArtist),
            composer: optString(cRec.composer),
            genre: optString(cRec.genre),
            date: optString(cRec.date),
            trackNumber: cRec.trackNumber > 0 ? Int(cRec.trackNumber) : nil,
            trackTotal: cRec.trackTotal > 0 ? Int(cRec.trackTotal) : nil,
            discNumber: cRec.discNumber > 0 ? Int(cRec.discNumber) : nil,
            discTotal: cRec.discTotal > 0 ? Int(cRec.discTotal) : nil,
            comment: optString(cRec.comment),
            lyrics: optString(cRec.lyrics),
            grouping: optString(cRec.grouping),
            bpm: cRec.bpm > 0 ? Int(cRec.bpm) : nil,
            rating: cRec.rating >= 0 ? Int(cRec.rating) : nil,
            isrc: optString(cRec.isrc),
            isCompilation: cRec.isCompilation == -1 ? nil : (cRec.isCompilation == 1),
            copyright: optString(cRec.copyright),
            encoder: optString(cRec.encoder),
            musicBrainzTrackID: optString(cRec.musicBrainzTrackID),
            musicBrainzAlbumID: optString(cRec.musicBrainzAlbumID),
            musicBrainzArtistID: optString(cRec.musicBrainzArtistID),
            musicBrainzReleaseGroupID: optString(cRec.musicBrainzReleaseGroupID),
            replayGainTrackGain: optString(cRec.replayGainTrackGain),
            replayGainTrackPeak: optString(cRec.replayGainTrackPeak),
            replayGainAlbumGain: optString(cRec.replayGainAlbumGain),
            replayGainAlbumPeak: optString(cRec.replayGainAlbumPeak),
            artworks: artworks
        )
    }

    public func write(record: TagRecord, to url: URL, options: TagWriteOptions = TagWriteOptions()) throws {
        var cRec = TSTagRecord()
        cRec.trackNumber = Int32(record.trackNumber ?? 0)
        cRec.trackTotal = Int32(record.trackTotal ?? 0)
        cRec.discNumber = Int32(record.discNumber ?? 0)
        cRec.discTotal = Int32(record.discTotal ?? 0)
        cRec.bpm = Int32(record.bpm ?? 0)
        cRec.rating = Int32(record.rating ?? -1)
        cRec.isCompilation = record.isCompilation.map { $0 ? Int32(1) : Int32(0) } ?? -1

        var allocatedStrings: [UnsafeMutablePointer<CChar>] = []
        var allocatedBytes: [UnsafeMutablePointer<UInt8>] = []
        var cArtworks: [TSArtworkData] = []

        func dup(_ str: String?) -> UnsafeMutablePointer<CChar>? {
            guard let str, !str.isEmpty else { return nil }
            let p = strdup(str)
            if let p { allocatedStrings.append(p) }
            return p
        }

        defer {
            for s in allocatedStrings { free(s) }
            for b in allocatedBytes { b.deallocate() }
        }

        cRec.title = dup(record.title)
        cRec.artist = dup(record.artist)
        cRec.album = dup(record.album)
        cRec.albumArtist = dup(record.albumArtist)
        cRec.composer = dup(record.composer)
        cRec.genre = dup(record.genre)
        cRec.date = dup(record.date)
        cRec.comment = dup(record.comment)
        cRec.lyrics = dup(record.lyrics)
        cRec.grouping = dup(record.grouping)
        cRec.isrc = dup(record.isrc)
        cRec.copyright = dup(record.copyright)
        cRec.encoder = dup(record.encoder)
        cRec.musicBrainzTrackID = dup(record.musicBrainzTrackID)
        cRec.musicBrainzAlbumID = dup(record.musicBrainzAlbumID)
        cRec.musicBrainzArtistID = dup(record.musicBrainzArtistID)
        cRec.musicBrainzReleaseGroupID = dup(record.musicBrainzReleaseGroupID)
        cRec.replayGainTrackGain = dup(record.replayGainTrackGain)
        cRec.replayGainTrackPeak = dup(record.replayGainTrackPeak)
        cRec.replayGainAlbumGain = dup(record.replayGainAlbumGain)
        cRec.replayGainAlbumPeak = dup(record.replayGainAlbumPeak)

        for art in record.artworks where !art.data.isEmpty {
            let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: art.data.count)
            art.data.copyBytes(to: buf, count: art.data.count)
            allocatedBytes.append(buf)
            var cArt = TSArtworkData()
            cArt.mimeType = dup(art.mimeType)
            cArt.pictureType = dup(art.pictureType)
            cArt.description = dup(art.description)
            cArt.data = buf
            cArt.dataLength = art.data.count
            cArtworks.append(cArt)
        }

        var cOpts = TSTagWriteOptions()
        cOpts.id3v2Version = Int32(options.id3v2Version.rawValue)
        cOpts.writeID3v1 = options.writeID3v1
        cOpts.replaceArtworks = options.replaceArtworks
        switch options.wavMetadataMode {
        case .none: cOpts.wavMetadataMode = TS_WAV_META_NONE
        case .riffInfo: cOpts.wavMetadataMode = TS_WAV_META_RIFF_INFO
        case .id3: cOpts.wavMetadataMode = TS_WAV_META_ID3
        case .both: cOpts.wavMetadataMode = TS_WAV_META_BOTH
        }

        var errPtr: UnsafeMutablePointer<CChar>? = nil
        defer { if let errPtr { ts_tag_free_string(errPtr) } }

        let ok: Bool = cArtworks.withUnsafeMutableBufferPointer { artBuf in
            cRec.artworks = artBuf.baseAddress
            cRec.artworkCount = artBuf.count
            return url.path.withCString { cPath in
                ts_tag_write(cPath, &cRec, &cOpts, &errPtr)
            }
        }

        guard ok else {
            let msg = errPtr.map { String(cString: $0) } ?? "Unknown error"
            throw TagServiceError.writeFailed(msg)
        }
    }

    public func stripAll(url: URL) throws {
        var errPtr: UnsafeMutablePointer<CChar>? = nil
        defer { if let errPtr { ts_tag_free_string(errPtr) } }
        let ok = url.path.withCString { cPath in
            ts_tag_strip(cPath, &errPtr)
        }
        guard ok else {
            let msg = errPtr.map { String(cString: $0) } ?? "Unknown error"
            throw TagServiceError.stripFailed(msg)
        }
    }

    private func optString(_ ptr: UnsafeMutablePointer<CChar>?) -> String? {
        guard let ptr else { return nil }
        let s = String(cString: ptr)
        return s.isEmpty ? nil : s
    }
}
