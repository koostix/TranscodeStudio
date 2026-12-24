import Foundation

public struct OutputTarget: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var label: String
    public var formatSettings: FormatSettings
    public var filenameTemplateOverride: String?

    public init(
        id: UUID = UUID(),
        label: String? = nil,
        formatSettings: FormatSettings,
        filenameTemplateOverride: String? = nil
    ) {
        self.id = id
        self.label = label ?? formatSettings.format.displayName
        self.formatSettings = formatSettings
        self.filenameTemplateOverride = filenameTemplateOverride
    }
}

public struct Preset: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var name: String
    public var summary: String
    public var isBuiltIn: Bool
    public var outputs: [OutputTarget]
    public var effects: EffectsConfig
    public var tags: TagConfig
    public var destination: DestinationConfig

    public init(
        id: UUID = UUID(),
        name: String,
        summary: String = "",
        isBuiltIn: Bool = false,
        outputs: [OutputTarget],
        effects: EffectsConfig = EffectsConfig(),
        tags: TagConfig = TagConfig(),
        destination: DestinationConfig = DestinationConfig()
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.isBuiltIn = isBuiltIn
        self.outputs = outputs
        self.effects = effects
        self.tags = tags
        self.destination = destination
    }

    public var primaryFormat: FormatSettings {
        outputs.first?.formatSettings ?? FormatSettings()
    }
}
