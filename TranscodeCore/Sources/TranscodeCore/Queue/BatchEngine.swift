import Darwin
import Foundation

public struct BatchSummary: Sendable, Equatable {
    public let totalFiles: Int
    public let succeededCount: Int
    public let skippedCount: Int
    public let failedCount: Int
    public let cancelledCount: Int
    public let totalInputBytes: Int64
    public let totalOutputBytes: Int64
    public let elapsedSeconds: Double
    public let failures: [(jobID: UUID, fileName: String, reason: String)]

    public static func == (lhs: BatchSummary, rhs: BatchSummary) -> Bool {
        lhs.totalFiles == rhs.totalFiles &&
        lhs.succeededCount == rhs.succeededCount &&
        lhs.skippedCount == rhs.skippedCount &&
        lhs.failedCount == rhs.failedCount &&
        lhs.cancelledCount == rhs.cancelledCount &&
        lhs.totalInputBytes == rhs.totalInputBytes &&
        lhs.totalOutputBytes == rhs.totalOutputBytes
    }
}

public struct QueueSnapshot: Sendable, Equatable {
    public let jobs: [ConversionJob]
    public let isRunning: Bool
    public let isPaused: Bool
    public let totalInputBytes: Int64
    public let totalOutputBytes: Int64
    public let completedCount: Int
    public let activeCount: Int
    public let remainingCount: Int
    public let overallProgress: Double
    public let estimatedRemainingSeconds: Double?

    public init(
        jobs: [ConversionJob],
        isRunning: Bool,
        isPaused: Bool,
        totalInputBytes: Int64,
        totalOutputBytes: Int64,
        completedCount: Int,
        activeCount: Int,
        remainingCount: Int,
        overallProgress: Double,
        estimatedRemainingSeconds: Double?
    ) {
        self.jobs = jobs
        self.isRunning = isRunning
        self.isPaused = isPaused
        self.totalInputBytes = totalInputBytes
        self.totalOutputBytes = totalOutputBytes
        self.completedCount = completedCount
        self.activeCount = activeCount
        self.remainingCount = remainingCount
        self.overallProgress = overallProgress
        self.estimatedRemainingSeconds = estimatedRemainingSeconds
    }
}

public enum BatchEvent: Sendable {
    case snapshotUpdated(QueueSnapshot)
    case batchCompleted(BatchSummary)
    case collisionPrompt(jobID: UUID, outputURL: URL)
}

public actor BatchEngine {
    public static func performanceCoreCount() -> Int {
        var count: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.perflevel0.physicalcpu", &count, &size, nil, 0) == 0, count > 0 {
            return Int(count)
        }
        return max(1, ProcessInfo.processInfo.activeProcessorCount)
    }

    private let prober: MediaProber
    private let planner: PipelinePlanner
    private let runner: ProcessRunner
    private let executor: ConversionExecutor
    private let logger: JobLogger
    private let persistence: QueuePersistence
    private let tagService: TagService

    private var jobs: [ConversionJob] = []
    private var activePreset: Preset
    private var maxConcurrency: Int
    private var verifyOutputs: Bool = true
    private var isRunning: Bool = false
    private var isPaused: Bool = false
    private var batchStartDate: Date?
    private var runningTaskTokens: [UUID: UUID] = [:] // jobID -> processToken
    private var activeJobIDs: Set<UUID> = []
    private var workerLoopTask: Task<Void, Never>?
    private var cachedCapabilities: CodecCapabilities?
    private var albumSummary: AlbumLoudnessSummary?
    private var continuations: [UUID: AsyncStream<BatchEvent>.Continuation] = [:]

    public init(
        initialPreset: Preset = Preset(
            name: "MP3 V0 (Automatic)",
            isBuiltIn: true,
            outputs: [OutputTarget(formatSettings: FormatSettings(format: .mp3, automaticMode: true))]
        ),
        maxConcurrency: Int = BatchEngine.performanceCoreCount(),
        toolLocator: ToolLocator = .shared,
        persistence: QueuePersistence = QueuePersistence(),
        logger: JobLogger = JobLogger()
    ) {
        self.activePreset = initialPreset
        self.maxConcurrency = max(1, maxConcurrency)
        let runner = ProcessRunner()
        self.runner = runner
        self.prober = MediaProber(toolLocator: toolLocator, runner: runner)
        self.planner = PipelinePlanner()
        let tagSvc = TagService()
        self.tagService = tagSvc
        self.executor = ConversionExecutor(toolLocator: toolLocator, runner: runner, tagService: tagSvc)
        self.logger = logger
        self.persistence = persistence
    }

    public func events() -> AsyncStream<BatchEvent> {
        let id = UUID()
        return AsyncStream { continuation in
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeContinuation(id: id) }
            }
            self.continuations[id] = continuation
            continuation.yield(.snapshotUpdated(self.makeSnapshot()))
        }
    }

    private func removeContinuation(id: UUID) {
        continuations.removeValue(forKey: id)
    }

    public func setPreset(_ preset: Preset) {
        self.activePreset = preset
        persistStateIfNeeded()
    }

    public func currentPreset() -> Preset {
        activePreset
    }

    public func setConcurrency(_ count: Int) {
        maxConcurrency = max(1, count)
    }

    public func setVerifyOutputs(_ enabled: Bool) {
        verifyOutputs = enabled
    }

    public func enqueue(urls: [(url: URL, relativeRoot: URL?)], options: InputExpandOptions = InputExpandOptions()) async {
        let expander = InputExpander(prober: prober)
        var expanded = await expander.expand(urls: urls.map(\.url), options: options)
        // Preserve caller-supplied relativeRoot when provided
        let rootByURL = Dictionary(uniqueKeysWithValues: urls.compactMap { entry in
            entry.relativeRoot.map { (entry.url.standardizedFileURL, $0) }
        })
        for idx in expanded.indices {
            if expanded[idx].relativeRootURL == nil, let r = rootByURL[expanded[idx].sourceURL.standardizedFileURL] {
                let old = expanded[idx]
                expanded[idx] = ConversionJob(
                    id: old.id,
                    sourceURL: old.sourceURL,
                    relativeRootURL: r,
                    mediaInfo: old.mediaInfo,
                    selectedStreamIndex: old.selectedStreamIndex,
                    cueSegment: old.cueSegment,
                    isMidiSource: old.isMidiSource,
                    status: old.status,
                    progress: old.progress,
                    errorMessage: old.errorMessage,
                    sourceSizeBytes: old.sourceSizeBytes
                )
            }
        }
        jobs.append(contentsOf: expanded)
        emitSnapshot()
        persistStateIfNeeded()
        if isRunning && !isPaused {
            scheduleWorkers()
        }
    }

    public func setSelectedStream(jobID: UUID, streamIndex: Int) {
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }),
              jobs[idx].status == .queued else { return }
        jobs[idx].selectedStreamIndex = streamIndex
        emitSnapshot()
    }

    public func enqueueJobs(_ newJobs: [ConversionJob]) {
        jobs.append(contentsOf: newJobs)
        emitSnapshot()
        persistStateIfNeeded()
        if isRunning && !isPaused {
            scheduleWorkers()
        }
    }

    public func restoreJobs(_ restored: [ConversionJob], preset: Preset) {
        self.activePreset = preset
        self.jobs = restored
        emitSnapshot()
    }

    public func start() async {
        if cachedCapabilities == nil {
            cachedCapabilities = await CodecCapabilities.probe()
        }
        if !isRunning {
            isRunning = true
            isPaused = false
            batchStartDate = Date()
            if activePreset.effects.normalizationMode == .albumLoudness ||
                activePreset.effects.normalizationMode == .replayGainTagOnly {
                let queuedURLs = jobs.filter { $0.status == .queued }.map(\.sourceURL)
                let analyzer = AlbumLoudnessAnalyzer(prober: prober)
                albumSummary = try? await analyzer.analyzeAlbum(
                    urls: queuedURLs,
                    targetLUFS: activePreset.effects.lufsTarget,
                    truePeakCeilingDBTP: activePreset.effects.truePeakCeilingDBTP,
                    allowClippingWithoutLimiter: activePreset.effects.limiterEnabled
                )
            } else {
                albumSummary = nil
            }
        } else if isPaused {
            await resumeAll()
            return
        }
        emitSnapshot()
        scheduleWorkers()
    }

    public func pauseAll() async {
        isPaused = true
        for (_, token) in runningTaskTokens {
            await runner.pause(token: token)
        }
        for idx in jobs.indices where jobs[idx].status == .converting || jobs[idx].status == .analyzing {
            jobs[idx].status = .paused
        }
        emitSnapshot()
    }

    public func resumeAll() async {
        isPaused = false
        for (_, token) in runningTaskTokens {
            await runner.resume(token: token)
        }
        for idx in jobs.indices where jobs[idx].status == .paused {
            jobs[idx].status = runningTaskTokens[jobs[idx].id] != nil ? .converting : .queued
        }
        emitSnapshot()
        scheduleWorkers()
    }

    public func pauseJob(id: UUID) async {
        if let token = runningTaskTokens[id] {
            await runner.pause(token: token)
        }
        if let idx = jobs.firstIndex(where: { $0.id == id }) {
            jobs[idx].status = .paused
            emitSnapshot()
        }
    }

    public func resumeJob(id: UUID) async {
        if let token = runningTaskTokens[id] {
            await runner.resume(token: token)
            if let idx = jobs.firstIndex(where: { $0.id == id }) {
                jobs[idx].status = .converting
                emitSnapshot()
            }
        } else if let idx = jobs.firstIndex(where: { $0.id == id }), jobs[idx].status == .paused {
            jobs[idx].status = .queued
            emitSnapshot()
            if isRunning && !isPaused { scheduleWorkers() }
        }
    }

    public func cancelJob(id: UUID) async {
        if let token = runningTaskTokens[id] {
            await runner.cancel(token: token)
        }
        if let idx = jobs.firstIndex(where: { $0.id == id }) {
            jobs[idx].status = .cancelled
            jobs[idx].finishedAt = Date()
            emitSnapshot()
        }
    }

    public func cancelAll() async {
        isRunning = false
        isPaused = false
        for (_, token) in runningTaskTokens {
            await runner.cancel(token: token)
        }
        for idx in jobs.indices {
            if jobs[idx].status == .queued || jobs[idx].status == .paused || jobs[idx].status == .analyzing || jobs[idx].status == .converting {
                jobs[idx].status = .cancelled
                jobs[idx].finishedAt = Date()
            }
        }
        emitSnapshot()
        persistStateIfNeeded()
    }

    public func retryFailed() async {
        for idx in jobs.indices where jobs[idx].status == .failed || jobs[idx].status == .cancelled {
            jobs[idx].status = .queued
            jobs[idx].progress = 0
            jobs[idx].errorMessage = nil
            jobs[idx].startedAt = nil
            jobs[idx].finishedAt = nil
        }
        emitSnapshot()
        await start()
    }

    public func clearCompleted() {
        jobs.removeAll { job in
            job.status == .done || job.status == .skipped || job.status == .cancelled
        }
        emitSnapshot()
        persistStateIfNeeded()
    }

    public func removeJob(id: UUID) async {
        await cancelJob(id: id)
        jobs.removeAll { $0.id == id }
        emitSnapshot()
        persistStateIfNeeded()
    }

    public func moveQueuedJobs(fromOffsets: IndexSet, toOffset: Int) {
        var reordered = jobs
        let items = fromOffsets.map { reordered[$0] }
        // Only move items that are currently queued
        guard items.allSatisfy({ $0.status == .queued }) else { return }
        for idx in fromOffsets.sorted(by: >) {
            reordered.remove(at: idx)
        }
        let target = min(toOffset, reordered.count)
        reordered.insert(contentsOf: items, at: target)
        jobs = reordered
        emitSnapshot()
        persistStateIfNeeded()
    }

    public func snapshot() -> QueueSnapshot {
        makeSnapshot()
    }

    private func probeJob(jobID: UUID) async {
        guard let idx = jobs.firstIndex(where: { $0.id == jobID }), jobs[idx].mediaInfo == nil else { return }
        let url = jobs[idx].sourceURL
        do {
            let (info, _) = try await prober.probe(url: url)
            if let currentIdx = jobs.firstIndex(where: { $0.id == jobID }) {
                jobs[currentIdx].mediaInfo = info
                if let drm = info.drmReason {
                    jobs[currentIdx].status = .skipped
                    jobs[currentIdx].errorMessage = drm
                }
                emitSnapshot()
            }
        } catch {
            // Keep queued; conversion step will record the exact probe error when executed.
        }
    }

    private func scheduleWorkers() {
        guard isRunning, !isPaused else { return }

        while activeJobIDs.count < maxConcurrency {
            guard let nextIdx = jobs.firstIndex(where: { $0.status == .queued }) else {
                break
            }
            let jobID = jobs[nextIdx].id
            jobs[nextIdx].status = .analyzing
            jobs[nextIdx].startedAt = Date()
            activeJobIDs.insert(jobID)
            let presetSnapshot = activePreset
            let counter = nextIdx + 1

            Task {
                await self.runSingleJob(jobID: jobID, preset: presetSnapshot, counter: counter)
            }
        }

        if activeJobIDs.isEmpty && !jobs.contains(where: { $0.status == .queued || $0.status == .paused }) {
            finishBatch()
        } else {
            emitSnapshot()
        }
    }

    private func runSingleJob(jobID: UUID, preset: Preset, counter: Int) async {
        defer {
            activeJobIDs.remove(jobID)
            runningTaskTokens.removeValue(forKey: jobID)
            persistStateIfNeeded()
            scheduleWorkers()
        }

        guard let jobIdx = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        let job = jobs[jobIdx]
        let token = UUID()
        runningTaskTokens[jobID] = token

        do {
            var effectiveInputURL = job.sourceURL
            var tempMidiWAV: URL? = nil
            defer {
                if let tempMidiWAV {
                    try? FileManager.default.removeItem(at: tempMidiWAV)
                }
            }

            let info: MediaInfo
            if job.isMidiSource {
                let renderedWAV = FileManager.default.temporaryDirectory.appendingPathComponent("ts_midi_\(UUID().uuidString).wav")
                let midiRenderer = MidiRenderer(runner: runner)
                let targetSR: Int = {
                    if case .hz(let sr) = preset.primaryFormat.sampleRate { return sr }
                    return 44100
                }()
                try await midiRenderer.renderToWAV(midiURL: job.sourceURL, outputWAVURL: renderedWAV, sampleRate: targetSR, token: token)
                tempMidiWAV = renderedWAV
                effectiveInputURL = renderedWAV
                let (probed, _) = try await prober.probe(url: renderedWAV)
                info = probed
                if let i = jobs.firstIndex(where: { $0.id == jobID }) {
                    jobs[i].mediaInfo = probed
                }
            } else if let cached = job.mediaInfo {
                info = cached
            } else {
                let (probed, _) = try await prober.probe(url: job.sourceURL)
                info = probed
                if let i = jobs.firstIndex(where: { $0.id == jobID }) {
                    jobs[i].mediaInfo = probed
                }
            }

            if let drm = info.drmReason {
                if let i = jobs.firstIndex(where: { $0.id == jobID }) {
                    jobs[i].status = .skipped
                    jobs[i].errorMessage = drm
                    jobs[i].finishedAt = Date()
                    emitSnapshot()
                }
                return
            }

            let sourceTags = job.cueSegment?.cueTags ?? (try? tagService.read(url: job.sourceURL))
            let streamSuffix: String? = {
                if info.audioStreams.count > 1, let sel = job.selectedStreamIndex,
                   let stream = info.audioStreams.first(where: { $0.index == sel }) {
                    let lang = stream.language ?? "und"
                    return "_track\(sel)_\(lang)"
                }
                return nil
            }()

            var targetPairs: [(OutputTarget, URL)] = []
            for target in preset.outputs {
                let ctx = OutputNamingContext(
                    sourceURL: job.sourceURL,
                    relativeRootURL: job.relativeRootURL,
                    presetName: preset.name,
                    targetExtension: target.formatSettings.resolvedExtension,
                    sampleRate: info.primaryAudioStream?.sampleRate,
                    bitDepth: info.primaryAudioStream?.bitDepth,
                    tags: sourceTags,
                    counter: counter,
                    cueTrackNumber: job.cueSegment?.trackNumber,
                    cueTrackTitle: job.cueSegment?.cueTags.title,
                    streamIndexSuffix: streamSuffix
                )
                let proposedURL = OutputNamer.resolveOutputURL(
                    destination: preset.destination,
                    context: ctx,
                    templateOverride: target.filenameTemplateOverride
                )

                let resolution = CollisionResolver.resolve(
                    proposedURL: proposedURL,
                    sourceURL: job.sourceURL,
                    policy: preset.destination.collisionPolicy
                )

                switch resolution {
                case .write(let resolvedURL):
                    targetPairs.append((target, resolvedURL))
                case .skip(let reason):
                    if let i = jobs.firstIndex(where: { $0.id == jobID }) {
                        jobs[i].status = .skipped
                        jobs[i].errorMessage = reason
                        jobs[i].finishedAt = Date()
                        emitSnapshot()
                    }
                    return
                case .needsUserPrompt(let existingURL):
                    // For batch safety when non-interactive, auto-rename or notify; surface prompt event and auto-rename fallback
                    for (_, cont) in continuations {
                        cont.yield(.collisionPrompt(jobID: jobID, outputURL: existingURL))
                    }
                    if case .write(let autoURL) = CollisionResolver.resolve(proposedURL: existingURL, sourceURL: job.sourceURL, policy: .autoRename) {
                        targetPairs.append((target, autoURL))
                    }
                }
            }

            if let i = jobs.firstIndex(where: { $0.id == jobID }) {
                jobs[i].status = .converting
                emitSnapshot()
            }

            let caps = cachedCapabilities ?? CodecCapabilities(availableEncoders: ["libmp3lame", "flac", "libopus", "vorbis"], hasSoxr: false)
            let outcome = try await executor.prepareAndExecute(
                sourceURL: effectiveInputURL,
                mediaInfo: info,
                selectedStreamIndex: job.selectedStreamIndex,
                cueSegment: job.cueSegment,
                targets: targetPairs,
                effects: preset.effects,
                tagConfig: preset.tags,
                albumSummary: albumSummary,
                capabilities: caps,
                verifyOutputs: verifyOutputs,
                processToken: token
            ) { progress in
                await self.updateJobProgress(jobID: jobID, progress: progress)
            }

            // Preserve creation/modification dates if enabled
            if preset.destination.preserveFileDates,
               let srcAttrs = try? FileManager.default.attributesOfItem(atPath: job.sourceURL.path) {
                var dateAttrs: [FileAttributeKey: Any] = [:]
                if let cdate = srcAttrs[.creationDate] { dateAttrs[.creationDate] = cdate }
                if let mdate = srcAttrs[.modificationDate] { dateAttrs[.modificationDate] = mdate }
                if !dateAttrs.isEmpty {
                    for outURL in outcome.outputURLs {
                        try? FileManager.default.setAttributes(dateAttrs, ofItemAtPath: outURL.path)
                    }
                }
            }

            // Move original to Trash ONLY if explicitly enabled AND verification passed
            if preset.destination.moveOriginalsToTrashAfterVerification && verifyOutputs && !outcome.outputURLs.isEmpty {
                try? FileManager.default.trashItem(at: job.sourceURL, resultingItemURL: nil)
            }

            let logURL = logger.writeLog(jobID: jobID, sourceName: job.sourceURL.lastPathComponent, content: outcome.logText)

            if let i = jobs.firstIndex(where: { $0.id == jobID }) {
                jobs[i].status = .done
                jobs[i].progress = 1.0
                jobs[i].outputURLs = outcome.outputURLs
                jobs[i].outputBytes = outcome.outputBytes
                jobs[i].wasPassThrough = outcome.wasPassThrough
                jobs[i].wasLosslessMP3Gain = outcome.wasLosslessMP3Gain
                jobs[i].loudnessMeasured = outcome.loudnessMeasured
                jobs[i].generatedCommands = outcome.commands
                jobs[i].warnings = outcome.warnings
                jobs[i].logFileURL = logURL
                jobs[i].finishedAt = Date()
                emitSnapshot()
            }
        } catch ProcessRunnerError.cancelled {
            if let i = jobs.firstIndex(where: { $0.id == jobID }) {
                jobs[i].status = .cancelled
                jobs[i].finishedAt = Date()
                emitSnapshot()
            }
        } catch {
            let logURL = logger.writeLog(jobID: jobID, sourceName: job.sourceURL.lastPathComponent, content: "ERROR: \(error.localizedDescription)")
            if let i = jobs.firstIndex(where: { $0.id == jobID }) {
                jobs[i].status = .failed
                jobs[i].errorMessage = error.localizedDescription
                jobs[i].logFileURL = logURL
                jobs[i].finishedAt = Date()
                emitSnapshot()
            }
        }
    }

    private func updateJobProgress(jobID: UUID, progress: Double) {
        guard let i = jobs.firstIndex(where: { $0.id == jobID }) else { return }
        if jobs[i].status == .converting {
            jobs[i].progress = progress
            emitSnapshot()
        }
    }

    private func finishBatch() {
        isRunning = false
        isPaused = false
        let elapsed = batchStartDate.map { Date().timeIntervalSince($0) } ?? 0
        let succeeded = jobs.filter { $0.status == .done }.count
        let skipped = jobs.filter { $0.status == .skipped }.count
        let failedJobs = jobs.filter { $0.status == .failed }
        let cancelled = jobs.filter { $0.status == .cancelled }.count
        let inBytes = jobs.reduce(Int64(0)) { $0 + $1.sourceSizeBytes }
        let outBytes = jobs.reduce(Int64(0)) { $0 + $1.outputBytes }

        let summary = BatchSummary(
            totalFiles: jobs.count,
            succeededCount: succeeded,
            skippedCount: skipped,
            failedCount: failedJobs.count,
            cancelledCount: cancelled,
            totalInputBytes: inBytes,
            totalOutputBytes: outBytes,
            elapsedSeconds: elapsed,
            failures: failedJobs.map { ($0.id, $0.sourceURL.lastPathComponent, $0.errorMessage ?? "Unknown error") }
        )

        let historyEntry = BatchHistoryEntry(
            presetName: activePreset.name,
            totalFiles: summary.totalFiles,
            succeededCount: summary.succeededCount,
            skippedCount: summary.skippedCount,
            failedCount: summary.failedCount,
            inputBytes: summary.totalInputBytes,
            outputBytes: summary.totalOutputBytes,
            elapsedSeconds: summary.elapsedSeconds,
            outputFolderURL: activePreset.destination.customFolderURL
        )
        try? persistence.appendHistory(historyEntry)
        persistence.clearQueueState()

        emitSnapshot()
        for (_, cont) in continuations {
            cont.yield(.batchCompleted(summary))
        }
    }

    private func persistStateIfNeeded() {
        let state = PersistedQueueState(preset: activePreset, jobs: jobs)
        if state.hasUnfinishedJobs {
            try? persistence.saveQueueState(state)
        } else {
            persistence.clearQueueState()
        }
    }

    private func makeSnapshot() -> QueueSnapshot {
        let inBytes = jobs.reduce(Int64(0)) { $0 + $1.sourceSizeBytes }
        let outBytes = jobs.reduce(Int64(0)) { $0 + $1.outputBytes }
        let completed = jobs.filter { $0.status == .done || $0.status == .skipped || $0.status == .failed || $0.status == .cancelled }.count
        let remaining = jobs.filter { $0.status == .queued || $0.status == .analyzing || $0.status == .converting || $0.status == .verifying || $0.status == .paused }.count

        let overall: Double
        if jobs.isEmpty {
            overall = 0
        } else {
            let sum = jobs.reduce(0.0) { acc, j in
                switch j.status {
                case .done, .skipped, .failed, .cancelled: return acc + 1.0
                default: return acc + j.progress
                }
            }
            overall = sum / Double(jobs.count)
        }

        let eta: Double? = {
            guard isRunning, let start = batchStartDate, overall > 0.02, overall < 1.0 else { return nil }
            let elapsed = Date().timeIntervalSince(start)
            return elapsed * (1.0 - overall) / overall
        }()

        return QueueSnapshot(
            jobs: jobs,
            isRunning: isRunning,
            isPaused: isPaused,
            totalInputBytes: inBytes,
            totalOutputBytes: outBytes,
            completedCount: completed,
            activeCount: activeJobIDs.count,
            remainingCount: remaining,
            overallProgress: overall,
            estimatedRemainingSeconds: eta
        )
    }

    private func emitSnapshot() {
        let snap = makeSnapshot()
        for (_, cont) in continuations {
            cont.yield(.snapshotUpdated(snap))
        }
    }
}
