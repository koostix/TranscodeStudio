import AppKit
import SwiftUI
import TranscodeCore

struct InspectorView: View {
    @Environment(AppState.self) private var appState
    @State private var showMoreFormats = false

    private var primaryFormat: FormatSettings {
        appState.activePreset.outputs.first?.formatSettings ?? FormatSettings()
    }

    private func updatePrimaryFormat(_ mutate: (inout FormatSettings) -> Void) {
        var updated = appState.activePreset
        if updated.outputs.isEmpty {
            var fmt = FormatSettings()
            mutate(&fmt)
            updated.outputs = [OutputTarget(formatSettings: fmt)]
        } else {
            mutate(&updated.outputs[0].formatSettings)
            updated.outputs[0].label = updated.outputs[0].formatSettings.format.displayName
        }
        appState.activePreset = updated
    }

    var body: some View {
        @Bindable var state = appState
        Form {
            if state.activePreset.outputs.count > 1 {
                Section("Multi-Output Preset") {
                    Text("\(state.activePreset.outputs.count) outputs per source (decode once, encode \(state.activePreset.outputs.count)×):")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(state.activePreset.outputs) { target in
                        Label(target.label, systemImage: "arrow.right.doc.on.clipboard")
                            .font(.caption)
                    }
                }
            }

            Section("Format") {
                Picker("Output", selection: Binding(
                    get: { primaryFormat.format },
                    set: { newFormat in
                        updatePrimaryFormat { $0.format = newFormat }
                    }
                )) {
                    ForEach(OutputFormat.allCases.filter(\.isCoreFormat)) { fmt in
                        Text(fmt.displayName).tag(fmt)
                    }
                    if !primaryFormat.format.isCoreFormat {
                        Text(primaryFormat.format.displayName).tag(primaryFormat.format)
                    }
                }

                DisclosureGroup("More formats", isExpanded: $showMoreFormats) {
                    ForEach(OutputFormat.allCases.filter { !$0.isCoreFormat }) { fmt in
                        Button(fmt.displayName) {
                            updatePrimaryFormat { $0.format = fmt }
                        }
                        .buttonStyle(.borderless)
                    }
                }

                Toggle("Automatic Mode", isOn: Binding(
                    get: { primaryFormat.automaticMode },
                    set: { auto in updatePrimaryFormat { $0.automaticMode = auto } }
                ))
                Text("Inspects each source and avoids pointless upsampling, bit-depth inflation, or remixing.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if !primaryFormat.automaticMode {
                    customFormatControls
                }
            }

            Section("Effects") {
                Toggle("1. Trim Silence (Start & End)", isOn: $state.activePreset.effects.trimSilenceEnabled)
                if state.activePreset.effects.trimSilenceEnabled {
                    HStack {
                        Text("Threshold")
                        Spacer()
                        Text(String(format: "%.0f dBFS", state.activePreset.effects.trimThresholdDB))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $state.activePreset.effects.trimThresholdDB, in: -95...(-15), step: 1)
                        .accessibilityLabel("Silence trim threshold")
                        .accessibilityValue("\(Int(state.activePreset.effects.trimThresholdDB)) dBFS")
                }

                Toggle("2. Duration Limit", isOn: $state.activePreset.effects.durationLimitEnabled)
                if state.activePreset.effects.durationLimitEnabled {
                    Stepper(
                        "Keep first \(Int(state.activePreset.effects.durationLimitSeconds))s",
                        value: $state.activePreset.effects.durationLimitSeconds,
                        in: 1...3600,
                        step: 5
                    )
                }

                Toggle("3. Volume Adjust", isOn: $state.activePreset.effects.volumeAdjustEnabled)
                if state.activePreset.effects.volumeAdjustEnabled {
                    HStack {
                        Text("Gain")
                        Spacer()
                        Text(String(format: "%+.1f dB", state.activePreset.effects.volumeAdjustDB))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $state.activePreset.effects.volumeAdjustDB, in: -24...24, step: 0.5)
                    Toggle("Adjust MP3→MP3 without re-encoding", isOn: $state.activePreset.effects.losslessMP3GainWhenEligible)
                        .font(.caption)
                }

                Toggle("4. Auto Volume Control (Voice)", isOn: $state.activePreset.effects.autoVolumeEnabled)
                if state.activePreset.effects.autoVolumeEnabled {
                    Picker("Leveler", selection: $state.activePreset.effects.autoVolumeMode) {
                        Text("Dynamic (Podcast / Dialogue)").tag(AutoVolumeMode.dynaudnorm)
                        Text("Speech Normalizer").tag(AutoVolumeMode.speechnorm)
                    }
                }

                Picker("5. Normalization", selection: $state.activePreset.effects.normalizationMode) {
                    ForEach(NormalizationMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                if state.activePreset.effects.normalizationMode == .peak {
                    HStack {
                        Text("Peak Target")
                        Spacer()
                        Text(String(format: "%.1f dBFS", state.activePreset.effects.peakTargetDBFS))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $state.activePreset.effects.peakTargetDBFS, in: -20...0, step: 0.5)
                } else if state.activePreset.effects.normalizationMode == .loudnessEBU || state.activePreset.effects.normalizationMode == .albumLoudness {
                    HStack {
                        Text("Target LUFS")
                        Spacer()
                        Text(String(format: "%.0f LUFS", state.activePreset.effects.lufsTarget))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $state.activePreset.effects.lufsTarget, in: -25...(-5), step: 1)
                        .accessibilityLabel("Target loudness in LUFS")
                        .accessibilityValue("\(Int(state.activePreset.effects.lufsTarget)) LUFS")
                    HStack(spacing: 6) {
                        ForEach([-14, -16, -18, -23], id: \.self) { pick in
                            Button("\(pick)") {
                                state.activePreset.effects.lufsTarget = Double(pick)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                    HStack {
                        Text("True-Peak Ceiling")
                        Spacer()
                        Text(String(format: "%.1f dBTP", state.activePreset.effects.truePeakCeilingDBTP))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $state.activePreset.effects.truePeakCeilingDBTP, in: -6...0, step: 0.5)
                        .accessibilityLabel("True-peak ceiling")
                        .accessibilityValue(String(format: "%.1f dBTP", state.activePreset.effects.truePeakCeilingDBTP))
                }

                Toggle("6. True-Peak Limiter", isOn: $state.activePreset.effects.limiterEnabled)
                if state.activePreset.effects.limiterEnabled {
                    HStack {
                        Text("Ceiling")
                        Spacer()
                        Text(String(format: "%.1f dBTP", state.activePreset.effects.limiterCeilingDBTP))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $state.activePreset.effects.limiterCeilingDBTP, in: -6...0, step: 0.5)
                }

                Toggle("7. Click / Peak Smoothing", isOn: $state.activePreset.effects.declickEnabled)

                Toggle("8a. Fade-In", isOn: $state.activePreset.effects.fadeInEnabled)
                if state.activePreset.effects.fadeInEnabled {
                    Slider(value: $state.activePreset.effects.fadeInSeconds, in: 0.1...10.0, step: 0.1) {
                        Text("In: \(String(format: "%.1fs", state.activePreset.effects.fadeInSeconds))")
                    }
                }
                Toggle("8b. Fade-Out", isOn: $state.activePreset.effects.fadeOutEnabled)
                if state.activePreset.effects.fadeOutEnabled {
                    Slider(value: $state.activePreset.effects.fadeOutSeconds, in: 0.1...10.0, step: 0.1) {
                        Text("Out: \(String(format: "%.1fs", state.activePreset.effects.fadeOutSeconds))")
                    }
                }
                if state.activePreset.effects.fadeInEnabled || state.activePreset.effects.fadeOutEnabled {
                    Picker("Fade Curve", selection: $state.activePreset.effects.fadeCurve) {
                        ForEach(FadeCurve.allCases, id: \.self) { curve in
                            Text(curve.displayName).tag(curve)
                        }
                    }
                }
            }

            Section("Tags") {
                Toggle("Transfer Tags", isOn: $state.activePreset.tags.transferTags)
                Toggle("Copy Embedded Cover Art", isOn: $state.activePreset.tags.copyEmbeddedArtwork)
                Toggle("Copy Sidecar cover.jpg / folder.jpg", isOn: $state.activePreset.tags.copySidecarArtwork)
                Toggle("Copy Sidecar .lrc Lyrics", isOn: $state.activePreset.tags.copySidecarLyrics)
                Toggle("Open Outputs in Tag Editor After Batch", isOn: $state.activePreset.tags.openInTagEditorAfterBatch)
            }

            Section("Destination") {
                Picker("Save To", selection: $state.activePreset.destination.mode) {
                    Text("Custom Folder").tag(DestinationMode.customFolder)
                    Text("Same Folder as Source").tag(DestinationMode.sameAsSource)
                }
                if state.activePreset.destination.mode == .customFolder {
                    HStack {
                        Text(state.activePreset.destination.customFolderURL?.lastPathComponent ?? "Choose…")
                            .lineLimit(1)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Choose…") {
                            chooseDestinationFolder()
                        }
                    }
                    Toggle("Replicate Source Folder Structure", isOn: $state.activePreset.destination.replicateFolderStructure)
                }
                Picker("If File Exists", selection: $state.activePreset.destination.collisionPolicy) {
                    ForEach(CollisionPolicy.allCases, id: \.self) { policy in
                        Text(policy.displayName).tag(policy)
                    }
                }
                TextField("Filename Template (optional)", text: Binding(
                    get: { state.activePreset.destination.filenameTemplate ?? "" },
                    set: { state.activePreset.destination.filenameTemplate = $0.isEmpty ? nil : $0 }
                ))
                TextField("Add Outputs to Music Playlist (optional)", text: Binding(
                    get: { state.activePreset.destination.addToMusicPlaylistName ?? "" },
                    set: { state.activePreset.destination.addToMusicPlaylistName = $0.isEmpty ? nil : $0 }
                ))
                Toggle("Preserve Creation/Modification Dates", isOn: $state.activePreset.destination.preserveFileDates)
                Toggle("Move Originals to Trash (only after verified)", isOn: $state.activePreset.destination.moveOriginalsToTrashAfterVerification)
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private var customFormatControls: some View {
        // Common Sample Rate & Channels & Dither
        Picker("Sample Rate", selection: Binding(
            get: { primaryFormat.sampleRate },
            set: { sr in updatePrimaryFormat { $0.sampleRate = sr } }
        )) {
            Text("As Source").tag(SampleRateSetting.asSource)
            ForEach(SampleRateSetting.standardRates, id: \.self) { rate in
                if primaryFormat.format != .mp3 || rate <= 48000 {
                    Text(SampleRateSetting.hz(rate).displayLabel).tag(SampleRateSetting.hz(rate))
                }
            }
        }

        Picker("Channels", selection: Binding(
            get: { primaryFormat.channels },
            set: { ch in updatePrimaryFormat { $0.channels = ch } }
        )) {
            ForEach(ChannelSetting.allCases, id: \.self) { ch in
                Text(ch.displayName).tag(ch)
            }
        }

        Picker("Dither (Bit-Depth Down)", selection: Binding(
            get: { primaryFormat.ditherMode },
            set: { d in updatePrimaryFormat { $0.ditherMode = d } }
        )) {
            ForEach(DitherMode.allCases, id: \.self) { mode in
                Text(mode.displayName).tag(mode)
            }
        }

        switch primaryFormat.format {
        case .mp3:
            mp3Controls
        case .wav:
            wavControls
        case .aiff:
            Picker("AIFF Variant", selection: Binding(
                get: { primaryFormat.aiff.codec },
                set: { c in updatePrimaryFormat { $0.aiff.codec = c } }
            )) {
                ForEach(AIFFCodecVariant.allCases, id: \.self) { v in
                    Text(v.displayName).tag(v)
                }
            }
        case .flac:
            Stepper("Compression Level: \(primaryFormat.flac.compressionLevel)", value: Binding(
                get: { primaryFormat.flac.compressionLevel },
                set: { v in updatePrimaryFormat { $0.flac.compressionLevel = max(0, min(8, v)) } }
            ), in: 0...8)
            Picker("Bit Depth", selection: Binding(
                get: { primaryFormat.flac.bitDepth },
                set: { d in updatePrimaryFormat { $0.flac.bitDepth = d } }
            )) {
                Text("As Source").tag(FLACBitDepth.asSource)
                Text("16-bit").tag(FLACBitDepth.bits16)
                Text("24-bit").tag(FLACBitDepth.bits24)
            }
            Toggle("Verify After Encode", isOn: Binding(
                get: { primaryFormat.flac.verifyAfterEncode },
                set: { v in updatePrimaryFormat { $0.flac.verifyAfterEncode = v } }
            ))
        case .m4a:
            m4aControls
        case .opus, .vorbis, .caf:
            if primaryFormat.format != .caf {
                Stepper("Bitrate: \(primaryFormat.bonus.bitrateKbps) kbps", value: Binding(
                    get: { primaryFormat.bonus.bitrateKbps },
                    set: { b in updatePrimaryFormat { $0.bonus.bitrateKbps = b } }
                ), in: 32...320, step: 16)
            }
        }
    }

    @ViewBuilder
    private var mp3Controls: some View {
        Picker("Bitrate Mode", selection: Binding(
            get: { primaryFormat.mp3.bitrateMode },
            set: { m in updatePrimaryFormat { $0.mp3.bitrateMode = m } }
        )) {
            Text("VBR (Variable)").tag(MP3BitrateMode.vbr)
            Text("CBR (Constant)").tag(MP3BitrateMode.cbr)
            Text("ABR (Average)").tag(MP3BitrateMode.abr)
        }
        if primaryFormat.mp3.bitrateMode == .vbr {
            Stepper("VBR Quality: V\(primaryFormat.mp3.vbrQuality)", value: Binding(
                get: { primaryFormat.mp3.vbrQuality },
                set: { q in updatePrimaryFormat { $0.mp3.vbrQuality = max(0, min(9, q)) } }
            ), in: 0...9)
            Text("VBR V0 ≈ 245 kbps average, transparent for most listeners.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            Picker("Bitrate", selection: Binding(
                get: { primaryFormat.mp3.bitrateKbps },
                set: { b in updatePrimaryFormat { $0.mp3.bitrateKbps = b } }
            )) {
                ForEach([32, 64, 96, 128, 160, 192, 256, 320], id: \.self) { kbps in
                    Text("\(kbps) kbps").tag(kbps)
                }
            }
        }
        Picker("Channel Mode", selection: Binding(
            get: { primaryFormat.mp3.channelMode },
            set: { cm in updatePrimaryFormat { $0.mp3.channelMode = cm } }
        )) {
            Text("Auto").tag(MP3ChannelMode.auto)
            Text("Joint Stereo").tag(MP3ChannelMode.jointStereo)
            Text("Stereo").tag(MP3ChannelMode.stereo)
            Text("Dual Channel").tag(MP3ChannelMode.dualChannel)
            Text("Mono").tag(MP3ChannelMode.mono)
        }
        Toggle("CRC Error Protection", isOn: Binding(
            get: { primaryFormat.mp3.crcErrorProtection },
            set: { v in updatePrimaryFormat { $0.mp3.crcErrorProtection = v } }
        ))
        Picker("ID3v2 Version", selection: Binding(
            get: { primaryFormat.mp3.id3v2Version },
            set: { v in updatePrimaryFormat { $0.mp3.id3v2Version = v } }
        )) {
            Text("ID3v2.4 (UTF-8)").tag(ID3v2Version.v2_4)
            Text("ID3v2.3 (Legacy compat)").tag(ID3v2Version.v2_3)
        }
        Toggle("Also Write ID3v1", isOn: Binding(
            get: { primaryFormat.mp3.writeID3v1 },
            set: { v in updatePrimaryFormat { $0.mp3.writeID3v1 = v } }
        ))
    }

    @ViewBuilder
    private var wavControls: some View {
        Picker("WAV Codec", selection: Binding(
            get: { primaryFormat.wav.codec },
            set: { c in updatePrimaryFormat { $0.wav.codec = c } }
        )) {
            ForEach(WAVCodecVariant.allCases, id: \.self) { v in
                Text(v.displayName).tag(v)
            }
        }
        Toggle("Auto RF64 (> 4 GB)", isOn: Binding(
            get: { primaryFormat.wav.autoRF64 },
            set: { v in updatePrimaryFormat { $0.wav.autoRF64 = v } }
        ))
        Picker("Metadata Mode", selection: Binding(
            get: { primaryFormat.wav.metadataMode },
            set: { m in updatePrimaryFormat { $0.wav.metadataMode = m } }
        )) {
            ForEach(WAVMetadataMode.allCases, id: \.self) { m in
                Text(m.displayName).tag(m)
            }
        }
    }

    @ViewBuilder
    private var m4aControls: some View {
        Picker("Codec", selection: Binding(
            get: { primaryFormat.m4a.codec },
            set: { c in updatePrimaryFormat { $0.m4a.codec = c } }
        )) {
            ForEach(M4ACodec.allCases, id: \.self) { c in
                Text(c.displayName).tag(c)
            }
        }
        Picker("Container", selection: Binding(
            get: { primaryFormat.m4a.container },
            set: { c in updatePrimaryFormat { $0.m4a.container = c } }
        )) {
            ForEach(M4AContainerExtension.allCases, id: \.self) { c in
                Text(".\(c.rawValue)").tag(c)
            }
        }
        if primaryFormat.m4a.codec == .alac {
            Picker("ALAC Bit Depth", selection: Binding(
                get: { primaryFormat.m4a.alacBitDepth },
                set: { d in updatePrimaryFormat { $0.m4a.alacBitDepth = d } }
            )) {
                Text("As Source").tag(0)
                Text("16-bit").tag(16)
                Text("20-bit").tag(20)
                Text("24-bit").tag(24)
                Text("32-bit").tag(32)
            }
        } else {
            Picker("Rate Control", selection: Binding(
                get: { primaryFormat.m4a.rateMode },
                set: { m in updatePrimaryFormat { $0.m4a.rateMode = m } }
            )) {
                Text("VBR").tag(M4ARateMode.vbr)
                Text("ABR").tag(M4ARateMode.abr)
                Text("CBR").tag(M4ARateMode.cbr)
            }
            if primaryFormat.m4a.rateMode == .vbr {
                HStack {
                    Text("VBR Quality")
                    Spacer()
                    Text("\(primaryFormat.m4a.vbrQuality)/127")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Slider(value: Binding(
                    get: { Double(primaryFormat.m4a.vbrQuality) },
                    set: { v in updatePrimaryFormat { $0.m4a.vbrQuality = Int(v) } }
                ), in: 0...127, step: 1)
            } else {
                Picker("Bitrate", selection: Binding(
                    get: { primaryFormat.m4a.bitrateKbps },
                    set: { b in updatePrimaryFormat { $0.m4a.bitrateKbps = b } }
                )) {
                    ForEach([48, 64, 96, 128, 192, 256, 320], id: \.self) { kbps in
                        Text("\(kbps) kbps").tag(kbps)
                    }
                }
            }
        }
        if primaryFormat.m4a.container == .m4r {
            Toggle("Clamp Ringtone to 40s", isOn: Binding(
                get: { primaryFormat.m4a.clampRingtoneTo40s },
                set: { v in updatePrimaryFormat { $0.m4a.clampRingtoneTo40s = v } }
            ))
        }
        if primaryFormat.m4a.container == .m4b {
            Toggle("Preserve Chapter Markers", isOn: Binding(
                get: { primaryFormat.m4a.writeChaptersForM4B },
                set: { v in updatePrimaryFormat { $0.m4a.writeChaptersForM4B = v } }
            ))
        }
    }

    private func chooseDestinationFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Select Destination"
        if panel.runModal() == .OK, let url = panel.url {
            try? BookmarkStore.shared.saveBookmark(for: url, identifier: "customDestination")
            appState.activePreset.destination.customFolderURL = url
            appState.defaultOutputDirectory = url
        }
    }
}
