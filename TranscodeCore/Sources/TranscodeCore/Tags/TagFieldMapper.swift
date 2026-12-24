import Foundation

public struct TagMappingEntry: Sendable, Equatable, Identifiable {
    public let field: TagField
    public let id3v2Frame: String
    public let vorbisComment: String
    public let mp4Atom: String
    public let riffInfoChunk: String

    public var id: String { field.rawValue }
}

/// Documented canonical field mapping table across ID3v2, Vorbis/FLAC, MP4/M4A atoms, and WAV RIFF INFO.
public enum TagFieldMapper {
    public static let mappingTable: [TagMappingEntry] = [
        .init(field: .title, id3v2Frame: "TIT2", vorbisComment: "TITLE", mp4Atom: "©nam", riffInfoChunk: "INAM"),
        .init(field: .artist, id3v2Frame: "TPE1", vorbisComment: "ARTIST", mp4Atom: "©ART", riffInfoChunk: "IART"),
        .init(field: .album, id3v2Frame: "TALB", vorbisComment: "ALBUM", mp4Atom: "©alb", riffInfoChunk: "IPRD"),
        .init(field: .albumArtist, id3v2Frame: "TPE2", vorbisComment: "ALBUMARTIST", mp4Atom: "aART", riffInfoChunk: "— (ID3 chunk)"),
        .init(field: .composer, id3v2Frame: "TCOM", vorbisComment: "COMPOSER", mp4Atom: "©wrt", riffInfoChunk: "— (ID3 chunk)"),
        .init(field: .genre, id3v2Frame: "TCON", vorbisComment: "GENRE", mp4Atom: "©gen", riffInfoChunk: "IGNR"),
        .init(field: .date, id3v2Frame: "TDRC / TYER", vorbisComment: "DATE", mp4Atom: "©day", riffInfoChunk: "ICRD"),
        .init(field: .trackNumber, id3v2Frame: "TRCK (n/total)", vorbisComment: "TRACKNUMBER", mp4Atom: "trkn", riffInfoChunk: "ITRK"),
        .init(field: .trackTotal, id3v2Frame: "TRCK (n/total)", vorbisComment: "TRACKTOTAL", mp4Atom: "trkn", riffInfoChunk: "— (ID3 chunk)"),
        .init(field: .discNumber, id3v2Frame: "TPOS (n/total)", vorbisComment: "DISCNUMBER", mp4Atom: "disk", riffInfoChunk: "— (ID3 chunk)"),
        .init(field: .discTotal, id3v2Frame: "TPOS (n/total)", vorbisComment: "DISCTOTAL", mp4Atom: "disk", riffInfoChunk: "— (ID3 chunk)"),
        .init(field: .comment, id3v2Frame: "COMM", vorbisComment: "COMMENT", mp4Atom: "©cmt", riffInfoChunk: "ICMT"),
        .init(field: .lyrics, id3v2Frame: "USLT", vorbisComment: "LYRICS", mp4Atom: "©lyr", riffInfoChunk: "— (ID3 chunk)"),
        .init(field: .grouping, id3v2Frame: "TIT1", vorbisComment: "GROUPING", mp4Atom: "©grp", riffInfoChunk: "— (ID3 chunk)"),
        .init(field: .bpm, id3v2Frame: "TBPM", vorbisComment: "BPM", mp4Atom: "tmpo", riffInfoChunk: "— (ID3 chunk)"),
        .init(field: .rating, id3v2Frame: "POPM", vorbisComment: "RATING", mp4Atom: "----:com.apple.iTunes:RATING", riffInfoChunk: "— (ID3 chunk)"),
        .init(field: .isrc, id3v2Frame: "TSRC", vorbisComment: "ISRC", mp4Atom: "----:com.apple.iTunes:ISRC", riffInfoChunk: "— (ID3 chunk)"),
        .init(field: .isCompilation, id3v2Frame: "TCMP", vorbisComment: "COMPILATION", mp4Atom: "cpil", riffInfoChunk: "— (ID3 chunk)"),
        .init(field: .copyright, id3v2Frame: "TCOP", vorbisComment: "COPYRIGHT", mp4Atom: "cprt", riffInfoChunk: "ICOP"),
        .init(field: .encoder, id3v2Frame: "TENC", vorbisComment: "ENCODEDBY", mp4Atom: "©too", riffInfoChunk: "ISFT"),
        .init(field: .musicBrainzTrackID, id3v2Frame: "UFID / TXXX", vorbisComment: "MUSICBRAINZ_TRACKID", mp4Atom: "----:com.apple.iTunes:MusicBrainz Track Id", riffInfoChunk: "— (ID3 chunk)"),
        .init(field: .musicBrainzAlbumID, id3v2Frame: "TXXX:MusicBrainz Album Id", vorbisComment: "MUSICBRAINZ_ALBUMID", mp4Atom: "----:com.apple.iTunes:MusicBrainz Album Id", riffInfoChunk: "— (ID3 chunk)"),
        .init(field: .musicBrainzArtistID, id3v2Frame: "TXXX:MusicBrainz Artist Id", vorbisComment: "MUSICBRAINZ_ARTISTID", mp4Atom: "----:com.apple.iTunes:MusicBrainz Artist Id", riffInfoChunk: "— (ID3 chunk)"),
        .init(field: .musicBrainzReleaseGroupID, id3v2Frame: "TXXX:MusicBrainz Release Group Id", vorbisComment: "MUSICBRAINZ_RELEASEGROUPID", mp4Atom: "----:com.apple.iTunes:MusicBrainz Release Group Id", riffInfoChunk: "— (ID3 chunk)"),
        .init(field: .replayGainTrackGain, id3v2Frame: "TXXX:REPLAYGAIN_TRACK_GAIN", vorbisComment: "REPLAYGAIN_TRACK_GAIN", mp4Atom: "----:com.apple.iTunes:replaygain_track_gain", riffInfoChunk: "— (ID3 chunk)"),
        .init(field: .replayGainTrackPeak, id3v2Frame: "TXXX:REPLAYGAIN_TRACK_PEAK", vorbisComment: "REPLAYGAIN_TRACK_PEAK", mp4Atom: "----:com.apple.iTunes:replaygain_track_peak", riffInfoChunk: "— (ID3 chunk)"),
        .init(field: .replayGainAlbumGain, id3v2Frame: "TXXX:REPLAYGAIN_ALBUM_GAIN", vorbisComment: "REPLAYGAIN_ALBUM_GAIN", mp4Atom: "----:com.apple.iTunes:replaygain_album_gain", riffInfoChunk: "— (ID3 chunk)"),
        .init(field: .replayGainAlbumPeak, id3v2Frame: "TXXX:REPLAYGAIN_ALBUM_PEAK", vorbisComment: "REPLAYGAIN_ALBUM_PEAK", mp4Atom: "----:com.apple.iTunes:replaygain_album_peak", riffInfoChunk: "— (ID3 chunk)"),
    ]

    public static func entry(for field: TagField) -> TagMappingEntry? {
        mappingTable.first { $0.field == field }
    }
}
