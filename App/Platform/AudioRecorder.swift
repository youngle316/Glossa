import AVFoundation
import Foundation
import GlossaCore

public struct RecordedAudio: Sendable, Equatable {
    public let fileURL: URL
    public let durationMs: Int
}

public enum AudioRecorderError: Error, LocalizedError, Sendable {
    case alreadyRecording
    case notRecording
    case invalidInputFormat
    case converterCreationFailed
    case noAudioCaptured

    public var errorDescription: String? {
        switch self {
        case .alreadyRecording:
            return "已经在录音中。"
        case .notRecording:
            return "当前没有进行中的录音。"
        case .invalidInputFormat:
            return "无法获取有效的麦克风音频输入格式。"
        case .converterCreationFailed:
            return "音频格式转换器初始化失败。"
        case .noAudioCaptured:
            return "未采集到有效音频数据。"
        }
    }
}

/// Captures microphone audio via AVAudioEngine, downsamples to 16kHz mono float32,
/// streams normalized RMS levels for HUD visualization, and saves PCM WAV files.
public final class AudioRecorder: @unchecked Sendable {
    public typealias LevelHandler = @MainActor @Sendable (Float) -> Void

    private let recordingsDirectory: URL
    private let lock = NSLock()

    private var engine: AVAudioEngine?
    private var samples: [Float] = []
    private var startedAt: Date?
    private var isRecordingFlag = false
    private let targetSampleRate: Double = 16_000

    public init(recordingsDirectory: URL) {
        self.recordingsDirectory = recordingsDirectory
    }

    public var isRecording: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isRecordingFlag
    }

    public func startRecording(onLevel: @escaping LevelHandler) throws {
        lock.lock()
        if isRecordingFlag {
            lock.unlock()
            throw AudioRecorderError.alreadyRecording
        }
        samples.removeAll(keepingCapacity: true)
        samples.reserveCapacity(16_000 * 15)
        lock.unlock()

        try FileManager.default.createDirectory(
            at: recordingsDirectory,
            withIntermediateDirectories: true
        )

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw AudioRecorderError.invalidInputFormat
        }

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: targetSampleRate,
            channels: 1,
            interleaved: false
        ) else {
            throw AudioRecorderError.converterCreationFailed
        }

        guard let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            throw AudioRecorderError.converterCreationFailed
        }

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] buffer, _ in
            guard let self else { return }
            let ratio = self.targetSampleRate / inputFormat.sampleRate
            let outputFrameCapacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
            guard let convertedBuffer = AVAudioPCMBuffer(
                pcmFormat: targetFormat,
                frameCapacity: outputFrameCapacity
            ) else { return }

            final class InputBox: @unchecked Sendable {
                var provided = false
                let buffer: AVAudioPCMBuffer
                init(_ buffer: AVAudioPCMBuffer) { self.buffer = buffer }
            }
            let inputBox = InputBox(buffer)

            var convertError: NSError?
            let status = converter.convert(to: convertedBuffer, error: &convertError) { _, outStatus in
                if inputBox.provided {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                inputBox.provided = true
                outStatus.pointee = .haveData
                return inputBox.buffer
            }

            guard status == .haveData || status == .inputRanDry,
                  convertError == nil,
                  let channelData = convertedBuffer.floatChannelData else {
                return
            }

            let frameCount = Int(convertedBuffer.frameLength)
            guard frameCount > 0 else { return }

            let pointer = channelData[0]
            let bufferPointer = UnsafeBufferPointer(start: pointer, count: frameCount)

            var sumSquares: Float = 0
            for value in bufferPointer {
                sumSquares += value * value
            }
            let rms = sqrt(sumSquares / Float(frameCount))
            // Map RMS roughly into 0...1 for responsive waveform bars
            let normalizedLevel = min(1.0, max(0.0, rms * 8.0))

            self.lock.lock()
            if self.isRecordingFlag {
                self.samples.append(contentsOf: bufferPointer)
            }
            self.lock.unlock()

            Task { @MainActor in
                onLevel(normalizedLevel)
            }
        }

        engine.prepare()
        try engine.start()

        lock.lock()
        self.engine = engine
        self.startedAt = Date()
        self.isRecordingFlag = true
        lock.unlock()
    }

    public func stopRecording() throws -> RecordedAudio {
        lock.lock()
        guard isRecordingFlag else {
            lock.unlock()
            throw AudioRecorderError.notRecording
        }
        let activeEngine = engine
        let capturedSamples = samples
        let start = startedAt ?? Date()
        engine = nil
        samples = []
        startedAt = nil
        isRecordingFlag = false
        lock.unlock()

        activeEngine?.inputNode.removeTap(onBus: 0)
        activeEngine?.stop()

        guard !capturedSamples.isEmpty else {
            throw AudioRecorderError.noAudioCaptured
        }

        let wavData = WAVEncoder.encode(samples: capturedSamples, sampleRate: Int(targetSampleRate))
        let filename = "glossa-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(8)).wav"
        let fileURL = recordingsDirectory.appendingPathComponent(filename)
        try wavData.write(to: fileURL, options: .atomic)

        let wallDurationMs = Int(Date().timeIntervalSince(start) * 1000)
        let sampleDurationMs = Int((Double(capturedSamples.count) / targetSampleRate) * 1000)
        let durationMs = max(sampleDurationMs, wallDurationMs)

        return RecordedAudio(fileURL: fileURL, durationMs: durationMs)
    }

    public func cancelRecording() {
        lock.lock()
        let activeEngine = engine
        engine = nil
        samples = []
        startedAt = nil
        isRecordingFlag = false
        lock.unlock()

        activeEngine?.inputNode.removeTap(onBus: 0)
        activeEngine?.stop()
    }
}
