import Foundation

public struct MP3GainResult: Sendable, Equatable {
    public let framesModified: Int
    public let appliedSteps: Int
    public let appliedDB: Double
}

public enum MP3LosslessGainError: LocalizedError, Sendable {
    case invalidMP3File
    case noAudioFramesFound

    public var errorDescription: String? {
        switch self {
        case .invalidMP3File: return "File is not a valid MPEG Layer III (.mp3) stream."
        case .noAudioFramesFound: return "No MPEG Layer III frames found in file."
        }
    }
}

/// Pure-Swift lossless MPEG Layer III `global_gain` modifier (1.5 dB step resolution without re-encoding).
public enum MP3LosslessGain {
    public static let stepDB: Double = 1.505149978319906

    private static let bitratesMPEG1L3: [Int] = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0]
    private static let bitratesMPEG2L3: [Int] = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0]
    private static let sampleRatesMPEG1: [Int] = [44100, 48000, 32000, 0]
    private static let sampleRatesMPEG2: [Int] = [22050, 24000, 16000, 0]
    private static let sampleRatesMPEG25: [Int] = [11025, 12000, 8000, 0]

    public static func applyGain(
        from inputURL: URL,
        to outputURL: URL,
        gainDB: Double
    ) throws -> MP3GainResult {
        var data = try Data(contentsOf: inputURL)
        let steps = Int((gainDB / stepDB).rounded())
        let framesModified = try modifyFrames(in: &data, gainSteps: steps)
        guard framesModified > 0 else {
            throw MP3LosslessGainError.noAudioFramesFound
        }
        try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: outputURL, options: .atomic)
        return MP3GainResult(
            framesModified: framesModified,
            appliedSteps: steps,
            appliedDB: Double(steps) * stepDB
        )
    }

    public static func modifyFrames(in data: inout Data, gainSteps: Int) throws -> Int {
        var offset = 0
        // Skip ID3v2 header if present
        if data.count >= 10,
           data[0] == 0x49, data[1] == 0x44, data[2] == 0x33 { // "ID3"
            let s0 = Int(data[6] & 0x7F)
            let s1 = Int(data[7] & 0x7F)
            let s2 = Int(data[8] & 0x7F)
            let s3 = Int(data[9] & 0x7F)
            let tagSize = (s0 << 21) | (s1 << 14) | (s2 << 7) | s3
            offset = min(data.count, 10 + tagSize)
        }

        // Stop before trailing ID3v1 tag if present
        var endLimit = data.count
        if endLimit >= 128 {
            let tagStart = endLimit - 128
            if data[tagStart] == 0x54, data[tagStart + 1] == 0x41, data[tagStart + 2] == 0x47 { // "TAG"
                endLimit = tagStart
            }
        }

        var framesModified = 0

        while offset + 4 <= endLimit {
            let b0 = data[offset]
            let b1 = data[offset + 1]

            // Sync word: 11 bits set
            if b0 != 0xFF || (b1 & 0xE0) != 0xE0 {
                offset += 1
                continue
            }

            let b2 = data[offset + 2]
            let b3 = data[offset + 3]

            let versionID = (b1 >> 3) & 0x03 // 3 = MPEG1, 2 = MPEG2, 0 = MPEG2.5
            let layer = (b1 >> 1) & 0x03     // 1 = Layer III
            let crcAbsent = (b1 & 0x01) == 1
            let bitrateIdx = Int((b2 >> 4) & 0x0F)
            let srIdx = Int((b2 >> 2) & 0x03)
            let padding = Int((b2 >> 1) & 0x01)
            let channelMode = (b3 >> 6) & 0x03

            guard versionID != 1, layer == 1, bitrateIdx > 0, bitrateIdx < 15, srIdx < 3 else {
                offset += 1
                continue
            }

            let isMPEG1 = (versionID == 3)
            let bitrateKbps = isMPEG1 ? bitratesMPEG1L3[bitrateIdx] : bitratesMPEG2L3[bitrateIdx]
            let sampleRate: Int
            switch versionID {
            case 3: sampleRate = sampleRatesMPEG1[srIdx]
            case 2: sampleRate = sampleRatesMPEG2[srIdx]
            default: sampleRate = sampleRatesMPEG25[srIdx]
            }

            guard bitrateKbps > 0, sampleRate > 0 else {
                offset += 1
                continue
            }

            let frameLen = (isMPEG1 ? 144000 : 72000) * bitrateKbps / sampleRate + padding
            guard frameLen >= 21, offset + frameLen <= endLimit else {
                break
            }

            let crcBytes = crcAbsent ? 0 : 2
            let channels = (channelMode == 3) ? 1 : 2
            let sideInfoSize: Int = {
                if isMPEG1 { return channels == 1 ? 17 : 32 }
                else { return channels == 1 ? 9 : 17 }
            }()

            let sideInfoStart = offset + 4 + crcBytes
            guard sideInfoStart + sideInfoSize <= offset + frameLen else {
                offset += frameLen
                continue
            }

            // Skip Xing/Info/VBRI header frames if tagged as metadata frame? Actually modifying global_gain in silent Xing frame is harmless,
            // and skipping Info/Xing preserves exact encoder header bytes.
            let isXingOrInfo = data.count >= sideInfoStart + sideInfoSize + 4 && {
                let tagOff = sideInfoStart + sideInfoSize
                let s = String(bytes: data[tagOff..<(tagOff + 4)], encoding: .ascii)
                return s == "Xing" || s == "Info"
            }()

            if !isXingOrInfo && gainSteps != 0 {
                if isMPEG1 {
                    let headerBits = 9 + (channels == 1 ? 5 : 3) + (4 * channels)
                    let granuleCount = 2
                    for gr in 0..<granuleCount {
                        for ch in 0..<channels {
                            let idx = gr * channels + ch
                            // Each granule-channel block in MPEG1 is 59 bits; global_gain starts at +21 bits
                            let bitPos = headerBits + idx * 59 + 21
                            adjust8BitGain(in: &data, byteBase: sideInfoStart, bitOffset: bitPos, steps: gainSteps)
                        }
                    }
                } else {
                    let headerBits = 8 + (channels == 1 ? 1 : 2)
                    for ch in 0..<channels {
                        // Each channel block in MPEG2/2.5 is 63 bits; global_gain starts at +21 bits
                        let bitPos = headerBits + ch * 63 + 21
                        adjust8BitGain(in: &data, byteBase: sideInfoStart, bitOffset: bitPos, steps: gainSteps)
                    }
                }

                // Update CRC16 if protection bit == 0
                if !crcAbsent {
                    let crc = computeMPEGCRC16(
                        header2: data[offset + 2],
                        header3: data[offset + 3],
                        sideInfo: data[sideInfoStart..<(sideInfoStart + sideInfoSize)]
                    )
                    data[offset + 4] = UInt8((crc >> 8) & 0xFF)
                    data[offset + 5] = UInt8(crc & 0xFF)
                }
            }

            framesModified += 1
            offset += frameLen
        }

        return framesModified
    }

    private static func adjust8BitGain(in data: inout Data, byteBase: Int, bitOffset: Int, steps: Int) {
        let byteIdx = byteBase + (bitOffset / 8)
        let bitShift = bitOffset % 8
        guard byteIdx + 1 < data.count else { return }

        let current: Int
        if bitShift == 0 {
            current = Int(data[byteIdx])
        } else {
            let hi = Int(data[byteIdx]) << bitShift
            let lo = Int(data[byteIdx + 1]) >> (8 - bitShift)
            current = (hi | lo) & 0xFF
        }

        let updated = UInt8(max(0, min(255, current + steps)))

        if bitShift == 0 {
            data[byteIdx] = updated
        } else {
            let hiMask = UInt8(truncatingIfNeeded: 0xFF << (8 - bitShift))
            let loMask = UInt8(truncatingIfNeeded: 0xFF >> bitShift)
            data[byteIdx] = (data[byteIdx] & hiMask) | (updated >> bitShift)
            data[byteIdx + 1] = (data[byteIdx + 1] & loMask) | (updated << (8 - bitShift))
        }
    }

    private static func computeMPEGCRC16(header2: UInt8, header3: UInt8, sideInfo: Data) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        func feed(_ byte: UInt8) {
            crc ^= UInt16(byte) << 8
            for _ in 0..<8 {
                if (crc & 0x8000) != 0 {
                    crc = (crc << 1) ^ 0x8005
                } else {
                    crc <<= 1
                }
            }
        }
        feed(header2)
        feed(header3)
        for b in sideInfo {
            feed(b)
        }
        return crc
    }
}
