import AppIntents
import Foundation
import TranscodeCore

struct ConvertFilesIntent: AppIntent {
    static let title: LocalizedStringResource = "Convert Files with Preset"
    static let description = IntentDescription("Converts audio, video, MIDI, or CUE files using a Transcode Studio preset.")

    @Parameter(title: "Files")
    var files: [IntentFile]

    @Parameter(title: "Preset")
    var preset: PresetEntity

    @Parameter(title: "Output Folder")
    var outputFolder: IntentFile?

    func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
        let allPresets = PresetStore().allPresets()
        let selectedPreset = allPresets.first(where: { $0.id == preset.id }) ?? BuiltInPresets.all[0]

        let inputURLs = files.compactMap(\.fileURL)
        guard !inputURLs.isEmpty else {
            return .result(value: [])
        }

        let expander = InputExpander()
        let jobs = await expander.expand(urls: inputURLs)
        let prober = MediaProber()
        let executor = ConversionExecutor()
        let caps = await CodecCapabilities.probe()

        var destCfg = selectedPreset.destination
        if let outDir = outputFolder?.fileURL {
            destCfg.mode = .customFolder
            destCfg.customFolderURL = outDir
        } else if destCfg.mode == .customFolder && destCfg.customFolderURL == nil {
            destCfg.mode = .sameAsSource
        }

        var outputIntentFiles: [IntentFile] = []
        for (idx, job) in jobs.enumerated() {
            let info: MediaInfo
            if let cached = job.mediaInfo {
                info = cached
            } else {
                (info, _) = try await prober.probe(url: job.sourceURL)
            }
            if info.isDRMProtected { continue }

            let tags = job.cueSegment?.cueTags ?? (try? TagService().read(url: job.sourceURL))
            var pairs: [(OutputTarget, URL)] = []
            for target in selectedPreset.outputs {
                let ctx = OutputNamingContext(
                    sourceURL: job.sourceURL,
                    presetName: selectedPreset.name,
                    targetExtension: target.formatSettings.resolvedExtension,
                    tags: tags,
                    counter: idx + 1,
                    cueTrackNumber: job.cueSegment?.trackNumber,
                    cueTrackTitle: job.cueSegment?.cueTags.title
                )
                let outURL = OutputNamer.resolveOutputURL(
                    destination: destCfg,
                    context: ctx,
                    templateOverride: target.filenameTemplateOverride
                )
                pairs.append((target, outURL))
            }

            let outcome = try await executor.prepareAndExecute(
                sourceURL: job.sourceURL,
                mediaInfo: info,
                selectedStreamIndex: job.selectedStreamIndex,
                cueSegment: job.cueSegment,
                targets: pairs,
                effects: selectedPreset.effects,
                tagConfig: selectedPreset.tags,
                capabilities: caps
            )
            for outURL in outcome.outputURLs {
                outputIntentFiles.append(IntentFile(fileURL: outURL))
            }
        }

        return .result(value: outputIntentFiles)
    }
}
