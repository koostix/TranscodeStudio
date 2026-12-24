import SwiftUI
import TranscodeCore

struct FindReplaceSheet: View {
    let viewModel: TagEditorViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var selectedField: TagField? = nil
    @State private var findText = ""
    @State private var replaceText = ""
    @State private var useRegex = false
    @State private var caseSensitive = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Find & Replace").font(.title3.bold())
            Picker("Scope", selection: $selectedField) {
                Text("All Visible Columns").tag(TagField?.none)
                ForEach(viewModel.visibleFields) { field in
                    Text(field.displayName).tag(TagField?.some(field))
                }
            }
            TextField("Find", text: $findText).textFieldStyle(.roundedBorder)
            TextField("Replace with", text: $replaceText).textFieldStyle(.roundedBorder)
            Toggle("Regular Expression", isOn: $useRegex)
            Toggle("Case Sensitive", isOn: $caseSensitive)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Replace All") {
                    viewModel.findAndReplace(
                        field: selectedField,
                        find: findText,
                        replace: replaceText,
                        useRegex: useRegex,
                        caseSensitive: caseSensitive
                    )
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(findText.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}

struct PatternSheet: View {
    enum Mode: String, CaseIterable {
        case pathToTags = "Path → Tags"
        case tagsToFilename = "Tags → Filename"
        case tagsToFolders = "Tags → Folders"
    }

    let viewModel: TagEditorViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var mode: Mode = .pathToTags
    @State private var pattern: String = "%artist%/%album%/%track% - %title%"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Tag & File Patterns").font(.title3.bold())
            Picker("Operation", selection: $mode) {
                ForEach(Mode.allCases, id: \.self) { m in
                    Text(m.rawValue).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: mode) { _, newMode in
                switch newMode {
                case .pathToTags: pattern = "%artist%/%album%/%track% - %title%"
                case .tagsToFilename: pattern = "%track% - %title%"
                case .tagsToFolders: pattern = "%albumartist%/%album%/%track% - %title%"
                }
            }

            TextField("Pattern", text: $pattern)
                .textFieldStyle(.roundedBorder)
                .font(.system(.body, design: .monospaced))
            Text("Tokens: %artist% %albumartist% %album% %title% %track% %disc% %genre% %date% %filename%")
                .font(.caption)
                .foregroundStyle(.secondary)

            GroupBox("Live Preview") {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        if mode == .pathToTags {
                            ForEach(viewModel.targetRowsForBatch.prefix(15)) { row in
                                let parsed = PatternEngine.parsePathToTags(url: row.url, pattern: pattern)
                                let desc = parsed.map { "\($0.key.displayName): \($0.value)" }.sorted().joined(separator: " | ")
                                Text("\(row.url.lastPathComponent) → \(desc.isEmpty ? "(no match)" : desc)")
                                    .font(.caption)
                            }
                        } else {
                            let preview = PatternEngine.previewRename(rows: Array(viewModel.targetRowsForBatch.prefix(20)), pattern: pattern)
                            ForEach(preview) { item in
                                HStack {
                                    Text(item.sourceURL.lastPathComponent).font(.caption)
                                    Image(systemName: "arrow.right").font(.caption2)
                                    Text(item.targetURL.path)
                                        .font(.caption)
                                        .foregroundStyle(item.hasConflict ? .red : .primary)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(4)
                }
                .frame(height: 180)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Apply") {
                    if mode == .pathToTags {
                        viewModel.applyPathToTags(pattern: pattern)
                    } else {
                        let items = PatternEngine.previewRename(rows: viewModel.targetRowsForBatch, pattern: pattern)
                        viewModel.executeRenameOrOrganize(previewItems: items)
                    }
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 600)
    }
}

struct CleanupSheet: View {
    let viewModel: TagEditorViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var fixEncoding = false
    @State private var encoding: LegacyTextEncoding = .windowsCP1251
    @State private var transliterate = false
    @State private var applyCase = false
    @State private var caseStyle: TagCaseStyle = .titleCase
    @State private var normalizeWhitespace = true
    @State private var stripChars = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Tag Cleanup Tools").font(.title3.bold())
            Toggle("Fix Mis-encoded Legacy Text", isOn: $fixEncoding)
            if fixEncoding {
                Picker("Source Encoding", selection: $encoding) {
                    ForEach(LegacyTextEncoding.allCases, id: \.self) { enc in
                        Text(enc.rawValue).tag(enc)
                    }
                }
            }
            Toggle("Transliterate Non-Latin Scripts to Latin", isOn: $transliterate)
            Toggle("Change Case", isOn: $applyCase)
            if applyCase {
                Picker("Case Style", selection: $caseStyle) {
                    ForEach(TagCaseStyle.allCases, id: \.self) { s in
                        Text(s.rawValue).tag(s)
                    }
                }
            }
            Toggle("Trim & Collapse Extra Whitespace", isOn: $normalizeWhitespace)
            TextField("Remove unwanted characters (optional)", text: $stripChars)
                .textFieldStyle(.roundedBorder)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Apply to Selection") {
                    viewModel.applyCleanup(
                        fields: [.title, .artist, .album, .albumArtist, .composer, .genre, .comment, .grouping],
                        fixEncoding: fixEncoding ? encoding : nil,
                        transliterate: transliterate,
                        caseStyle: applyCase ? caseStyle : nil,
                        normalizeWhitespace: normalizeWhitespace,
                        stripChars: stripChars
                    )
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 450)
    }
}

struct SwapFieldsSheet: View {
    let viewModel: TagEditorViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var fieldA: TagField = .artist
    @State private var fieldB: TagField = .title

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Swap Two Tag Fields").font(.title3.bold())
            Picker("First Field", selection: $fieldA) {
                ForEach(TagField.allCases) { f in Text(f.displayName).tag(f) }
            }
            Picker("Second Field", selection: $fieldB) {
                ForEach(TagField.allCases) { f in Text(f.displayName).tag(f) }
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Swap") {
                    viewModel.swapFields(fieldA, fieldB)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(fieldA == fieldB)
            }
        }
        .padding(20)
        .frame(width: 360)
    }
}
