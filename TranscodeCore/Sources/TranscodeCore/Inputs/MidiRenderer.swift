import Foundation

public enum MidiRenderError: LocalizedError, Sendable {
    case soundFontNotFound
    case renderFailed(String)

    public var errorDescription: String? {
        switch self {
        case .soundFontNotFound:
            return "No General MIDI SoundFont (.sf2 / .sf3) found. Configure one in Settings > Engine or run Vendor/scripts/fetch-soundfont.sh."
        case .renderFailed(let msg):
            return "MIDI rendering failed: \(msg)"
        }
    }
}

public final class MidiRenderer: Sendable {
    private let toolLocator: ToolLocator
    private let runner: ProcessRunner

    public init(toolLocator: ToolLocator = .shared, runner: ProcessRunner = ProcessRunner()) {
        self.toolLocator = toolLocator
        self.runner = runner
    }

    public func renderToWAV(
        midiURL: URL,
        outputWAVURL: URL,
        sampleRate: Int = 44100,
        token: UUID = UUID()
    ) async throws {
        let fluidsynth = try toolLocator.resolve("fluidsynth")
        guard let soundFont = toolLocator.findSoundFont() else {
            throw MidiRenderError.soundFontNotFound
        }

        try FileManager.default.createDirectory(at: outputWAVURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let res = try await runner.run(
            executable: fluidsynth,
            arguments: [
                "-ni",
                "-F", outputWAVURL.path,
                "-r", "\(sampleRate)",
                soundFont.path,
                midiURL.path
            ],
            token: token
        )

        guard res.exitCode == 0, FileManager.default.fileExists(atPath: outputWAVURL.path) else {
            throw MidiRenderError.renderFailed(res.stderr.isEmpty ? "fluidsynth exited with \(res.exitCode)" : res.stderr)
        }
    }
}
