import ArgumentParser
import Foundation
import TranscodeCore

struct PresetsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "presets",
        abstract: "List, export, or import conversion presets.",
        subcommands: [
            ListPresets.self,
            ExportPreset.self,
            ImportPreset.self
        ]
    )

    struct ListPresets: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "list", abstract: "List built-in and user presets.")

        @Flag(name: .long, help: "Output JSON.")
        var json: Bool = false

        mutating func run() async throws {
            let presets = PresetStore().allPresets()
            if json {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let data = try encoder.encode(presets)
                if let str = String(data: data, encoding: .utf8) {
                    print(str)
                }
            } else {
                for p in presets {
                    let kind = p.isBuiltIn ? "Built-in" : "User"
                    let targets = p.outputs.map(\.label).joined(separator: " + ")
                    print("[\(kind)] \(p.name) (\(p.id.uuidString)) -> \(targets)")
                    if !p.summary.isEmpty {
                        print("    \(p.summary)")
                    }
                }
            }
        }
    }

    struct ExportPreset: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "export", abstract: "Export a preset to JSON.")

        @Argument(help: "Preset name or UUID.")
        var nameOrID: String

        @Option(name: .long, help: "Destination JSON file path.")
        var out: String

        mutating func run() async throws {
            let store = PresetStore()
            guard let match = store.allPresets().first(where: {
                $0.id.uuidString.caseInsensitiveCompare(nameOrID) == .orderedSame ||
                $0.name.caseInsensitiveCompare(nameOrID) == .orderedSame
            }) else {
                fputs("Preset '\(nameOrID)' not found.\n", stderr)
                throw ExitCode(2)
            }
            let outURL = URL(fileURLWithPath: (out as NSString).expandingTildeInPath)
            try store.exportPreset(match, to: outURL)
            print("Exported '\(match.name)' to \(outURL.path)")
        }
    }

    struct ImportPreset: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "import", abstract: "Import a preset from JSON.")

        @Argument(help: "Source JSON file path.")
        var file: String

        mutating func run() async throws {
            let store = PresetStore()
            let url = URL(fileURLWithPath: (file as NSString).expandingTildeInPath)
            let imported = try store.importPreset(from: url)
            print("Imported preset '\(imported.name)' (\(imported.id.uuidString))")
        }
    }
}
