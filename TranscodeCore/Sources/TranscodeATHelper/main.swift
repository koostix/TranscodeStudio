import AudioToolbox
import CoreFoundation
import Foundation

struct ATHelperRequest: Codable {
    enum Codec: String, Codable {
        case aacLC = "aac_lc"
        case heAACv1 = "he_aac_v1"
        case heAACv2 = "he_aac_v2"
        case alac = "alac"
    }

    enum RateMode: String, Codable {
        case cbr
        case abr
        case cvbr
        case vbr
    }

    enum Container: String, Codable {
        case m4a
        case mp4
        case m4r
        case m4b
    }

    let inputPath: String
    let outputPath: String
    let codec: Codec
    let container: Container
    let rateMode: RateMode
    let bitrateBps: UInt32?
    let vbrQuality: UInt32? // 0...127
    let alacBitDepth: UInt32? // 16, 20, 24, 32
    let sampleRate: Double?
    let channels: UInt32?
}

func fail(_ message: String, status: OSStatus = 0) -> Never {
    let detail = status != 0 ? " (OSStatus: \(status))" : ""
    fputs("transcode-at-helper error: \(message)\(detail)\n", stderr)
    exit(1)
}

func check(_ status: OSStatus, _ context: String) {
    if status != noErr {
        fail(context, status: status)
    }
}

func run() throws {
    let args = CommandLine.arguments
    guard let specIndex = args.firstIndex(of: "--spec"), specIndex + 1 < args.count else {
        fail("Usage: transcode-at-helper --spec <json-path-or-minus>")
    }
    let specArg = args[specIndex + 1]
    let specData: Data
    if specArg == "-" {
        specData = FileHandle.standardInput.readDataToEndOfFile()
    } else {
        specData = try Data(contentsOf: URL(fileURLWithPath: specArg))
    }

    let req = try JSONDecoder().decode(ATHelperRequest.self, from: specData)
    let inputURL = URL(fileURLWithPath: req.inputPath) as CFURL
    let outputURL = URL(fileURLWithPath: req.outputPath) as CFURL

    var inputFile: ExtAudioFileRef?
    check(ExtAudioFileOpenURL(inputURL, &inputFile), "ExtAudioFileOpenURL")
    guard let inFile = inputFile else { fail("Input ExtAudioFile nil") }
    defer { ExtAudioFileDispose(inFile) }

    var srcASBD = AudioStreamBasicDescription()
    var propSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    check(
        ExtAudioFileGetProperty(inFile, kExtAudioFileProperty_FileDataFormat, &propSize, &srcASBD),
        "Get input FileDataFormat"
    )

    let targetSampleRate = req.sampleRate ?? srcASBD.mSampleRate
    let targetChannels = req.channels ?? srcASBD.mChannelsPerFrame

    // Client PCM format (32-bit float interleaved or 32-bit int for ALAC 24/32)
    var clientASBD = AudioStreamBasicDescription()
    clientASBD.mSampleRate = targetSampleRate
    clientASBD.mFormatID = kAudioFormatLinearPCM
    clientASBD.mChannelsPerFrame = targetChannels
    clientASBD.mFramesPerPacket = 1

    if req.codec == .alac {
        let depth = req.alacBitDepth ?? max(16, min(32, srcASBD.mBitsPerChannel == 0 ? 16 : srcASBD.mBitsPerChannel))
        if depth <= 16 {
            clientASBD.mFormatFlags = kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked
            clientASBD.mBitsPerChannel = 16
            clientASBD.mBytesPerFrame = 2 * targetChannels
            clientASBD.mBytesPerPacket = 2 * targetChannels
        } else {
            clientASBD.mFormatFlags = kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked
            clientASBD.mBitsPerChannel = 32
            clientASBD.mBytesPerFrame = 4 * targetChannels
            clientASBD.mBytesPerPacket = 4 * targetChannels
        }
    } else {
        clientASBD.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked
        clientASBD.mBitsPerChannel = 32
        clientASBD.mBytesPerFrame = 4 * targetChannels
        clientASBD.mBytesPerPacket = 4 * targetChannels
    }

    // Output compressed ASBD
    var dstASBD = AudioStreamBasicDescription()
    dstASBD.mSampleRate = targetSampleRate
    dstASBD.mChannelsPerFrame = targetChannels

    switch req.codec {
    case .aacLC:
        dstASBD.mFormatID = kAudioFormatMPEG4AAC
        dstASBD.mFormatFlags = 0
        dstASBD.mFramesPerPacket = 0
    case .heAACv1:
        dstASBD.mFormatID = kAudioFormatMPEG4AAC_HE
        dstASBD.mFormatFlags = 0
        dstASBD.mFramesPerPacket = 0
    case .heAACv2:
        dstASBD.mFormatID = kAudioFormatMPEG4AAC_HE_V2
        dstASBD.mFormatFlags = 0
        dstASBD.mFramesPerPacket = 0
    case .alac:
        dstASBD.mFormatID = kAudioFormatAppleLossless
        dstASBD.mFramesPerPacket = 4096
        let depth = req.alacBitDepth ?? 16
        switch depth {
        case 16: dstASBD.mFormatFlags = UInt32(kAppleLosslessFormatFlag_16BitSourceData)
        case 20: dstASBD.mFormatFlags = UInt32(kAppleLosslessFormatFlag_20BitSourceData)
        case 24: dstASBD.mFormatFlags = UInt32(kAppleLosslessFormatFlag_24BitSourceData)
        case 32: dstASBD.mFormatFlags = UInt32(kAppleLosslessFormatFlag_32BitSourceData)
        default: dstASBD.mFormatFlags = UInt32(kAppleLosslessFormatFlag_16BitSourceData)
        }
    }

    let fileType: AudioFileTypeID = (req.container == .mp4) ? kAudioFileMPEG4Type : kAudioFileM4AType

    var outputFile: ExtAudioFileRef?
    check(
        ExtAudioFileCreateWithURL(
            outputURL,
            fileType,
            &dstASBD,
            nil,
            AudioFileFlags.eraseFile.rawValue,
            &outputFile
        ),
        "ExtAudioFileCreateWithURL"
    )
    guard let outFile = outputFile else { fail("Output ExtAudioFile nil") }
    defer { ExtAudioFileDispose(outFile) }

    // Set client data format on both ends
    let asbdSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    check(
        ExtAudioFileSetProperty(inFile, kExtAudioFileProperty_ClientDataFormat, asbdSize, &clientASBD),
        "Set input ClientDataFormat"
    )
    check(
        ExtAudioFileSetProperty(outFile, kExtAudioFileProperty_ClientDataFormat, asbdSize, &clientASBD),
        "Set output ClientDataFormat"
    )

    // Configure AudioConverter properties for AAC modes
    var converterRef: AudioConverterRef?
    var convSize = UInt32(MemoryLayout<AudioConverterRef?>.size)
    if ExtAudioFileGetProperty(outFile, kExtAudioFileProperty_AudioConverter, &convSize, &converterRef) == noErr,
       let converter = converterRef {
        var quality = kAudioConverterQuality_Max
        AudioConverterSetProperty(
            converter,
            kAudioConverterCodecQuality,
            UInt32(MemoryLayout<UInt32>.size),
            &quality
        )

        if req.codec != .alac {
            var mode: UInt32
            switch req.rateMode {
            case .cbr: mode = kAudioCodecBitRateControlMode_Constant
            case .abr: mode = kAudioCodecBitRateControlMode_LongTermAverage
            case .cvbr: mode = kAudioCodecBitRateControlMode_VariableConstrained
            case .vbr: mode = kAudioCodecBitRateControlMode_Variable
            }
            AudioConverterSetProperty(
                converter,
                kAudioCodecPropertyBitRateControlMode,
                UInt32(MemoryLayout<UInt32>.size),
                &mode
            )

            if req.rateMode == .vbr {
                var vbrQ = min(127, req.vbrQuality ?? 91)
                AudioConverterSetProperty(
                    converter,
                    kAudioCodecPropertySoundQualityForVBR,
                    UInt32(MemoryLayout<UInt32>.size),
                    &vbrQ
                )
            } else if var bps = req.bitrateBps {
                AudioConverterSetProperty(
                    converter,
                    kAudioConverterEncodeBitRate,
                    UInt32(MemoryLayout<UInt32>.size),
                    &bps
                )
            }
        }
    }

    // Stream frames in 16384-frame chunks
    let bufferFrames: UInt32 = 16384
    let byteCount = Int(bufferFrames * clientASBD.mBytesPerFrame)
    let rawBuffer = UnsafeMutableRawPointer.allocate(byteCount: byteCount, alignment: 16)
    defer { rawBuffer.deallocate() }

    while true {
        var framesToRead = bufferFrames
        var bufferList = AudioBufferList(
            mNumberBuffers: 1,
            mBuffers: AudioBuffer(
                mNumberChannels: clientASBD.mChannelsPerFrame,
                mDataByteSize: UInt32(byteCount),
                mData: rawBuffer
            )
        )
        check(ExtAudioFileRead(inFile, &framesToRead, &bufferList), "ExtAudioFileRead")
        if framesToRead == 0 { break }
        check(ExtAudioFileWrite(outFile, framesToRead, &bufferList), "ExtAudioFileWrite")
    }
}

do {
    try run()
} catch {
    fail(error.localizedDescription)
}
