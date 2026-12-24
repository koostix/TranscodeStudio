import CoreServices
import Foundation

public struct WatchFolderRule: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public var folderURL: URL
    public var presetID: UUID
    public var isEnabled: Bool
    public var outputFolderURL: URL?

    public init(
        id: UUID = UUID(),
        folderURL: URL,
        presetID: UUID,
        isEnabled: Bool = true,
        outputFolderURL: URL? = nil
    ) {
        self.id = id
        self.folderURL = folderURL
        self.presetID = presetID
        self.isEnabled = isEnabled
        self.outputFolderURL = outputFolderURL
    }
}

private final class StreamBox: @unchecked Sendable {
    var stream: FSEventStreamRef?
    weak var manager: WatchFolderManager?
    let rule: WatchFolderRule

    init(manager: WatchFolderManager, rule: WatchFolderRule) {
        self.manager = manager
        self.rule = rule
    }
}

public actor WatchFolderManager {
    public typealias ReadyHandler = @Sendable ([URL], WatchFolderRule) async -> Void

    private let rulesFileURL: URL
    private let stabilityIntervalSeconds: Double
    private var rules: [WatchFolderRule] = []
    private var streamBoxes: [UUID: StreamBox] = [:]
    private var processedSignatures: [String: String] = [:] // path -> "size:mtime"
    private var pendingChecks: Set<String> = []
    private var readyHandler: ReadyHandler?
    private let fsQueue = DispatchQueue(label: "com.transcodestudio.watchfolders")

    public init(
        appSupportDirectory: URL = QueuePersistence.defaultAppSupportDirectory,
        stabilityIntervalSeconds: Double = 1.0
    ) {
        self.rulesFileURL = appSupportDirectory.appendingPathComponent("watch-folders.json")
        self.stabilityIntervalSeconds = stabilityIntervalSeconds
        if let data = try? Data(contentsOf: rulesFileURL),
           let loaded = try? JSONDecoder().decode([WatchFolderRule].self, from: data) {
            self.rules = loaded
        }
    }

    public func setReadyHandler(_ handler: @escaping ReadyHandler) {
        self.readyHandler = handler
    }

    public func allRules() -> [WatchFolderRule] {
        rules
    }

    public func addRule(_ rule: WatchFolderRule) {
        rules.append(rule)
        saveRules()
        if rule.isEnabled {
            startStream(for: rule)
        }
    }

    public func updateRule(_ rule: WatchFolderRule) {
        guard let idx = rules.firstIndex(where: { $0.id == rule.id }) else { return }
        stopStream(ruleID: rule.id)
        rules[idx] = rule
        saveRules()
        if rule.isEnabled {
            startStream(for: rule)
        }
    }

    public func removeRule(id: UUID) {
        stopStream(ruleID: id)
        rules.removeAll { $0.id == id }
        saveRules()
    }

    public func startAllEnabled() {
        for rule in rules where rule.isEnabled {
            startStream(for: rule)
        }
    }

    public func stopAll() {
        for id in Array(streamBoxes.keys) {
            stopStream(ruleID: id)
        }
    }

    private func saveRules() {
        try? FileManager.default.createDirectory(at: rulesFileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(rules) {
            try? data.write(to: rulesFileURL, options: .atomic)
        }
    }

    private func startStream(for rule: WatchFolderRule) {
        stopStream(ruleID: rule.id)
        let box = StreamBox(manager: self, rule: rule)
        let retained = Unmanaged.passRetained(box).toOpaque()
        var ctx = FSEventStreamContext(
            version: 0,
            info: retained,
            retain: nil,
            release: { info in
                if let info {
                    Unmanaged<StreamBox>.fromOpaque(info).release()
                }
            },
            copyDescription: nil
        )

        let paths = [rule.folderURL.path] as CFArray
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer)

        guard let stream = FSEventStreamCreate(
            nil,
            { _, info, numEvents, eventPaths, _, _ in
                guard let info else { return }
                let box = Unmanaged<StreamBox>.fromOpaque(info).takeUnretainedValue()
                guard let manager = box.manager else { return }
                let cfArray = unsafeBitCast(eventPaths, to: CFArray.self)
                var paths: [String] = []
                for i in 0..<numEvents {
                    if let ptr = CFArrayGetValueAtIndex(cfArray, i) {
                        let str = unsafeBitCast(ptr, to: CFString.self) as String
                        paths.append(str)
                    }
                }
                let rule = box.rule
                Task {
                    await manager.handleRawEvents(paths: paths, rule: rule)
                }
            },
            &ctx,
            paths,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.3,
            flags
        ) else {
            Unmanaged<StreamBox>.fromOpaque(retained).release()
            return
        }

        box.stream = stream
        streamBoxes[rule.id] = box
        FSEventStreamSetDispatchQueue(stream, fsQueue)
        FSEventStreamStart(stream)
    }

    private func stopStream(ruleID: UUID) {
        guard let box = streamBoxes.removeValue(forKey: ruleID), let stream = box.stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        box.stream = nil
    }

    private func handleRawEvents(paths: [String], rule: WatchFolderRule) async {
        let fm = FileManager.default
        for p in paths {
            let url = URL(fileURLWithPath: p).standardizedFileURL
            // Ignore hidden files, temp files, or files inside output directory
            if url.lastPathComponent.hasPrefix(".") { continue }
            if let outDir = rule.outputFolderURL, url.path.hasPrefix(outDir.standardizedFileURL.path) { continue }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else { continue }
            guard !pendingChecks.contains(url.path) else { continue }
            pendingChecks.insert(url.path)
            Task {
                await self.waitForStabilityAndDispatch(url: url, rule: rule)
            }
        }
    }

    private func waitForStabilityAndDispatch(url: URL, rule: WatchFolderRule) async {
        defer { pendingChecks.remove(url.path) }
        let fm = FileManager.default

        func signature(of u: URL) -> (size: Int64, mtime: TimeInterval)? {
            guard let attrs = try? fm.attributesOfItem(atPath: u.path),
                  let size = (attrs[.size] as? NSNumber)?.int64Value,
                  let mod = attrs[.modificationDate] as? Date else {
                return nil
            }
            return (size, mod.timeIntervalSince1970)
        }

        guard var prev = signature(of: url) else { return }
        let sleepNs = UInt64(max(0.1, stabilityIntervalSeconds) * 1_000_000_000)

        for _ in 0..<10 {
            try? await Task.sleep(nanoseconds: sleepNs)
            guard let curr = signature(of: url) else { return }
            if curr.size > 0 && curr.size == prev.size && abs(curr.mtime - prev.mtime) < 0.001 {
                let sigKey = "\(curr.size):\(curr.mtime)"
                if processedSignatures[url.path] == sigKey {
                    return
                }
                processedSignatures[url.path] = sigKey
                if let handler = readyHandler {
                    await handler([url], rule)
                }
                return
            }
            prev = curr
        }
    }
}
