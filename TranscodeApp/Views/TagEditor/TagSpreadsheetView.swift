import AppKit
import SwiftUI
import TranscodeCore

struct TagSpreadsheetView: NSViewRepresentable {
    let viewModel: TagEditorViewModel

    func makeCoordinator() -> Coordinator {
        Coordinator(viewModel: viewModel)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true

        let tableView = NSTableView()
        tableView.style = .plain
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsMultipleSelection = true
        tableView.allowsColumnReordering = true
        tableView.allowsColumnResizing = true
        tableView.columnAutoresizingStyle = .noColumnAutoresizing
        tableView.gridStyleMask = [.solidVerticalGridLineMask, .solidHorizontalGridLineMask]
        tableView.rowHeight = 24
        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator

        context.coordinator.tableView = tableView
        context.coordinator.syncColumns()

        scrollView.documentView = tableView
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.viewModel = viewModel
        context.coordinator.syncColumns()
        context.coordinator.tableView?.reloadData()
        context.coordinator.syncSelectionFromModel()
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
        var viewModel: TagEditorViewModel
        weak var tableView: NSTableView?
        private var isSyncingSelection = false
        private var lastSortField: String?
        private var lastSortAscending = true

        init(viewModel: TagEditorViewModel) {
            self.viewModel = viewModel
        }

        func syncColumns() {
            guard let tableView else { return }
            let desiredIDs = ["__file__"] + viewModel.visibleFields.map(\.rawValue)
            let currentIDs = tableView.tableColumns.map { $0.identifier.rawValue }
            guard currentIDs != desiredIDs else { return }

            for col in tableView.tableColumns {
                tableView.removeTableColumn(col)
            }

            let fileCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("__file__"))
            fileCol.title = "File"
            fileCol.width = 180
            fileCol.minWidth = 100
            fileCol.sortDescriptorPrototype = NSSortDescriptor(key: "__file__", ascending: true)
            tableView.addTableColumn(fileCol)

            for field in viewModel.visibleFields {
                let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(field.rawValue))
                col.title = field.displayName
                col.width = (field == .trackNumber || field == .discNumber || field == .bpm) ? 70 : 140
                col.minWidth = 55
                col.sortDescriptorPrototype = NSSortDescriptor(key: field.rawValue, ascending: true)
                tableView.addTableColumn(col)
            }
        }

        func syncSelectionFromModel() {
            guard let tableView else { return }
            isSyncingSelection = true
            defer { isSyncingSelection = false }
            let indexSet = NSMutableIndexSet()
            for (idx, row) in viewModel.rows.enumerated() where viewModel.selectedRowIDs.contains(row.id) {
                indexSet.add(idx)
            }
            if tableView.selectedRowIndexes != indexSet as IndexSet {
                tableView.selectRowIndexes(indexSet as IndexSet, byExtendingSelection: false)
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            viewModel.rows.count
        }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            guard let first = tableView.sortDescriptors.first, let key = first.key else { return }
            lastSortField = key
            lastSortAscending = first.ascending
            let field = TagField(rawValue: key)
            viewModel.sortBy(field: field, ascending: first.ascending)
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isSyncingSelection, let tableView else { return }
            var ids = Set<UUID>()
            for idx in tableView.selectedRowIndexes where idx < viewModel.rows.count {
                ids.insert(viewModel.rows[idx].id)
            }
            viewModel.selectedRowIDs = ids
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let tableColumn, row < viewModel.rows.count else { return nil }
            let item = viewModel.rows[row]
            let colID = tableColumn.identifier.rawValue

            let cellID = NSUserInterfaceItemIdentifier("TagCell")
            let tf: NSTextField
            if let reused = tableView.makeView(withIdentifier: cellID, owner: nil) as? NSTextField {
                tf = reused
            } else {
                tf = NSTextField()
                tf.identifier = cellID
                tf.isBordered = false
                tf.drawsBackground = true
                tf.lineBreakMode = .byTruncatingTail
                tf.font = .systemFont(ofSize: 12)
                tf.delegate = self
            }

            if colID == "__file__" {
                tf.stringValue = item.url.lastPathComponent
                tf.isEditable = false
                tf.textColor = item.isDirty ? .systemOrange : .secondaryLabelColor
                tf.backgroundColor = .clear
            } else if let field = TagField(rawValue: colID) {
                tf.stringValue = item.currentTags.value(for: field)
                tf.isEditable = true
                tf.textColor = .labelColor
                let isDirty = viewModel.dirtyCells.contains(TagCellKey(rowID: item.id, field: field))
                tf.backgroundColor = isDirty ? NSColor.systemYellow.withAlphaComponent(0.22) : .clear
            }

            return tf
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            guard let tf = obj.object as? NSTextField, let tableView else { return }
            let row = tableView.row(for: tf)
            let col = tableView.column(for: tf)
            guard row >= 0, row < viewModel.rows.count, col >= 0, col < tableView.tableColumns.count else { return }
            let colID = tableView.tableColumns[col].identifier.rawValue
            guard let field = TagField(rawValue: colID) else { return }
            let rowID = viewModel.rows[row].id
            viewModel.setCellValue(tf.stringValue, rowID: rowID, field: field)
        }
    }
}
