import Foundation

public struct InputExpandOptions: Sendable {
    public var allowedExtensions: Set<String>?
    public var pregapPolicy: CuePregapPolicy
    public var selectedAudioStreamIndices: [Int]?

    public init(
        allowedExtensions: Set<String>? = nil,
        pregapPolicy: CuePregapPolicy = .discard,
        selectedAudioStreamIndices: [Int]? = nil
    ) {
        self.allowedExtensions = allowedExtensions
        self.pregapPolicy = pregapPolicy
        self.selectedAudioStreamIndices = selectedAudioStreamIndices
    }
}

public final class InputExpander: Sendable {
    private let prober: MediaProber

    public init(prober: MediaProber = MediaProber()) {
        self.prober = prober
    }

    public func expand(urls: [URL], options: InputExpandOptions = InputExpandOptions()) async -> [ConversionJob] {
        let rawItems = collectFiles(from: urls, allowedExtensions: options.allowedExtensions)
        var jobs: [ConversionJob] = []

        for (fileURL, rootURL) in rawItems {
            let ext = fileURL.pathExtension.lowercased()
            let size = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? NSNumber)?.int64Value ?? 0

            // 1. Playlists (.m3u / .m3u8 / .pls)
            if ["m3u", "m3u8", "pls"].contains(ext) {
                if let referenced = try? PlaylistParser.parse(playlistURL: fileURL), !referenced.isEmpty {
                    let nested = await expand(urls: referenced, options: options)
                    jobs.append(contentsOf: nested)
                }
                continue
            }

            // 2. Standalone CUE sheets (.cue)
            if ext == "cue" {
                do {
                    let sheet = try await CueParser.parseFile(at: fileURL, pregapPolicy: options.pregapPolicy) { audioURL in
                        let (info, _) = try! await self.prober.probe(url: audioURL)
                        return info.duration
                    }
                    for entry in sheet.tracks {
                        let audioSize = (try? FileManager.default.attributesOfItem(atPath: entry.audioFileURL.path)[.size] as? NSNumber)?.int64Value ?? 0
                        let info = (try? await prober.probe(url: entry.audioFileURL))?.0
                        jobs.append(ConversionJob(
                            sourceURL: entry.audioFileURL,
                            relativeRootURL: rootURL,
                            mediaInfo: info,
                            cueSegment: entry.segment,
                            sourceSizeBytes: audioSize
                        ))
                    }
                } catch {
                    jobs.append(ConversionJob(
                        sourceURL: fileURL,
                        relativeRootURL: rootURL,
                        status: .failed,
                        errorMessage: error.localizedDescription,
                        sourceSizeBytes: size
                    ))
                }
                continue
            }

            // 3. MIDI (.mid / .midi)
            if ["mid", "midi"].contains(ext) {
                jobs.append(ConversionJob(
                    sourceURL: fileURL,
                    relativeRootURL: rootURL,
                    isMidiSource: true,
                    sourceSizeBytes: size
                ))
                continue
            }

            // 4. Regular audio / video / unknown extension
            do {
                let (info, _) = try await prober.probe(url: fileURL)
                if let drm = info.drmReason {
                    jobs.append(ConversionJob(
                        sourceURL: fileURL,
                        relativeRootURL: rootURL,
                        mediaInfo: info,
                        status: .skipped,
                        errorMessage: drm,
                        sourceSizeBytes: size
                    ))
                } else if let embeddedCue = info.embeddedCueSheet, !embeddedCue.isEmpty,
                          let sheet = try? await CueParser.parseEmbedded(
                            cueText: embeddedCue,
                            audioURL: fileURL,
                            pregapPolicy: options.pregapPolicy,
                            totalDuration: info.duration
                          ) {
                    for entry in sheet.tracks {
                        jobs.append(ConversionJob(
                            sourceURL: fileURL,
                            relativeRootURL: rootURL,
                            mediaInfo: info,
                            cueSegment: entry.segment,
                            sourceSizeBytes: size
                        ))
                    }
                } else if info.audioStreams.count > 1 {
                    let expanded = MultiStreamExtractor.expandJobs(
                        sourceURL: fileURL,
                        relativeRootURL: rootURL,
                        mediaInfo: info,
                        selectedStreamIndices: options.selectedAudioStreamIndices,
                        sourceSizeBytes: size
                    )
                    jobs.append(contentsOf: expanded)
                } else {
                    jobs.append(ConversionJob(
                        sourceURL: fileURL,
                        relativeRootURL: rootURL,
                        mediaInfo: info,
                        sourceSizeBytes: size
                    ))
                }
            } catch {
                jobs.append(ConversionJob(
                    sourceURL: fileURL,
                    relativeRootURL: rootURL,
                    sourceSizeBytes: size
                ))
            }
        }

        return jobs
    }

    private func collectFiles(from urls: [URL], allowedExtensions: Set<String>?) -> [(URL, URL?)] {
        let fm = FileManager.default
        var results: [(URL, URL?)] = []
        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
                results.append((url, nil))
                continue
            }
            if isDir.boolValue {
                if let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
                    for case let fileURL as URL in enumerator {
                        guard (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                        if let allowed = allowedExtensions {
                            if !allowed.contains(fileURL.pathExtension.lowercased()) { continue }
                        }
                        results.append((fileURL, url))
                    }
                }
            } else {
                results.append((url, nil))
            }
        }
        return results
    }
}
