import Foundation

public struct ToolReport: Codable, Sendable, Equatable {
    public struct ToolInfo: Codable, Sendable, Equatable {
        public let name: String
        public let path: String?
        public let version: String?
        public let isBundled: Bool
    }

    public let ffmpeg: ToolInfo
    public let ffprobe: ToolInfo
    public let atHelper: ToolInfo
    public let fpcalc: ToolInfo
    public let fluidsynth: ToolInfo
    public let soundFontPath: String?
    public let isFFmpegLGPLBundled: Bool
}

public struct ToolLocatorConfig: Codable, Sendable, Equatable {
    public var ffmpegOverridePath: String?
    public var ffprobeOverridePath: String?
    public var fpcalcOverridePath: String?
    public var fluidsynthOverridePath: String?
    public var customSoundFontPath: String?
    public var repoVendorRoot: URL?

    public init(
        ffmpegOverridePath: String? = nil,
        ffprobeOverridePath: String? = nil,
        fpcalcOverridePath: String? = nil,
        fluidsynthOverridePath: String? = nil,
        customSoundFontPath: String? = nil,
        repoVendorRoot: URL? = nil
    ) {
        self.ffmpegOverridePath = ffmpegOverridePath
        self.ffprobeOverridePath = ffprobeOverridePath
        self.fpcalcOverridePath = fpcalcOverridePath
        self.fluidsynthOverridePath = fluidsynthOverridePath
        self.customSoundFontPath = customSoundFontPath
        self.repoVendorRoot = repoVendorRoot
    }
}

public enum ToolError: LocalizedError, Sendable {
    case toolNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .toolNotFound(let name):
            return "Required tool '\(name)' was not found in Vendor/bin, app bundle, or PATH."
        }
    }
}

public final class ToolLocator: @unchecked Sendable {
    public static let shared = ToolLocator()

    private let lock = NSLock()
    private var config = ToolLocatorConfig()

    public init() {}

    public func updateConfig(_ newConfig: ToolLocatorConfig) {
        lock.lock()
        defer { lock.unlock() }
        config = newConfig
    }

    public func currentConfig() -> ToolLocatorConfig {
        lock.lock()
        defer { lock.unlock() }
        return config
    }

    public func resolve(_ name: String) throws -> URL {
        if let url = findExecutable(name) {
            return url
        }
        throw ToolError.toolNotFound(name)
    }

    public func findExecutable(_ name: String) -> URL? {
        let cfg = currentConfig()
        let fm = FileManager.default

        // 1. Explicit override
        let overridePath: String? = {
            switch name {
            case "ffmpeg": return cfg.ffmpegOverridePath
            case "ffprobe": return cfg.ffprobeOverridePath
            case "fpcalc": return cfg.fpcalcOverridePath
            case "fluidsynth": return cfg.fluidsynthOverridePath
            default: return nil
            }
        }()
        if let p = overridePath, !p.isEmpty, fm.isExecutableFile(atPath: p) {
            return URL(fileURLWithPath: p)
        }

        // 2. Bundled inside App Resources/Vendor/bin or executable directory (for transcode-at-helper)
        if let resourceURL = Bundle.main.resourceURL {
            let bundled = resourceURL.appendingPathComponent("Vendor/bin/\(name)")
            if fm.isExecutableFile(atPath: bundled.path) {
                return bundled
            }
        }
        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            let sibling = execDir.appendingPathComponent(name)
            if fm.isExecutableFile(atPath: sibling.path) {
                return sibling
            }
            let helpers = execDir.deletingLastPathComponent().appendingPathComponent("Helpers/\(name)")
            if fm.isExecutableFile(atPath: helpers.path) {
                return helpers
            }
        }

        // 3. Sibling of current CLI/test process executable or test bundle (e.g. .build/out/Products/Debug)
        if let arg0 = CommandLine.arguments.first {
            let argURL = URL(fileURLWithPath: arg0).resolvingSymlinksInPath().deletingLastPathComponent()
            let sibling = argURL.appendingPathComponent(name)
            if fm.isExecutableFile(atPath: sibling.path) {
                return sibling
            }
        }
        let bundleParent = Bundle(for: ToolLocator.self).bundleURL.deletingLastPathComponent()
        let bundleSibling = bundleParent.appendingPathComponent(name)
        if fm.isExecutableFile(atPath: bundleSibling.path) {
            return bundleSibling
        }

        // 4. Repo Vendor/bin (walk up from CWD or configured repoVendorRoot)
        if let vendorRoot = cfg.repoVendorRoot {
            let candidate = vendorRoot.appendingPathComponent("bin/\(name)")
            if fm.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        for root in candidateRepoRoots() {
            let vendorBin = root.appendingPathComponent("Vendor/bin/\(name)")
            if fm.isExecutableFile(atPath: vendorBin.path) {
                return vendorBin
            }
            if name == "transcode-at-helper" || name == "transcode" {
                for buildSub in [
                    ".build/out/Products/Debug",
                    ".build/out/Products/Release",
                    ".build/debug",
                    ".build/release",
                    ".build/arm64-apple-macosx/debug",
                    ".build/arm64-apple-macosx/release"
                ] {
                    let built = root.appendingPathComponent("\(buildSub)/\(name)")
                    if fm.isExecutableFile(atPath: built.path) {
                        return built
                    }
                }
            }
        }

        // 5. Environment PATH + standard Homebrew locations
        var searchDirs: [String] = []
        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            searchDirs.append(contentsOf: pathEnv.split(separator: ":").map(String.init))
        }
        searchDirs.append(contentsOf: ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"])

        for dir in searchDirs where !dir.isEmpty {
            let candidate = URL(fileURLWithPath: dir).appendingPathComponent(name)
            if fm.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    public func findSoundFont() -> URL? {
        let cfg = currentConfig()
        let fm = FileManager.default
        if let custom = cfg.customSoundFontPath, !custom.isEmpty, fm.fileExists(atPath: custom) {
            return URL(fileURLWithPath: custom)
        }
        if let res = Bundle.main.resourceURL {
            let sfDir = res.appendingPathComponent("Vendor/soundfonts")
            if let found = firstSoundFont(in: sfDir) { return found }
        }
        for root in candidateRepoRoots() {
            let sfDir = root.appendingPathComponent("Vendor/soundfonts")
            if let found = firstSoundFont(in: sfDir) { return found }
        }
        for fallback in [
            "/opt/homebrew/share/soundfonts/default.sf2",
            "/opt/homebrew/share/fluidsynth/GeneralUser_GS.sf2"
        ] where fm.fileExists(atPath: fallback) {
            return URL(fileURLWithPath: fallback)
        }
        return nil
    }

    private func firstSoundFont(in dir: URL) -> URL? {
        guard let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            return nil
        }
        return items.first { ["sf2", "sf3"].contains($0.pathExtension.lowercased()) }
    }

    private func candidateRepoRoots() -> [URL] {
        var roots: [URL] = []
        let fm = FileManager.default
        let starts: [URL] = [
            URL(fileURLWithPath: fm.currentDirectoryPath),
            URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        ]
        for start in starts {
            var cur = start
            for _ in 0..<8 {
                if fm.fileExists(atPath: cur.appendingPathComponent("Package.swift").path) {
                    roots.append(cur)
                    break
                }
                let parent = cur.deletingLastPathComponent()
                if parent.path == cur.path { break }
                cur = parent
            }
        }
        return roots
    }

    public func isBundledPath(_ url: URL) -> Bool {
        url.path.contains("/Vendor/bin/")
    }

    public func generateReport(runner: ProcessRunner = ProcessRunner()) async -> ToolReport {
        async let ffmpegInfo = inspectTool(name: "ffmpeg", versionArgs: ["-version"], runner: runner)
        async let ffprobeInfo = inspectTool(name: "ffprobe", versionArgs: ["-version"], runner: runner)
        async let helperInfo = inspectTool(name: "transcode-at-helper", versionArgs: [], runner: runner)
        async let fpcalcInfo = inspectTool(name: "fpcalc", versionArgs: ["-v"], runner: runner)
        async let fsInfo = inspectTool(name: "fluidsynth", versionArgs: ["--version"], runner: runner)

        let ff = await ffmpegInfo
        let lgplBundled = ff.isBundled && !(ff.version?.contains("--enable-gpl") ?? false)

        return ToolReport(
            ffmpeg: ff,
            ffprobe: await ffprobeInfo,
            atHelper: await helperInfo,
            fpcalc: await fpcalcInfo,
            fluidsynth: await fsInfo,
            soundFontPath: findSoundFont()?.path,
            isFFmpegLGPLBundled: lgplBundled
        )
    }

    private func inspectTool(name: String, versionArgs: [String], runner: ProcessRunner) async -> ToolReport.ToolInfo {
        guard let url = findExecutable(name) else {
            return ToolReport.ToolInfo(name: name, path: nil, version: nil, isBundled: false)
        }
        let bundled = isBundledPath(url)
        guard !versionArgs.isEmpty else {
            return ToolReport.ToolInfo(name: name, path: url.path, version: "built-in", isBundled: bundled)
        }
        let result = try? await runner.run(executable: url, arguments: versionArgs)
        let firstLine = result?.stdout.split(separator: "\n").first.map(String.init)
            ?? result?.stderr.split(separator: "\n").first.map(String.init)
        return ToolReport.ToolInfo(name: name, path: url.path, version: firstLine, isBundled: bundled)
    }
}
