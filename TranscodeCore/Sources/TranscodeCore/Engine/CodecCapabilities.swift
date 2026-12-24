import Foundation

public struct CodecCapabilities: Sendable, Equatable {
    public let availableEncoders: Set<String>
    public let hasSoxr: Bool

    public var hasLibMP3Lame: Bool { availableEncoders.contains("libmp3lame") }
    public var hasLibOpus: Bool { availableEncoders.contains("libopus") }
    public var hasLibVorbis: Bool { availableEncoders.contains("libvorbis") }
    public var hasNativeVorbis: Bool { availableEncoders.contains("vorbis") }
    public var hasGSMMS: Bool { availableEncoders.contains("gsm_ms") || availableEncoders.contains("libgsm_ms") }
    public var hasLibGSM: Bool { availableEncoders.contains("libgsm") }

    public init(availableEncoders: Set<String>, hasSoxr: Bool = true) {
        self.availableEncoders = availableEncoders
        self.hasSoxr = hasSoxr
    }

    public static func probe(
        toolLocator: ToolLocator = .shared,
        runner: ProcessRunner = ProcessRunner()
    ) async -> CodecCapabilities {
        guard let ffmpeg = try? toolLocator.resolve("ffmpeg") else {
            return CodecCapabilities(availableEncoders: [], hasSoxr: false)
        }
        async let encRes = try? runner.run(executable: ffmpeg, arguments: ["-hide_banner", "-encoders"])
        async let verRes = try? runner.run(executable: ffmpeg, arguments: ["-version"])

        var encoders = Set<String>()
        if let out = await encRes?.stdout {
            for line in out.split(separator: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                // Format: "A..... libmp3lame ..."
                let parts = trimmed.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
                if parts.count >= 2 && parts[0].count == 6 && parts[0].hasPrefix("A") {
                    encoders.insert(String(parts[1]))
                }
            }
        }
        let hasSoxr = (await verRes?.stdout.contains("--enable-libsoxr")) ?? false
        return CodecCapabilities(availableEncoders: encoders, hasSoxr: hasSoxr)
    }
}
