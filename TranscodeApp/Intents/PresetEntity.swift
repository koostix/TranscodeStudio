import AppIntents
import Foundation
import TranscodeCore

struct PresetEntity: AppEntity, Identifiable, Sendable {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Preset"
    static let defaultQuery = PresetEntityQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    init(id: UUID, name: String) {
        self.id = id
        self.name = name
    }
}

struct PresetEntityQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [PresetEntity] {
        let all = PresetStore().allPresets()
        return all.filter { identifiers.contains($0.id) }.map { PresetEntity(id: $0.id, name: $0.name) }
    }

    func suggestedEntities() async throws -> [PresetEntity] {
        PresetStore().allPresets().map { PresetEntity(id: $0.id, name: $0.name) }
    }

    func defaultResult() async -> PresetEntity? {
        PresetStore().allPresets().first.map { PresetEntity(id: $0.id, name: $0.name) }
    }
}
