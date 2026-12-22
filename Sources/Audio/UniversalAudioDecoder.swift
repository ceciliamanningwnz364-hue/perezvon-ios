import Foundation
import AVFoundation
import AudioToolbox
import CoreMedia
import Darwin

public struct DecodedAudio {
    public let monoPCM: Data           // Int16 little-endian mono at targetRate
    public let sampleRate: Int
    public let durationSeconds: Double
    public let stereoChannels: (left: Data, right: Data)? // Optional separate channels for 2-track call recordings (e.g. Mango)
}

public enum UniversalAudioDecoder {

    // MARK: - Public Universal Entry Point

    /// Decodes virtually ANY audio or video file on iOS:
    /// MP3, M4A (Voice Memos), WAV, AAC, CAF, AIFF, FLAC, ALAC, AMR, MP4, MOV,
    /// AND Telegram/WhatsApp OGG / OGA / OPUS voice messages!
    public static func decode(
        url: URL,
        targetRate: Double,
        maxSeconds: Double = 1200,
        normalize: Bool = true,
        extractStereoTracks: Bool = false
    ) throws -> DecodedAudio {
        let localCopy = try copyAccessibleFile(from: url)
        defer { try? FileManager.default.removeItem(at: localCopy) }

        if let attrs = try? FileManager.default.attributesOfItem(atPath: localCopy.path),
           let size = attrs[.size] as? Int64 {
            if size == 0 { throw NevaError("Выбранный файл пуст.") }
            if size > 120 * 1024 * 1024 { throw NevaError("Выберите файл меньше 120 МБ.") }
        }

        // 1. Detect Ogg container ("OggS" magic bytes) -> Telegram .ogg/.oga & WhatsApp .opus
        if let header = try? readFirstBytes(localCopy, count: 4), header == Data("OggS".utf8) {
            if let oggDecoded = try? decodeOggOpus(url: localCopy, targetRate: targetRate, maxSeconds: maxSeconds, normalize: normalize) {
                return oggDecoded
            }
        }

        // 2. Primary iOS decoder: AVAssetReader (handles M4A, MP3, MP4, MOV, AAC, WAV, CAF, AIFF, FLAC, AMR, etc.)
        if let assetDecoded = try? decodeWithAVAssetReader(
            url: localCopy,
            targetRate: targetRate,
            maxSeconds: maxSeconds,
            normalize: normalize,
            extractStereoTracks: extractStereoTracks
        ) {
            return assetDecoded
        }

        // 3. Fallback: AVAudioFile + looped AVAudioConverter
        if let fileDecoded = try? decodeWithAVAudioFile(
            url: localCopy,
            targetRate: targetRate,
            maxSeconds: maxSeconds,
            normalize: normalize
        ) {
            return fileDecoded
        }

        throw NevaError("Не удалось прочитать файл «\(url.lastPathComponent)». Поддерживаются MP3, M4A, WAV, OGG/OPUS (Telegram/WhatsApp), AAC, CAF, MP4, MOV.")
    }

    /// Extracts up to `maxOutputSeconds` of clean, silence-stripped active speech from a 22.05 kHz mono PCM buffer.
    /// Allows users to upload voice memos or call recordings of ANY duration (5s – 20min) for voice cloning!
    public static func extractCleanSpeechSegment(from pcm22k: Data, maxOutputSeconds: Double = 28.0) -> Data {
        let totalSamples = pcm22k.count / 2
        let frameSize = 441 // 20 ms at 22050 Hz
        guard totalSamples >= frameSize * 20 else { return pcm22k }

        var samples = [Int16](repeating: 0, count: totalSamples)
        pcm22k.withUnsafeBytes { raw in
            let ptr = raw.bindMemory(to: Int16.self)
            for i in 0..<totalSamples { samples[i] = Int16(littleEndian: ptr[i]) }
        }

        let numFrames = totalSamples / frameSize
        var rms = [Float](repeating: 0, count: numFrames)
        var peakRms: Float = 0
        for i in 0..<numFrames {
            var acc: Double = 0
            let base = i * frameSize
            for j in 0..<frameSize {
                let v = Double(samples[base + j]) / 32768.0
                acc += v * v
            }
            let r = Float(sqrt(acc / Double(frameSize)))
            rms[i] = r
            if r > peakRms { peakRms = r }
        }
        guard peakRms > 0.002 else { return pcm22k }

        let thresh = max(0.012, peakRms * 0.11)
        var keep = [Bool](repeating: false, count: numFrames)
        for i in 0..<numFrames where rms[i] >= thresh {
            let s = max(0, i - 4)
            let e = min(numFrames - 1, i + 4)
            for k in s...e { keep[k] = true }
        }

        let maxSamples = Int(maxOutputSeconds * 22050.0)
        var clean: [Int16] = []
        clean.reserveCapacity(min(totalSamples, maxSamples))
        for i in 0..<numFrames where keep[i] {
            let base = i * frameSize
            clean.append(contentsOf: samples[base..<(base + frameSize)])
            if clean.count >= maxSamples { break }
        }

        let chosen = clean.count >= 22050 * 4 ? clean : Array(samples.prefix(maxSamples))
        var out = Data(count: chosen.count * 2)
        out.withUnsafeMutableBytes { raw in
            let dst = raw.bindMemory(to: Int16.self)
            for i in 0..<chosen.count { dst[i] = chosen[i].littleEndian }
        }
        return out
    }

    // MARK: - Security-Scoped Safe Copy (fixes iCloud / Files / Telegram share failures)

    private static func copyAccessibleFile(from url: URL) throws -> URL {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let ext = url.pathExtension.isEmpty ? "audio" : url.pathExtension
        let dst = FileManager.default.temporaryDirectory.appendingPathComponent("neva-in-\(UUID().uuidString).\(ext)")

        var coordError: NSError?
        var copyError: Error?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: url, options: [.withoutChanges], error: &coordError) { readableURL in
            do {
                if FileManager.default.fileExists(atPath: dst.path) {
                    try FileManager.default.removeItem(at: dst)
                }
                try FileManager.default.copyItem(at: readableURL, to: dst)
            } catch {
                // Direct Data read fallback for virtual providers
                do {
                    let raw = try Data(contentsOf: readableURL)
                    try raw.write(to: dst, options: .atomic)
                } catch {
                    copyError = error
                }
            }
        }
        if let err = copyError ?? coordError {
            // Final direct fallback
            do {
                let raw = try Data(contentsOf: url)
                try raw.write(to: dst, options: .atomic)
            } catch {
                throw NevaError("Не удалось открыть файл «\(url.lastPathComponent)»: \(err.localizedDescription)")
            }
        }
        return dst
    }

    private static func readFirstBytes(_ url: URL, count: Int) throws -> Data {
        let fh = try FileHandle(forReadingFrom: url)
        defer { try? fh.close() }
        return fh.readData(ofLength: count)
    }

    // MARK: - AVAssetReader Universal Decoder (M4A, MP3, WAV, AAC, MP4, MOV, FLAC, AMR...)

    private static func decodeWithAVAssetReader(
        url: URL,
        targetRate: Double,
        maxSeconds: Double,
        normalize: Bool,
        extractStereoTracks: Bool
    ) throws -> DecodedAudio {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let tracks = asset.tracks(withMediaType: .audio)
        guard let track = tracks.first else {
            throw NevaError("В файле нет аудиодорожки.")
        }

        // Inspect source channel count to support dual-track stereo call recordings
        var sourceChannels = 1
        if let desc = track.formatDescriptions.first {
            let fmt = desc as! CMAudioFormatDescription
            if let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fmt)?.pointee {
                sourceChannels = max(1, Int(asbd.mChannelsPerFrame))
            }
        }
        let readChannels = (extractStereoTracks && sourceChannels >= 2) ? 2 : 1

        let reader = try AVAssetReader(asset: asset)
        let outputSettings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: targetRate,
            AVNumberOfChannelsKey: readChannels,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: outputSettings)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else {
            throw NevaError("Не удалось инициализировать декодер дорожки.")
        }
        reader.add(output)
        guard reader.startReading() else {
            throw NevaError("Не удалось запустить чтение аудио.")
        }

        let maxFrames = Int(maxSeconds * targetRate)
        var monoFloats: [Float] = []
        var leftFloats: [Float] = []
        var rightFloats: [Float] = []

        while reader.status == .reading {
            guard let sbuf = output.copyNextSampleBuffer() else { break }
            guard let block = CMSampleBufferGetDataBuffer(sbuf) else { continue }
            let byteCount = CMBlockBufferGetDataLength(block)
            if byteCount == 0 { continue }
            var chunk = [Float](repeating: 0, count: byteCount / MemoryLayout<Float>.size)
            chunk.withUnsafeMutableBytes { raw in
                if let ptr = raw.baseAddress {
                    CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: byteCount, destination: ptr)
                }
            }
            if readChannels == 2 {
                let frames = chunk.count / 2
                monoFloats.reserveCapacity(monoFloats.count + frames)
                leftFloats.reserveCapacity(leftFloats.count + frames)
                rightFloats.reserveCapacity(rightFloats.count + frames)
                for i in 0..<frames {
                    let l = chunk[i * 2]
                    let r = chunk[i * 2 + 1]
                    leftFloats.append(l)
                    rightFloats.append(r)
                    monoFloats.append((l + r) * 0.5)
                }
            } else {
                monoFloats.append(contentsOf: chunk)
            }
            if monoFloats.count >= maxFrames {
                reader.cancelReading()
                break
            }
        }

        guard monoFloats.count >= Int(targetRate * 0.25) else {
            throw NevaError("Запись слишком короткая (меньше 0,25 секунды).")
        }
        if monoFloats.count > maxFrames {
            monoFloats = Array(monoFloats.prefix(maxFrames))
            if readChannels == 2 {
                leftFloats = Array(leftFloats.prefix(maxFrames))
                rightFloats = Array(rightFloats.prefix(maxFrames))
            }
        }

        let monoData = floatsToInt16PCM(monoFloats, normalize: normalize)
        var stereo: (Data, Data)? = nil
        if readChannels == 2 && !leftFloats.isEmpty {
            stereo = (floatsToInt16PCM(leftFloats, normalize: normalize), floatsToInt16PCM(rightFloats, normalize: normalize))
        }
        return DecodedAudio(
            monoPCM: monoData,
            sampleRate: Int(targetRate),
            durationSeconds: Double(monoFloats.count) / targetRate,
            stereoChannels: stereo
        )
    }

    // MARK: - AVAudioFile Fallback (chunk-looped converter)

    private static func decodeWithAVAudioFile(
        url: URL,
        targetRate: Double,
        maxSeconds: Double,
        normalize: Bool
    ) throws -> DecodedAudio {
        let file = try AVAudioFile(forReading: url)
        let srcFormat = file.processingFormat
        guard let dstFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: targetRate, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: srcFormat, to: dstFormat) else {
            throw NevaError("Не удалось создать конвертер аудио.")
        }

        let maxFrames = Int(maxSeconds * targetRate)
        var allFloats: [Float] = []
        var eof = false
        let outCap: AVAudioFrameCount = 16384

        while !eof && allFloats.count < maxFrames {
            guard let outBuf = AVAudioPCMBuffer(pcmFormat: dstFormat, frameCapacity: outCap) else { break }
            var err: NSError?
            let status = converter.convert(to: outBuf, error: &err) { packetCount, outStatus in
                if eof {
                    outStatus.pointee = .endOfStream
                    return nil
                }
                let cap = min(packetCount, 16384)
                guard let inBuf = AVAudioPCMBuffer(pcmFormat: srcFormat, frameCapacity: cap) else {
                    eof = true
                    outStatus.pointee = .endOfStream
                    return nil
                }
                do {
                    try file.read(into: inBuf)
                    if inBuf.frameLength == 0 {
                        eof = true
                        outStatus.pointee = .endOfStream
                        return nil
                    }
                    outStatus.pointee = .haveData
                    return inBuf
                } catch {
                    eof = true
                    outStatus.pointee = .endOfStream
                    return nil
                }
            }
            if status == .error { break }
            if let ch = outBuf.floatChannelData?[0], outBuf.frameLength > 0 {
                let count = Int(outBuf.frameLength)
                allFloats.append(contentsOf: UnsafeBufferPointer(start: ch, count: count))
            }
            if status == .endOfStream || outBuf.frameLength == 0 { break }
        }

        guard allFloats.count >= Int(targetRate * 0.25) else {
            throw NevaError("Запись слишком короткая.")
        }
        if allFloats.count > maxFrames { allFloats = Array(allFloats.prefix(maxFrames)) }
        return DecodedAudio(
            monoPCM: floatsToInt16PCM(allFloats, normalize: normalize),
            sampleRate: Int(targetRate),
            durationSeconds: Double(allFloats.count) / targetRate,
            stereoChannels: nil
        )
    }

    // MARK: - Pure Swift Ogg Opus Parser + Native Apple CoreAudio kAudioFormatOpus Decoder
    // Decodes Telegram (.ogg / .oga) and WhatsApp (.opus) voice notes 100% natively on iOS!

    public static func parseOggPackets(from data: Data) -> (channels: Int, preSkip: Int, packets: [Data])? {
        var pos = 0
        let n = data.count
        var packets: [Data] = []
        var currentPacket = Data()
        var channels = 1
        var preSkip = 0
        var foundOpusHead = false

        while pos + 27 <= n {
            // Scan for "OggS" page sync
            if data[pos] != 0x4F || data[pos + 1] != 0x67 || data[pos + 2] != 0x67 || data[pos + 3] != 0x53 {
                pos += 1
                continue
            }
            let segCount = Int(data[pos + 26])
            let tableStart = pos + 27
            let bodyStart = tableStart + segCount
            guard bodyStart <= n else { break }

            var bodyOffset = bodyStart
            for i in 0..<segCount {
                let segLen = Int(data[tableStart + i])
                guard bodyOffset + segLen <= n else { return nil }
                if segLen > 0 {
                    currentPacket.append(data.subdata(in: bodyOffset..<(bodyOffset + segLen)))
                }
                bodyOffset += segLen
                if segLen < 255 {
                    if !currentPacket.isEmpty {
                        if currentPacket.count >= 19 && currentPacket.prefix(8) == Data("OpusHead".utf8) {
                            channels = max(1, min(2, Int(currentPacket[9])))
                            preSkip = Int(currentPacket[10]) | (Int(currentPacket[11]) << 8)
                            foundOpusHead = true
                        } else if currentPacket.count >= 8 && currentPacket.prefix(8) == Data("OpusTags".utf8) {
                            // Metadata packet — skip
                        } else if foundOpusHead {
                            packets.append(currentPacket)
                        }
                        currentPacket = Data()
                    }
                }
            }
            pos = bodyOffset
        }
        guard foundOpusHead && !packets.isEmpty else { return nil }
        return (channels, preSkip, packets)
    }

    private static func decodeOggOpus(url: URL, targetRate: Double, maxSeconds: Double, normalize: Bool) throws -> DecodedAudio {
        let data = try Data(contentsOf: url)
        guard let parsed = parseOggPackets(from: data) else {
            throw NevaError("Файл Ogg не содержит дорожку Opus.")
        }

        // Apple CoreAudio natively decodes kAudioFormatOpus at 48 kHz!
        var srcASBD = AudioStreamBasicDescription(
            mSampleRate: 48000.0,
            mFormatID: kAudioFormatOpus,
            mFormatFlags: 0,
            mBytesPerPacket: 0,
            mFramesPerPacket: 960,
            mBytesPerFrame: 0,
            mChannelsPerFrame: UInt32(parsed.channels),
            mBitsPerChannel: 0,
            mReserved: 0
        )
        guard let srcFormat = AVAudioFormat(streamDescription: &srcASBD),
              let dst48k = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000.0, channels: 1, interleaved: false),
              let opusConverter = AVAudioConverter(from: srcFormat, to: dst48k) else {
            throw NevaError("Системный декодер Opus недоступен.")
        }

        let max48kFrames = Int(maxSeconds * 48000.0)
        var decoded48k: [Float] = []
        decoded48k.reserveCapacity(min(max48kFrames, parsed.packets.count * 960))

        for pkt in parsed.packets {
            if decoded48k.count >= max48kFrames { break }
            let compBuf = AVAudioCompressedBuffer(format: srcFormat, packetCapacity: 1, maximumPacketSize: max(64, pkt.count))
            compBuf.packetCount = 1
            compBuf.byteLength = UInt32(pkt.count)
            pkt.withUnsafeBytes { raw in
                if let src = raw.baseAddress {
                    memcpy(compBuf.data, src, pkt.count)
                }
            }
            if let desc = compBuf.packetDescriptions {
                desc[0].mStartOffset = 0
                desc[0].mVariableFramesInPacket = 0
                desc[0].mDataByteSize = UInt32(pkt.count)
            }
            guard let pcmBuf = AVAudioPCMBuffer(pcmFormat: dst48k, frameCapacity: 5760) else { continue }
            var supplied = false
            var err: NSError?
            let status = opusConverter.convert(to: pcmBuf, error: &err) { _, outStatus in
                if supplied {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                supplied = true
                outStatus.pointee = .haveData
                return compBuf
            }
            if status != .error, let ch = pcmBuf.floatChannelData?[0], pcmBuf.frameLength > 0 {
                decoded48k.append(contentsOf: UnsafeBufferPointer(start: ch, count: Int(pcmBuf.frameLength)))
            }
        }

        if parsed.preSkip > 0 && parsed.preSkip < decoded48k.count {
            decoded48k.removeFirst(parsed.preSkip)
        }
        guard decoded48k.count >= 12000 else {
            throw NevaError("Не удалось декодировать голосовое сообщение Opus.")
        }

        // Resample 48 kHz -> targetRate via linear/windowed decimation
        let outLen = Int(Double(decoded48k.count) * targetRate / 48000.0)
        var resampled = [Float](repeating: 0, count: outLen)
        let ratio = 48000.0 / targetRate
        let halfWin = max(1, Int(ratio * 0.5))
        for i in 0..<outLen {
            let center = Int(Double(i) * ratio)
            let s = max(0, center - halfWin)
            let e = min(decoded48k.count - 1, center + halfWin)
            var sum: Float = 0
            for j in s...e { sum += decoded48k[j] }
            resampled[i] = sum / Float(e - s + 1)
        }

        return DecodedAudio(
            monoPCM: floatsToInt16PCM(resampled, normalize: normalize),
            sampleRate: Int(targetRate),
            durationSeconds: Double(outLen) / targetRate,
            stereoChannels: nil
        )
    }

    // MARK: - Float -> Int16 LE Normalization

    public static func floatsToInt16PCM(_ samples: [Float], normalize: Bool) -> Data {
        var gain: Float = 1.0
        if normalize {
            var peak: Float = 0.001
            for s in samples {
                let a = abs(s)
                if a > peak { peak = a }
            }
            gain = min(5.0, 0.90 / peak)
        }
        var pcm = Data(count: samples.count * 2)
        pcm.withUnsafeMutableBytes { raw in
            let dst = raw.bindMemory(to: Int16.self)
            for i in 0..<samples.count {
                let scaled = max(-1.0, min(1.0, samples[i] * gain))
                dst[i] = Int16((scaled * 32767.0).rounded()).littleEndian
            }
        }
        return pcm
    }
}
