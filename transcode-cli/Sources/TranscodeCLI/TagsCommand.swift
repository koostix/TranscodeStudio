import ArgumentParser
import Foundation
import TranscodeCore

struct TagsReadEntry: Codable, Sendable {
    let file: String
    let tags: TagRecord
}

struct TagsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "tags",
        abstract: "Read, write, or strip audio metadata tags and cover art.",
        subcommands: [
            ReadTags.self,
            WriteTags.self,
            LookupTags.self
        ]
    )

    struct ReadTags: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "read", abstract: "Read tags from audio files.")

        @Argument(help: "Audio file paths.")
        var paths: [String]

        @Flag(name: .long, help: "Output JSON.")
        var json: Bool = false

        mutating func run() async throws {
            let tagService = TagService()
            var entries: [TagsReadEntry] = []
            var anyFailed = false

            for raw in paths {
                let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
                do {
                    let rec = try tagService.read(url: url)
                    entries.append(TagsReadEntry(file: url.path, tags: rec))
                    if !json {
                        print("=== \(url.lastPathComponent) ===")
                        for field in TagField.allCases {
                            let val = rec.value(for: field)
                            if !val.isEmpty {
                                print("  \(field.displayName): \(val)")
                            }
                        }
                        print("  Artworks: \(rec.artworks.count)")
                    }
                } catch {
                    anyFailed = true
                    fputs("Error reading \(url.lastPathComponent): \(error.localizedDescription)\n", stderr)
                }
            }

            if json {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let data = try encoder.encode(entries)
                if let s = String(data: data, encoding: .utf8) {
                    print(s)
                }
            }

            if anyFailed {
                throw ExitCode(1)
            }
        }
    }

    struct WriteTags: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "write", abstract: "Write tags to audio files.")

        @Argument(help: "Audio file paths.")
        var paths: [String]

        @Option(name: .long) var title: String?
        @Option(name: .long) var artist: String?
        @Option(name: .long) var album: String?
        @Option(name: .long) var albumArtist: String?
        @Option(name: .long) var composer: String?
        @Option(name: .long) var genre: String?
        @Option(name: .long) var date: String?
        @Option(name: .long) var track: Int?
        @Option(name: .long) var disc: Int?
        @Option(name: .long) var comment: String?
        @Option(name: .long) var isrc: String?
        @Option(name: .long, help: "Fill tags from path pattern (e.g. %artist%/%album%/%track% - %title%).")
        var pathPattern: String?
        @Option(name: .long, help: "Embed cover artwork from image file.")
        var artwork: String?
        @Flag(name: .long, help: "Strip all existing tags instead of writing.")
        var strip: Bool = false

        mutating func run() async throws {
            let tagService = TagService()
            var anyFailed = false

            let newArtwork: ArtworkItem? = try artwork.map { imgPath in
                let imgURL = URL(fileURLWithPath: (imgPath as NSString).expandingTildeInPath)
                let data = try Data(contentsOf: imgURL)
                let mime = imgURL.pathExtension.lowercased() == "png" ? "image/png" : "image/jpeg"
                return ArtworkItem(mimeType: mime, pictureType: "Front Cover", data: data)
            }

            for raw in paths {
                let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
                do {
                    if strip {
                        try tagService.stripAll(url: url)
                        print("✓ Stripped tags: \(url.lastPathComponent)")
                        continue
                    }

                    var rec = (try? tagService.read(url: url)) ?? TagRecord()
                    if let pathPattern {
                        let parsed = PatternEngine.parsePathToTags(url: url, pattern: pathPattern)
                        for (field, val) in parsed {
                            rec.setValue(val, for: field)
                        }
                    }
                    if let title { rec.title = title }
                    if let artist { rec.artist = artist }
                    if let album { rec.album = album }
                    if let albumArtist { rec.albumArtist = albumArtist }
                    if let composer { rec.composer = composer }
                    if let genre { rec.genre = genre }
                    if let date { rec.date = date }
                    if let track { rec.trackNumber = track }
                    if let disc { rec.discNumber = disc }
                    if let comment { rec.comment = comment }
                    if let isrc { rec.isrc = isrc }
                    if let newArtwork { rec.artworks = [newArtwork] }

                    try tagService.write(record: rec, to: url)
                    print("✓ Saved tags: \(url.lastPathComponent)")
                } catch {
                    anyFailed = true
                    fputs("✗ \(url.lastPathComponent): \(error.localizedDescription)\n", stderr)
                }
            }

            if anyFailed {
                throw ExitCode(1)
            }
        }
    }

    struct LookupTags: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "lookup",
            abstract: "Look up tags online via AcoustID / MusicBrainz / Cover Art Archive / Discogs."
        )

        @Argument(help: "Audio file paths.")
        var paths: [String]

        @Flag(name: .long, help: "Apply top match directly to the files.")
        var apply: Bool = false

        @Flag(name: .long, help: "Output JSON.")
        var json: Bool = false

        mutating func run() async throws {
            let tagService = TagService()
            let lookupService = OnlineLookupService()
            var anyFailed = false

            struct LookupCLIOutput: Codable {
                let file: String
                let candidates: [LookupMatchCandidate]
            }
            var jsonResults: [LookupCLIOutput] = []

            for raw in paths {
                let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
                do {
                    let existing = (try? tagService.read(url: url)) ?? TagRecord()
                    let cands = try await lookupService.lookup(fileURL: url, existingTags: existing)
                    jsonResults.append(LookupCLIOutput(file: url.path, candidates: cands))

                    if !json {
                        print("=== \(url.lastPathComponent) (\(cands.count) match(es)) ===")
                        for c in cands {
                            print(String(format: "  [%@] %.0f%%: %@ — %@ (%@)", c.source, c.confidence * 100, c.proposedTags.artist ?? "?", c.proposedTags.title ?? "?", c.proposedTags.album ?? "?"))
                        }
                    }

                    if apply, let top = cands.first {
                        var merged = existing
                        for f in TagField.allCases {
                            let val = top.proposedTags.value(for: f)
                            if !val.isEmpty { merged.setValue(val, for: f) }
                        }
                        if !top.proposedTags.artworks.isEmpty {
                            merged.artworks = top.proposedTags.artworks
                        }
                        try tagService.write(record: merged, to: url)
                        if !json {
                            print("  ✓ Applied top match")
                        }
                    }
                } catch {
                    anyFailed = true
                    fputs("✗ \(url.lastPathComponent): \(error.localizedDescription)\n", stderr)
                }
            }

            if json {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let data = try encoder.encode(jsonResults)
                if let s = String(data: data, encoding: .utf8) {
                    print(s)
                }
            }

            if anyFailed {
                throw ExitCode(1)
            }
        }
    }
}
