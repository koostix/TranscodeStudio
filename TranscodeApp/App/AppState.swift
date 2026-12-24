import AppKit
import Foundation
import Observation
import TranscodeCore
import UserNotifications

public enum SidebarSection: String, CaseIterable, Identifiable, Hashable {
    case queue = "Queue"
    case tagEditor = "Tag Editor"
    case presets = "Presets"
    case watchFolders = "Watch Folders"
    case history = "History"

    public var id: SidebarSection { self }

    public var systemImage: String {
        switch self {
        case .queue: return "list.bullet.rectangle"
        case .tagEditor: return "tablecells"
        case .presets: return "slider.horizontal.3"
        case .watchFolders: return "folder.badge.gearshape"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

@MainActor
@Observable
public final class AppState {
    public var selectedSection: SidebarSection = .queue
    public var showInspector: Bool = true
    public var presets: [Preset] = []
    public var activePreset: Preset {
        didSet {
            Task { await batchEngine.setPreset(activePreset) }
        }
    }

    public var snapshot: QueueSnapshot = QueueSnapshot(
        jobs: [],
        isRunning: false,
        isPaused: false,
        totalInputBytes: 0,
        totalOutputBytes: 0,
        completedCount: 0,
        activeCount: 0,
        remainingCount: 0,
        overallProgress: 0,
        estimatedRemainingSeconds: nil
    )

    public var selectedJobIDs: Set<UUID> = []
    public var inspectedJob: ConversionJob?
    public var lastBatchSummary: BatchSummary?
    public var showBatchSummary: Bool = false
    public var pendingResumeState: PersistedQueueState?
    public var showResumePrompt: Bool = false

    public var historyEntries: [BatchHistoryEntry] = []
    public var toolReport: ToolReport?

    // Settings
    public var concurrencyCount: Int {
        didSet {
            UserDefaults.standard.set(concurrencyCount, forKey: "concurrencyCount")
            Task { await batchEngine.setConcurrency(concurrencyCount) }
        }
    }
    public var verifyOutputs: Bool {
        didSet {
            UserDefaults.standard.set(verifyOutputs, forKey: "verifyOutputs")
            Task { await batchEngine.setVerifyOutputs(verifyOutputs) }
        }
    }
    public var notificationsEnabled: Bool {
        didSet { UserDefaults.standard.set(notificationsEnabled, forKey: "notificationsEnabled") }
    }
    public var defaultOutputDirectory: URL {
        didSet {
            UserDefaults.standard.set(defaultOutputDirectory.path, forKey: "defaultOutputDirectory")
        }
    }
    public var customSoundFontPath: String {
        didSet {
            UserDefaults.standard.set(customSoundFontPath, forKey: "customSoundFontPath")
            var cfg = ToolLocator.shared.currentConfig()
            cfg.customSoundFontPath = customSoundFontPath.isEmpty ? nil : customSoundFontPath
            ToolLocator.shared.updateConfig(cfg)
        }
    }
    public var showMenuBarExtra: Bool {
        didSet { UserDefaults.standard.set(showMenuBarExtra, forKey: "showMenuBarExtra") }
    }
    public var watchFolderRules: [WatchFolderRule] = []
    public var cuePregapPolicy: CuePregapPolicy = .discard

    public let batchEngine: BatchEngine
    public let presetStore = PresetStore()
    public let persistence = QueuePersistence()
    public let tagEditorViewModel = TagEditorViewModel()
    public let watchFolderManager = WatchFolderManager()

    public init() {
        let savedConcurrency = UserDefaults.standard.integer(forKey: "concurrencyCount")
        let initialConc = savedConcurrency > 0 ? savedConcurrency : BatchEngine.performanceCoreCount()
        self.concurrencyCount = initialConc

        if UserDefaults.standard.object(forKey: "verifyOutputs") != nil {
            self.verifyOutputs = UserDefaults.standard.bool(forKey: "verifyOutputs")
        } else {
            self.verifyOutputs = true
        }

        if UserDefaults.standard.object(forKey: "notificationsEnabled") != nil {
            self.notificationsEnabled = UserDefaults.standard.bool(forKey: "notificationsEnabled")
        } else {
            self.notificationsEnabled = true
        }
        self.showMenuBarExtra = UserDefaults.standard.bool(forKey: "showMenuBarExtra")

        let musicDir = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music")
        let defaultConverted = musicDir.appendingPathComponent("Transcode Studio", isDirectory: true)
        let resolvedOutputDir: URL
        if let savedOut = UserDefaults.standard.string(forKey: "defaultOutputDirectory"), !savedOut.isEmpty {
            resolvedOutputDir = URL(fileURLWithPath: savedOut, isDirectory: true)
        } else {
            resolvedOutputDir = defaultConverted
        }
        self.defaultOutputDirectory = resolvedOutputDir

        self.customSoundFontPath = UserDefaults.standard.string(forKey: "customSoundFontPath") ?? ""

        let loadedPresets = PresetStore().allPresets()
        self.presets = loadedPresets
        var initial = loadedPresets.first ?? Preset(
            name: "MP3 V0",
            isBuiltIn: true,
            outputs: [OutputTarget(formatSettings: FormatSettings(format: .mp3))]
        )
        initial.destination.customFolderURL = resolvedOutputDir
        self.activePreset = initial

        self.batchEngine = BatchEngine(initialPreset: initial, maxConcurrency: initialConc)
        self.historyEntries = persistence.loadHistory()

        if let saved = persistence.loadQueueState(), saved.hasUnfinishedJobs {
            self.pendingResumeState = saved
            self.showResumePrompt = true
        }

        startListeningToBatchEvents()
        refreshToolReport()
        startWatchFolders()
    }

    private func startWatchFolders() {
        Task {
            await watchFolderManager.setReadyHandler { [weak self] urls, rule in
                guard let self else { return }
                await MainActor.run {
                    if var preset = self.presets.first(where: { $0.id == rule.presetID }) {
                        if let outDir = rule.outputFolderURL {
                            preset.destination.mode = .customFolder
                            preset.destination.customFolderURL = outDir
                        }
                        self.selectPreset(preset)
                    }
                    self.addFilesAndFolders(urls)
                    self.startQueue()
                }
            }
            await watchFolderManager.startAllEnabled()
            let rules = await watchFolderManager.allRules()
            self.watchFolderRules = rules
        }
    }

    public func addWatchRule(_ rule: WatchFolderRule) {
        Task {
            await watchFolderManager.addRule(rule)
            self.watchFolderRules = await watchFolderManager.allRules()
        }
    }

    public func updateWatchRule(_ rule: WatchFolderRule) {
        Task {
            await watchFolderManager.updateRule(rule)
            self.watchFolderRules = await watchFolderManager.allRules()
        }
    }

    public func removeWatchRule(id: UUID) {
        Task {
            await watchFolderManager.removeRule(id: id)
            self.watchFolderRules = await watchFolderManager.allRules()
        }
    }

    private func startListeningToBatchEvents() {
        let engine = batchEngine
        Task { [weak self] in
            let stream = await engine.events()
            for await event in stream {
                guard let self else { break }
                switch event {
                case .snapshotUpdated(let snap):
                    self.snapshot = snap
                    self.updateDockBadge(remaining: snap.remainingCount, running: snap.isRunning)
                case .batchCompleted(let summary):
                    self.lastBatchSummary = summary
                    self.showBatchSummary = true
                    self.historyEntries = self.persistence.loadHistory()
                    self.sendCompletionNotification(summary: summary)
                    if let playlistName = self.activePreset.destination.addToMusicPlaylistName,
                       !playlistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        let outURLs = self.snapshot.jobs.flatMap(\.outputURLs)
                        if !outURLs.isEmpty {
                            Task { try? await MusicAppBridge.addToPlaylist(fileURLs: outURLs, playlistName: playlistName) }
                        }
                    }
                    if self.activePreset.tags.openInTagEditorAfterBatch {
                        let outURLs = self.snapshot.jobs.flatMap(\.outputURLs)
                        if !outURLs.isEmpty {
                            self.tagEditorViewModel.loadFiles(outURLs)
                            self.selectedSection = .tagEditor
                        }
                    }
                case .collisionPrompt:
                    break
                }
            }
        }
    }

    public func refreshToolReport() {
        Task {
            let report = await ToolLocator.shared.generateReport()
            self.toolReport = report
        }
    }

    public func addFilesAndFolders(_ urls: [URL]) {
        let collected = urls.map { ($0, Optional<URL>.none) }
        guard !collected.isEmpty else { return }
        let pregap = cuePregapPolicy
        Task {
            await batchEngine.enqueue(urls: collected, options: InputExpandOptions(pregapPolicy: pregap))
        }
    }

    public func startQueue() {
        Task {
            await batchEngine.setVerifyOutputs(verifyOutputs)
            await batchEngine.setPreset(activePreset)
            await batchEngine.start()
        }
    }

    public func pauseOrResumeQueue() {
        Task {
            if snapshot.isPaused {
                await batchEngine.resumeAll()
            } else {
                await batchEngine.pauseAll()
            }
        }
    }

    public func cancelAll() {
        Task { await batchEngine.cancelAll() }
    }

    public func clearCompleted() {
        Task { await batchEngine.clearCompleted() }
    }

    public func retryFailed() {
        Task { await batchEngine.retryFailed() }
    }

    public func resumeSavedQueue() {
        guard let saved = pendingResumeState else { return }
        showResumePrompt = false
        pendingResumeState = nil
        activePreset = saved.preset
        Task {
            await batchEngine.restoreJobs(saved.jobs, preset: saved.preset)
        }
    }

    public func discardSavedQueue() {
        showResumePrompt = false
        pendingResumeState = nil
        persistence.clearQueueState()
    }

    public func revealLastOutput() {
        if let firstOut = snapshot.jobs.reversed().first(where: { !$0.outputURLs.isEmpty })?.outputURLs.first {
            NSWorkspace.shared.activateFileViewerSelecting([firstOut])
        } else if let custom = activePreset.destination.customFolderURL {
            try? FileManager.default.createDirectory(at: custom, withIntermediateDirectories: true)
            NSWorkspace.shared.open(custom)
        }
    }

    public func selectPreset(_ preset: Preset) {
        var updated = preset
        if updated.destination.mode == .customFolder && updated.destination.customFolderURL == nil {
            updated.destination.customFolderURL = defaultOutputDirectory
        }
        activePreset = updated
    }

    private func collectFiles(from urls: [URL]) -> [(url: URL, relativeRoot: URL?)] {
        let fm = FileManager.default
        var out: [(URL, URL?)] = []
        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                if let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
                    for case let fileURL as URL in enumerator {
                        if (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                            out.append((fileURL, url))
                        }
                    }
                }
            } else {
                out.append((url, nil))
            }
        }
        return out
    }

    private func updateDockBadge(remaining: Int, running: Bool) {
        if running && remaining > 0 {
            NSApplication.shared.dockTile.badgeLabel = "\(remaining)"
        } else {
            NSApplication.shared.dockTile.badgeLabel = nil
        }
    }

    private func sendCompletionNotification(summary: BatchSummary) {
        guard notificationsEnabled else { return }
        let failedCount = summary.failedCount
        let succeededCount = summary.succeededCount
        let skippedCount = summary.skippedCount
        let elapsedSeconds = summary.elapsedSeconds
        Task { @MainActor in
            let center = UNUserNotificationCenter.current()
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            guard granted else { return }
            let content = UNMutableNotificationContent()
            if failedCount > 0 {
                content.title = "Batch Completed with \(failedCount) Failure(s)"
                content.body = "\(succeededCount) succeeded, \(failedCount) failed, \(skippedCount) skipped."
            } else {
                content.title = "Batch Conversion Complete"
                content.body = "Converted \(succeededCount) file(s) in \(String(format: "%.1fs", elapsedSeconds))."
            }
            content.sound = .default
            let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            try? await center.add(request)
        }
    }
}
