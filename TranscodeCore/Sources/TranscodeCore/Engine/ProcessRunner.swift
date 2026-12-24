import Darwin
import Foundation

public struct ProcessResult: Sendable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
}

public enum ProcessRunnerError: LocalizedError, Sendable {
    case launchFailed(String)
    case nonZeroExit(code: Int32, stderr: String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .launchFailed(let msg): return "Failed to launch process: \(msg)"
        case .nonZeroExit(let code, let stderr):
            let tail = stderr.split(separator: "\n").suffix(6).joined(separator: "\n")
            return "Process exited with code \(code): \(tail)"
        case .cancelled:
            return "Process cancelled"
        }
    }
}

public actor ProcessRunner {
    private var runningProcesses: [UUID: Process] = [:]
    private var cancelledTokens: Set<UUID> = []

    public init() {}

    public func run(
        executable: URL,
        arguments: [String],
        stdinData: Data? = nil,
        token: UUID = UUID(),
        onStdoutLine: (@Sendable (String) async -> Void)? = nil
    ) async throws -> ProcessResult {
        if cancelledTokens.contains(token) {
            throw ProcessRunnerError.cancelled
        }

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let stdinPipe: Pipe?
        if stdinData != nil {
            let p = Pipe()
            process.standardInput = p
            stdinPipe = p
        } else {
            process.standardInput = FileHandle.nullDevice
            stdinPipe = nil
        }

        do {
            try process.run()
        } catch {
            throw ProcessRunnerError.launchFailed("\(executable.lastPathComponent): \(error.localizedDescription)")
        }

        runningProcesses[token] = process
        defer {
            runningProcesses.removeValue(forKey: token)
            cancelledTokens.remove(token)
        }

        if let stdinData, let stdinPipe {
            let handle = stdinPipe.fileHandleForWriting
            handle.write(stdinData)
            try? handle.close()
        }

        // Concurrently drain stdout and stderr so pipes never deadlock.
        let outHandle = stdoutPipe.fileHandleForReading
        let errHandle = stderrPipe.fileHandleForReading

        async let stdoutTask: String = {
            var collected: [String] = []
            do {
                for try await line in outHandle.bytes.lines {
                    collected.append(line)
                    if let onStdoutLine {
                        await onStdoutLine(line)
                    }
                }
            } catch {
                // Pipe closed
            }
            return collected.joined(separator: "\n")
        }()

        async let stderrTask: String = {
            let data = errHandle.readDataToEndOfFile()
            return String(data: data, encoding: .utf8) ?? ""
        }()

        let exitCode: Int32 = await withCheckedContinuation { continuation in
            process.terminationHandler = { proc in
                continuation.resume(returning: proc.terminationStatus)
            }
        }

        let stdoutStr = await stdoutTask
        let stderrStr = await stderrTask

        if cancelledTokens.contains(token) || process.terminationReason == .uncaughtSignal && exitCode == SIGTERM {
            throw ProcessRunnerError.cancelled
        }

        return ProcessResult(exitCode: exitCode, stdout: stdoutStr, stderr: stderrStr)
    }

    public func pause(token: UUID) {
        guard let proc = runningProcesses[token], proc.isRunning else { return }
        kill(proc.processIdentifier, SIGSTOP)
    }

    public func resume(token: UUID) {
        guard let proc = runningProcesses[token], proc.isRunning else { return }
        kill(proc.processIdentifier, SIGCONT)
    }

    public func cancel(token: UUID) {
        cancelledTokens.insert(token)
        guard let proc = runningProcesses[token], proc.isRunning else { return }
        // Ensure resumed before terminating in case it was SIGSTOPped.
        kill(proc.processIdentifier, SIGCONT)
        proc.terminate()
    }
}
