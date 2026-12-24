import Foundation

public enum MusicAppBridgeError: LocalizedError, Sendable {
    case permissionDenied
    case scriptFailed(String)

    public var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Automation permission for Apple Music was denied. Enable Transcode Studio in System Settings > Privacy & Security > Automation."
        case .scriptFailed(let msg):
            return "Music.app playlist update failed: \(msg)"
        }
    }
}

public enum MusicAppBridge {
    public static func buildAddToPlaylistScript(fileURLs: [URL], playlistName: String) -> String {
        let escapedPlaylist = escapeAppleScript(playlistName)
        let posixPaths = fileURLs.map { "POSIX file \"\(escapeAppleScript($0.path))\"" }.joined(separator: ", ")

        return """
        tell application "Music"
            if not (exists user playlist "\(escapedPlaylist)") then
                make new user playlist with properties {name:"\(escapedPlaylist)"}
            end if
            set targetPlaylist to user playlist "\(escapedPlaylist)"
            set fileList to {\(posixPaths)}
            repeat with f in fileList
                add f to targetPlaylist
            end repeat
        end tell
        """
    }

    public static func addToPlaylist(
        fileURLs: [URL],
        playlistName: String,
        runner: ProcessRunner = ProcessRunner()
    ) async throws {
        guard !fileURLs.isEmpty, !playlistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let script = buildAddToPlaylistScript(fileURLs: fileURLs, playlistName: playlistName)
        let osascript = URL(fileURLWithPath: "/usr/bin/osascript")
        let res = try await runner.run(executable: osascript, arguments: ["-e", script])
        if res.exitCode != 0 {
            if res.stderr.contains("-1743") || res.stderr.localizedCaseInsensitiveContains("not authorized") {
                throw MusicAppBridgeError.permissionDenied
            }
            throw MusicAppBridgeError.scriptFailed(res.stderr)
        }
    }

    public static func escapeAppleScript(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
