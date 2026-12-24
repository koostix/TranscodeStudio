import Foundation

public final class PresetStore: Sendable {
    public let presetsFileURL: URL

    public init(appSupportDirectory: URL = QueuePersistence.defaultAppSupportDirectory) {
        self.presetsFileURL = appSupportDirectory.appendingPathComponent("user-presets.json")
    }

    public func allPresets() -> [Preset] {
        BuiltInPresets.all + loadUserPresets()
    }

    public func loadUserPresets() -> [Preset] {
        guard let data = try? Data(contentsOf: presetsFileURL),
              let presets = try? JSONDecoder().decode([Preset].self, from: data) else {
            return []
        }
        return presets
    }

    public func saveUserPresets(_ presets: [Preset]) throws {
        try FileManager.default.createDirectory(at: presetsFileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(presets.filter { !$0.isBuiltIn })
        try data.write(to: presetsFileURL, options: .atomic)
    }

    public func saveOrUpdate(_ preset: Preset) throws {
        var user = loadUserPresets()
        var copy = preset
        copy.isBuiltIn = false
        if let idx = user.firstIndex(where: { $0.id == copy.id }) {
            user[idx] = copy
        } else {
            user.append(copy)
        }
        try saveUserPresets(user)
    }

    public func deleteUserPreset(id: UUID) throws {
        var user = loadUserPresets()
        user.removeAll { $0.id == id }
        try saveUserPresets(user)
    }

    public func exportPreset(_ preset: Preset, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(preset)
        try data.write(to: url, options: .atomic)
    }

    public func importPreset(from url: URL) throws -> Preset {
        let data = try Data(contentsOf: url)
        var preset = try JSONDecoder().decode(Preset.self, from: data)
        preset.isBuiltIn = false
        try saveOrUpdate(preset)
        return preset
    }
}
