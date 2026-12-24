import Foundation

public struct VerificationResult: Sendable, Equatable {
    public let passed: Bool
    public let decodedDuration: Double
    public let expectedDuration: Double
    public let errorMessage: String?
}

public final class OutputVerifier: Sendable {
    private let toolLocator: ToolLocator
    private let runner: ProcessRunner
    private let prober: MediaProber

    public init(toolLocator: ToolLocator = .shared, runner: ProcessRunner = ProcessRunner()) {
        self.toolLocator = toolLocator
        self.runner = runner
        self.prober = MediaProber(toolLocator: toolLocator, runner: runner)
    }

    public func verify(
        outputURL: URL,
        expectedDuration: Double,
        toleranceSeconds: Double = 0.25
    ) async throws -> VerificationResult {
        let ffmpeg = try toolLocator.resolve("ffmpeg")
        let decodeRes = try await runner.run(
            executable: ffmpeg,
            arguments: ["-v", "error", "-i", outputURL.path, "-f", "null", "-"]
        )
        if decodeRes.exitCode != 0 || !decodeRes.stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return VerificationResult(
                passed: false,
                decodedDuration: 0,
                expectedDuration: expectedDuration,
                errorMessage: "Decode verification failed: \(decodeRes.stderr)"
            )
        }

        let (info, _) = try await prober.probe(url: outputURL)
        let delta = abs(info.duration - expectedDuration)
        // Allow slightly larger tolerance for very long files (0.5%) or lossy framing
        let allowed = max(toleranceSeconds, expectedDuration * 0.005)
        if expectedDuration > 0 && delta > allowed {
            return VerificationResult(
                passed: false,
                decodedDuration: info.duration,
                expectedDuration: expectedDuration,
                errorMessage: String(format: "Duration mismatch: expected %.2fs, got %.2fs", expectedDuration, info.duration)
            )
        }

        return VerificationResult(
            passed: true,
            decodedDuration: info.duration,
            expectedDuration: expectedDuration,
            errorMessage: nil
        )
    }
}
