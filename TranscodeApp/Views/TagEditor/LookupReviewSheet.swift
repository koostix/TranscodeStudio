import AppKit
import SwiftUI
import TranscodeCore

struct LookupReviewSheet: View {
    let viewModel: TagEditorViewModel
    let targetRow: TagFileRow
    @Environment(\.dismiss) private var dismiss

    @State private var isLoading = true
    @State private var candidates: [LookupMatchCandidate] = []
    @State private var selectedCandidateID: UUID?
    @State private var selectedFields: Set<TagField> = [
        .title, .artist, .album, .albumArtist, .date, .trackNumber, .trackTotal, .genre, .isrc,
        .musicBrainzTrackID, .musicBrainzAlbumID, .musicBrainzArtistID, .musicBrainzReleaseGroupID
    ]
    @State private var includeArtwork = true
    @State private var errorMessage: String?

    private var activeCandidate: LookupMatchCandidate? {
        candidates.first { $0.id == selectedCandidateID } ?? candidates.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Online Tag Lookup")
                        .font(.title3.bold())
                    Text(targetRow.url.lastPathComponent)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close") { dismiss() }
            }

            if isLoading {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Querying AcoustID / MusicBrainz / Cover Art Archive…")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 240)
            } else if let errorMessage {
                ContentUnavailableView("Lookup Failed", systemImage: "exclamationmark.triangle", description: Text(errorMessage))
                    .frame(minHeight: 220)
            } else if candidates.isEmpty {
                ContentUnavailableView("No Matches Found", systemImage: "magnifyingglass", description: Text("Try filling Artist/Title or configuring an AcoustID API key in Settings > Lookup Accounts."))
                    .frame(minHeight: 220)
            } else {
                Picker("Match Candidate", selection: $selectedCandidateID) {
                    ForEach(candidates) { cand in
                        Text("\(cand.source) (\(Int((cand.confidence * 100).rounded()))%) — \(cand.proposedTags.title ?? "") • \(cand.proposedTags.artist ?? "")")
                            .tag(Optional(cand.id))
                    }
                }

                if let cand = activeCandidate {
                    HStack(alignment: .top, spacing: 16) {
                        ScrollView {
                            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                                GridRow {
                                    Text("Apply").font(.caption.bold())
                                    Text("Field").font(.caption.bold())
                                    Text("Current").font(.caption.bold())
                                    Text("Proposed").font(.caption.bold())
                                }
                                Divider()
                                ForEach(diffFields(for: cand)) { field in
                                    let cur = targetRow.currentTags.value(for: field)
                                    let prop = cand.proposedTags.value(for: field)
                                    GridRow {
                                        Toggle("", isOn: Binding(
                                            get: { selectedFields.contains(field) },
                                            set: { on in
                                                if on { selectedFields.insert(field) }
                                                else { selectedFields.remove(field) }
                                            }
                                        ))
                                        .labelsHidden()
                                        .disabled(prop.isEmpty)

                                        Text(field.displayName)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Text(cur.isEmpty ? "—" : cur)
                                            .font(.caption)
                                            .lineLimit(1)
                                        Text(prop.isEmpty ? "—" : prop)
                                            .font(.caption)
                                            .foregroundStyle(prop.isEmpty ? Color.secondary : (cur == prop ? Color.primary : Color.blue))
                                            .lineLimit(1)
                                    }
                                }
                            }
                            .padding(6)
                        }
                        .frame(maxHeight: 280)

                        if let art = cand.proposedTags.artworks.first, let nsImg = NSImage(data: art.data) {
                            VStack(spacing: 6) {
                                Image(nsImage: nsImg)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 140, height: 140)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                Toggle("Apply Artwork", isOn: $includeArtwork)
                                    .font(.caption)
                            }
                        }
                    }

                    HStack {
                        Text("Confidence: \(Int((cand.confidence * 100).rounded()))% • Source: \(cand.source)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Cancel") { dismiss() }
                        Button("Apply Selected Fields") {
                            viewModel.applyLookupCandidate(
                                cand.proposedTags,
                                fields: selectedFields,
                                includeArtwork: includeArtwork,
                                to: targetRow.id
                            )
                            dismiss()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 720)
        .task {
            await performLookup()
        }
    }

    private func diffFields(for cand: LookupMatchCandidate) -> [TagField] {
        TagField.allCases.filter { field in
            !targetRow.currentTags.value(for: field).isEmpty || !cand.proposedTags.value(for: field).isEmpty
        }
    }

    private func performLookup() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let service = OnlineLookupService()
            let results = try await service.lookup(fileURL: targetRow.url, existingTags: targetRow.currentTags)
            candidates = results
            selectedCandidateID = results.first?.id
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
