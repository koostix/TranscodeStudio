import AppKit
import Foundation
import Observation
import TranscodeCore

@MainActor
@Observable
public final class TagEditorViewModel {
    public let history = TagEditHistory()
    public var rows: [TagFileRow] = []
    public var dirtyCells: Set<TagCellKey> = []
    public var selectedRowIDs: Set<UUID> = []
    public var visibleFields: [TagField] = [
        .trackNumber, .title, .artist, .album, .albumArtist, .genre, .date, .discNumber, .comment, .bpm, .isrc
    ]
    public var showArtworkPanel: Bool = true
    public var statusMessage: String?
    public var canUndo: Bool = false
    public var canRedo: Bool = false
    public var hasUnsavedChanges: Bool = false

    private let tagService = TagService()

    public init() {}

    public func loadFiles(_ urls: [URL]) {
        var newRows: [TagFileRow] = []
        let fm = FileManager.default
        var expanded: [URL] = []
        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                if let en = fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
                    for case let f as URL in en {
                        if (try? f.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                            expanded.append(f)
                        }
                    }
                }
            } else {
                expanded.append(url)
            }
        }

        for url in expanded {
            if let rec = try? tagService.read(url: url) {
                newRows.append(TagFileRow(url: url, tags: rec))
            }
        }
        history.appendRows(newRows)
        syncFromHistory()
        statusMessage = "Loaded \(newRows.count) file(s)"
    }

    public func syncFromHistory() {
        rows = history.rows
        dirtyCells = history.dirtyCellKeys
        canUndo = history.canUndo
        canRedo = history.canRedo
        hasUnsavedChanges = !history.dirtyRows.isEmpty
    }

    public func setCellValue(_ value: String, rowID: UUID, field: TagField) {
        history.setValue(value, rowID: rowID, field: field)
        syncFromHistory()
    }

    public func undo() {
        if history.undo() { syncFromHistory() }
    }

    public func redo() {
        if history.redo() { syncFromHistory() }
    }

    public func revertAll() {
        history.revertAllUnsaved()
        syncFromHistory()
        statusMessage = "Reverted unsaved edits"
    }

    public func saveAll() {
        let dirty = history.dirtyRows
        guard !dirty.isEmpty else { return }
        var savedIDs: [UUID] = []
        var errors: [String] = []
        for row in dirty {
            do {
                try tagService.write(record: row.currentTags, to: row.url)
                savedIDs.append(row.id)
            } catch {
                errors.append("\(row.url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        history.markSaved(rowIDs: savedIDs)
        syncFromHistory()
        if errors.isEmpty {
            statusMessage = "Saved \(savedIDs.count) file(s)"
        } else {
            statusMessage = "Saved \(savedIDs.count); \(errors.count) failed"
        }
    }

    public var targetRowsForBatch: [TagFileRow] {
        let selected = rows.filter { selectedRowIDs.contains($0.id) }
        return selected.isEmpty ? rows : selected
    }

    public func clearFields(_ fields: [TagField]) {
        var deltas: [TagCellDelta] = []
        for row in targetRowsForBatch {
            for field in fields {
                let old = row.currentTags.value(for: field)
                if !old.isEmpty {
                    deltas.append(TagCellDelta(rowID: row.id, field: field, oldValue: old, newValue: ""))
                }
            }
        }
        history.apply(TagEditBatch(label: "Clear Fields", deltas: deltas))
        syncFromHistory()
    }

    public func stripAllTags() {
        var deltas: [TagCellDelta] = []
        var artChanges: [(UUID, [ArtworkItem], [ArtworkItem])] = []
        for row in targetRowsForBatch {
            for field in TagField.allCases {
                let old = row.currentTags.value(for: field)
                if !old.isEmpty {
                    deltas.append(TagCellDelta(rowID: row.id, field: field, oldValue: old, newValue: ""))
                }
            }
            if !row.currentTags.artworks.isEmpty {
                artChanges.append((row.id, row.currentTags.artworks, []))
            }
        }
        history.apply(TagEditBatch(label: "Remove All Tags", deltas: deltas, artworkChanges: artChanges))
        syncFromHistory()
    }

    public func autoNumberTracks(startAt: Int = 1, setTrackTotal: Bool = true) {
        let targets = targetRowsForBatch
        let total = targets.count
        var deltas: [TagCellDelta] = []
        for (idx, row) in targets.enumerated() {
            let newNum = String(startAt + idx)
            let oldNum = row.currentTags.value(for: .trackNumber)
            if oldNum != newNum {
                deltas.append(TagCellDelta(rowID: row.id, field: .trackNumber, oldValue: oldNum, newValue: newNum))
            }
            if setTrackTotal {
                let newTot = String(total)
                let oldTot = row.currentTags.value(for: .trackTotal)
                if oldTot != newTot {
                    deltas.append(TagCellDelta(rowID: row.id, field: .trackTotal, oldValue: oldTot, newValue: newTot))
                }
            }
        }
        history.apply(TagEditBatch(label: "Auto-Number", deltas: deltas))
        syncFromHistory()
    }

    public func swapFields(_ first: TagField, _ second: TagField) {
        guard first != second else { return }
        var deltas: [TagCellDelta] = []
        for row in targetRowsForBatch {
            let v1 = row.currentTags.value(for: first)
            let v2 = row.currentTags.value(for: second)
            if v1 != v2 {
                deltas.append(TagCellDelta(rowID: row.id, field: first, oldValue: v1, newValue: v2))
                deltas.append(TagCellDelta(rowID: row.id, field: second, oldValue: v2, newValue: v1))
            }
        }
        history.apply(TagEditBatch(label: "Swap \(first.displayName) ↔ \(second.displayName)", deltas: deltas))
        syncFromHistory()
    }

    public func findAndReplace(field: TagField?, find: String, replace: String, useRegex: Bool, caseSensitive: Bool) {
        let fieldsToEdit = field.map { [$0] } ?? visibleFields
        var deltas: [TagCellDelta] = []
        for row in targetRowsForBatch {
            for f in fieldsToEdit {
                let old = row.currentTags.value(for: f)
                let updated = TagCleanup.findAndReplace(in: old, find: find, replace: replace, useRegex: useRegex, caseSensitive: caseSensitive)
                if old != updated {
                    deltas.append(TagCellDelta(rowID: row.id, field: f, oldValue: old, newValue: updated))
                }
            }
        }
        history.apply(TagEditBatch(label: "Find & Replace", deltas: deltas))
        syncFromHistory()
    }

    public func applyPathToTags(pattern: String) {
        var deltas: [TagCellDelta] = []
        for row in targetRowsForBatch {
            let parsed = PatternEngine.parsePathToTags(url: row.url, pattern: pattern)
            for (field, newVal) in parsed {
                let old = row.currentTags.value(for: field)
                if old != newVal {
                    deltas.append(TagCellDelta(rowID: row.id, field: field, oldValue: old, newValue: newVal))
                }
            }
        }
        history.apply(TagEditBatch(label: "Path → Tags", deltas: deltas))
        syncFromHistory()
    }

    public func executeRenameOrOrganize(previewItems: [RenamePreviewItem]) {
        let fm = FileManager.default
        var moved = 0
        for item in previewItems where !item.hasConflict && item.sourceURL.standardizedFileURL != item.targetURL.standardizedFileURL {
            do {
                try fm.createDirectory(at: item.targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: item.sourceURL, to: item.targetURL)
                history.updateURL(rowID: item.id, newURL: item.targetURL)
                moved += 1
            } catch {
                statusMessage = "Rename failed for \(item.sourceURL.lastPathComponent): \(error.localizedDescription)"
            }
        }
        syncFromHistory()
        statusMessage = "Renamed/moved \(moved) file(s)"
    }

    public func applyCleanup(
        fields: [TagField],
        fixEncoding: LegacyTextEncoding?,
        transliterate: Bool,
        caseStyle: TagCaseStyle?,
        normalizeWhitespace: Bool,
        stripChars: String
    ) {
        var deltas: [TagCellDelta] = []
        for row in targetRowsForBatch {
            for f in fields {
                let old = row.currentTags.value(for: f)
                guard !old.isEmpty else { continue }
                var val = old
                if let enc = fixEncoding {
                    val = TagCleanup.fixLegacyEncoding(val, sourceEncoding: enc)
                }
                if transliterate {
                    val = TagCleanup.transliterateToLatin(val)
                }
                if let style = caseStyle {
                    val = TagCleanup.changeCase(val, style: style)
                }
                if normalizeWhitespace {
                    val = TagCleanup.normalizeWhitespace(val)
                }
                if !stripChars.isEmpty {
                    val = TagCleanup.stripCharacters(val, characters: stripChars)
                }
                if val != old {
                    deltas.append(TagCellDelta(rowID: row.id, field: f, oldValue: old, newValue: val))
                }
            }
        }
        history.apply(TagEditBatch(label: "Cleanup Tags", deltas: deltas))
        syncFromHistory()
    }

    public func copySelectionAsTSV() {
        let targets = targetRowsForBatch
        let header = visibleFields.map(\.displayName).joined(separator: "\t")
        let body = targets.map { row in
            visibleFields.map { row.currentTags.value(for: $0) }.joined(separator: "\t")
        }
        let tsv = ([header] + body).joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(tsv, forType: .string)
        statusMessage = "Copied \(targets.count) row(s) as TSV"
    }

    public func pasteTSVFromClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else { return }
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: true)
        guard !lines.isEmpty else { return }
        let targets = targetRowsForBatch
        var deltas: [TagCellDelta] = []

        for (rIdx, row) in targets.enumerated() {
            let lineIdx = min(rIdx, lines.count - 1)
            let sep: Character = lines[lineIdx].contains("\t") ? "\t" : ","
            let cols = lines[lineIdx].split(separator: sep, omittingEmptySubsequences: false).map(String.init)
            for (cIdx, val) in cols.enumerated() where cIdx < visibleFields.count {
                let f = visibleFields[cIdx]
                let old = row.currentTags.value(for: f)
                if old != val {
                    deltas.append(TagCellDelta(rowID: row.id, field: f, oldValue: old, newValue: val))
                }
            }
        }
        history.apply(TagEditBatch(label: "Paste Spreadsheet", deltas: deltas))
        syncFromHistory()
    }

    public func importFromMusicApp() {
        do {
            let urls = targetRowsForBatch.map(\.url)
            let imported = try MusicLibraryImporter.importTags(for: urls)
            var deltas: [TagCellDelta] = []
            var artChanges: [(UUID, [ArtworkItem], [ArtworkItem])] = []
            for row in targetRowsForBatch {
                guard let rec = imported[row.url] else { continue }
                for field in TagField.allCases {
                    let newVal = rec.value(for: field)
                    if !newVal.isEmpty {
                        let old = row.currentTags.value(for: field)
                        if old != newVal {
                            deltas.append(TagCellDelta(rowID: row.id, field: field, oldValue: old, newValue: newVal))
                        }
                    }
                }
                if !rec.artworks.isEmpty {
                    artChanges.append((row.id, row.currentTags.artworks, rec.artworks))
                }
            }
            history.apply(TagEditBatch(label: "Import from Music", deltas: deltas, artworkChanges: artChanges))
            syncFromHistory()
            statusMessage = "Matched \(imported.count) file(s) in Music library"
        } catch {
            statusMessage = "Music import error: \(error.localizedDescription)"
        }
    }

    public func sortBy(field: TagField?, ascending: Bool) {
        let sorted = rows.sorted { a, b in
            let va = field.map { a.currentTags.value(for: $0) } ?? a.url.lastPathComponent
            let vb = field.map { b.currentTags.value(for: $0) } ?? b.url.lastPathComponent
            let cmp = va.localizedStandardCompare(vb)
            return ascending ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
        }
        history.replaceRows(sorted)
        syncFromHistory()
    }

    public func setArtwork(_ artworks: [ArtworkItem]) {
        let ids = targetRowsForBatch.map(\.id)
        history.setArtworks(artworks, for: ids)
        syncFromHistory()
    }

    public func applyLookupCandidate(_ candidateTags: TagRecord, fields: Set<TagField>, includeArtwork: Bool, to rowID: UUID) {
        guard let row = rows.first(where: { $0.id == rowID }) else { return }
        var deltas: [TagCellDelta] = []
        for f in fields {
            let newVal = candidateTags.value(for: f)
            let old = row.currentTags.value(for: f)
            if !newVal.isEmpty && old != newVal {
                deltas.append(TagCellDelta(rowID: rowID, field: f, oldValue: old, newValue: newVal))
            }
        }
        var artChanges: [(UUID, [ArtworkItem], [ArtworkItem])] = []
        if includeArtwork && !candidateTags.artworks.isEmpty {
            artChanges.append((rowID, row.currentTags.artworks, candidateTags.artworks))
        }
        history.apply(TagEditBatch(label: "Online Lookup", deltas: deltas, artworkChanges: artChanges))
        syncFromHistory()
    }
}
