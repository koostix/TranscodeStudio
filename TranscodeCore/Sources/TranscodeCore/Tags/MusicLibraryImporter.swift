import Foundation
import iTunesLibrary

public enum MusicLibraryImporter {
    public static func importTags(for fileURLs: [URL]) throws -> [URL: TagRecord] {
        let library = try ITLibrary(apiVersion: "1.1")
        var byPath: [String: ITLibMediaItem] = [:]
        for item in library.allMediaItems {
            if let loc = item.location {
                byPath[loc.standardizedFileURL.path] = item
            }
        }

        var result: [URL: TagRecord] = [:]
        for url in fileURLs {
            guard let item = byPath[url.standardizedFileURL.path] else { continue }
            var rec = TagRecord()
            rec.title = item.title
            rec.artist = item.artist?.name
            rec.album = item.album.title
            rec.albumArtist = item.album.albumArtist
            rec.composer = item.composer.isEmpty ? nil : item.composer
            rec.genre = item.genre.isEmpty ? nil : item.genre
            if item.year > 0 { rec.date = "\(item.year)" }
            if item.trackNumber > 0 { rec.trackNumber = item.trackNumber }
            if item.album.trackCount > 0 { rec.trackTotal = item.album.trackCount }
            if item.album.discNumber > 0 { rec.discNumber = item.album.discNumber }
            if item.album.discCount > 0 { rec.discTotal = item.album.discCount }
            rec.comment = item.comments
            rec.grouping = item.grouping
            if item.beatsPerMinute > 0 { rec.bpm = item.beatsPerMinute }
            rec.isCompilation = item.album.isCompilation
            if item.rating > 0 { rec.rating = item.rating }
            if let art = item.artwork, let imgData = art.imageData {
                rec.artworks = [ArtworkItem(mimeType: "image/jpeg", pictureType: "Front Cover", data: imgData)]
            }
            result[url] = rec
        }
        return result
    }
}
