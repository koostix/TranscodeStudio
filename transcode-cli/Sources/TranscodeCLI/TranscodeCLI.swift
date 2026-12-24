import ArgumentParser
import Foundation
import TranscodeCore

@main
struct TranscodeCLI: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "transcode",
        abstract: "Transcode Studio — batch audio converter, normalizer, and tagger.",
        version: "1.0.0",
        subcommands: [
            ProbeCommand.self,
            ConvertCommand.self,
            TagsCommand.self,
            PresetsCommand.self
        ]
    )

    static func main() async {
        do {
            var command = try parseAsRoot()
            if var asyncCmd = command as? AsyncParsableCommand {
                try await asyncCmd.run()
            } else {
                try command.run()
            }
        } catch {
            if let exitCode = error as? ExitCode {
                Darwin.exit(exitCode.rawValue)
            }
            let message = Self.fullMessage(for: error)
            if !message.isEmpty {
                fputs("\(message)\n", stderr)
            }
            let code = Self.exitCode(for: error)
            if code.rawValue == 0 {
                Darwin.exit(0)
            }
            // ArgumentParser validation/parse errors map to exit code 2 per CLI spec.
            if error is ValidationError || code.rawValue == 64 || code == .validationFailure {
                Darwin.exit(2)
            }
            Darwin.exit(code.rawValue)
        }
    }
}
