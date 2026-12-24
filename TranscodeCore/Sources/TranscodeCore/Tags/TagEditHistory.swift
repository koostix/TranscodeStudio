import Foundation

public struct TagCellKey: Hashable, Sendable {
    public let rowID: UUID
    public let field: TagField

    public init(rowID: UUID, field: TagField) {
        self.rowID = rowID
        self.field = field
    }
}

public struct TagFileRow: Identifiable, Sendable, Equatable {
    public let id: UUID
    public var url: URL
    public var savedTags: TagRecord
    public var currentTags: TagRecord

    public init(id: UUID = UUID(), url: URL, tags: TagRecord) {
        self.id = id
        self.url = url
        self.savedTags = tags
        self.currentTags = tags
    }

    public var isDirty: Bool {
        savedTags != currentTags
    }
}

public struct TagCellDelta: Sendable, Equatable {
    public let rowID: UUID
    public let field: TagField
    public let oldValue: String
    public let newValue: String

    public init(rowID: UUID, field: TagField, oldValue: String, newValue: String) {
        self.rowID = rowID
        self.field = field
        self.oldValue = oldValue
        self.newValue = newValue
    }
}

public struct TagEditBatch: Sendable, Equatable {
    public let label: String
    public let deltas: [TagCellDelta]
    public let artworkChanges: [(rowID: UUID, oldArtworks: [ArtworkItem], newArtworks: [ArtworkItem])]

    public init(
        label: String,
        deltas: [TagCellDelta] = [],
        artworkChanges: [(rowID: UUID, oldArtworks: [ArtworkItem], newArtworks: [ArtworkItem])] = []
    ) {
        self.label = label
        self.deltas = deltas
        self.artworkChanges = artworkChanges
    }

    public static func == (lhs: TagEditBatch, rhs: TagEditBatch) -> Bool {
        lhs.label == rhs.label && lhs.deltas == rhs.deltas && lhs.artworkChanges.count == rhs.artworkChanges.count
    }
}

/// Manages staged tag rows, per-cell dirty tracking, and full undo/redo history.
/// Nothing is written to disk until `markSaved` / `TagService.write` is explicitly invoked.
public final class TagEditHistory {
    public private(set) var rows: [TagFileRow] = []
    public private(set) var undoStack: [TagEditBatch] = []
    public private(set) var redoStack: [TagEditBatch] = []

    public init(rows: [TagFileRow] = []) {
        self.rows = rows
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public var dirtyCellKeys: Set<TagCellKey> {
        var set = Set<TagCellKey>()
        for row in rows {
            for field in TagField.allCases {
                if row.currentTags.value(for: field) != row.savedTags.value(for: field) {
                    set.insert(TagCellKey(rowID: row.id, field: field))
                }
            }
        }
        return set
    }

    public var dirtyRows: [TagFileRow] {
        rows.filter(\.isDirty)
    }

    public func replaceRows(_ newRows: [TagFileRow]) {
        rows = newRows
        undoStack.removeAll()
        redoStack.removeAll()
    }

    public func appendRows(_ newRows: [TagFileRow]) {
        let existing = Set(rows.map { $0.url.standardizedFileURL })
        for r in newRows where !existing.contains(r.url.standardizedFileURL) {
            rows.append(r)
        }
    }

    public func updateURL(rowID: UUID, newURL: URL) {
        if let idx = rows.firstIndex(where: { $0.id == rowID }) {
            rows[idx].url = newURL
        }
    }

    public func apply(_ batch: TagEditBatch) {
        guard !batch.deltas.isEmpty || !batch.artworkChanges.isEmpty else { return }
        for d in batch.deltas {
            if let idx = rows.firstIndex(where: { $0.id == d.rowID }) {
                rows[idx].currentTags.setValue(d.newValue, for: d.field)
            }
        }
        for art in batch.artworkChanges {
            if let idx = rows.firstIndex(where: { $0.id == art.rowID }) {
                rows[idx].currentTags.artworks = art.newArtworks
            }
        }
        undoStack.append(batch)
        redoStack.removeAll()
    }

    public func setValue(_ newValue: String, rowID: UUID, field: TagField, label: String = "Edit") {
        guard let idx = rows.firstIndex(where: { $0.id == rowID }) else { return }
        let old = rows[idx].currentTags.value(for: field)
        guard old != newValue else { return }
        apply(TagEditBatch(label: label, deltas: [TagCellDelta(rowID: rowID, field: field, oldValue: old, newValue: newValue)]))
    }

    public func setArtworks(_ artworks: [ArtworkItem], for rowIDs: [UUID], label: String = "Update Artwork") {
        var changes: [(UUID, [ArtworkItem], [ArtworkItem])] = []
        for id in rowIDs {
            if let idx = rows.firstIndex(where: { $0.id == id }) {
                changes.append((id, rows[idx].currentTags.artworks, artworks))
            }
        }
        apply(TagEditBatch(label: label, artworkChanges: changes))
    }

    @discardableResult
    public func undo() -> Bool {
        guard let last = undoStack.popLast() else { return false }
        for d in last.deltas.reversed() {
            if let idx = rows.firstIndex(where: { $0.id == d.rowID }) {
                rows[idx].currentTags.setValue(d.oldValue, for: d.field)
            }
        }
        for art in last.artworkChanges.reversed() {
            if let idx = rows.firstIndex(where: { $0.id == art.rowID }) {
                rows[idx].currentTags.artworks = art.oldArtworks
            }
        }
        redoStack.append(last)
        return true
    }

    @discardableResult
    public func redo() -> Bool {
        guard let next = redoStack.popLast() else { return false }
        for d in next.deltas {
            if let idx = rows.firstIndex(where: { $0.id == d.rowID }) {
                rows[idx].currentTags.setValue(d.newValue, for: d.field)
            }
        }
        for art in next.artworkChanges {
            if let idx = rows.firstIndex(where: { $0.id == art.rowID }) {
                rows[idx].currentTags.artworks = art.newArtworks
            }
        }
        undoStack.append(next)
        return true
    }

    public func revertAllUnsaved() {
        for idx in rows.indices {
            rows[idx].currentTags = rows[idx].savedTags
        }
        undoStack.removeAll()
        redoStack.removeAll()
    }

    public func markSaved(rowIDs: [UUID]) {
        let idSet = Set(rowIDs)
        for idx in rows.indices where idSet.contains(rows[idx].id) {
            rows[idx].savedTags = rows[idx].currentTags
        }
    }
}
