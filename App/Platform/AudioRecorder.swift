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
            return "Recording is already in progress."
        case .notRecording:
            return "No active recording in progress."
        case .invalidInputFormat:
            return "Unable to obtain a valid microphone input format."
        case .converterCreationFailed:
            return "Failed to initialize audio format converter."
        case .noAudioCaptured:
            return "No valid audio data was captured."
        }
    }
}

/// Captures microphone audio via AVAudioEngine, downsamples to 16kHz mono float32,
/// streams normalized RMS levels for HUD visualization, guards max duration,
/// handles audio route changes, and saves PCM WAV files.
public final class AudioRecorder: @unchecked Sendable {
    public typealias LevelHandler = @MainActor @Sendable (Float) -> Void
    public typealias InterruptionHandler = @MainActor @Sendable (String) -> Void
    public typealias MaxDurationHandler = @MainActor @Sendable () -> Void

    private let recordingsDirectory: URL
    private let lock = NSLock()
    private let targetSampleRate: Double = 16_000
    /// 5 minutes @ 16kHz (~9.6 MB WAV / ~12.8 MB base64), safely under Gemini's 20 MB inline limit.
    private let maxSamples: Int = 16_000 * 300

    private var engine: AVAudioEngine?
    private var configObserver: NSObjectProtocol?
    private var samples: [Float] = []
    private var startedAt: Date?
    private var isRecordingFlag = false
    private var didTriggerMaxDuration = false

    public init(recordingsDirectory: URL) {
        self.recordingsDirectory = recordingsDirectory
    }

    deinit {
        cancelRecording()
    }

    public var isRecording: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isRecordingFlag
    }

    public func startRecording(
        onLevel: @escaping LevelHandler,
        onInterruption: InterruptionHandler? = nil,
        onMaxDurationReached: MaxDurationHandler? = nil
    ) throws {
        lock.lock()
        if isRecordingFlag {
            lock.unlock()
            throw AudioRecorderError.alreadyRecording
        }
        samples.removeAll(keepingCapacity: true)
        samples.reserveCapacity(16_000 * 15)
        didTriggerMaxDuration = false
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

        // Mark active before starting the engine so early tap buffers are never dropped
        lock.lock()
        self.engine = engine
        self.startedAt = Date()
        self.isRecordingFlag = true
        lock.unlock()

        let observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: nil
        ) { [weak self] _ in
            guard let self, self.isRecording else { return }
            self.cancelRecording()
            if let onInterruption {
                Task { @MainActor in
                    onInterruption("Audio input device changed; recording stopped")
                }
            }
        }
        lock.lock()
        self.configObserver = observer
        lock.unlock()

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
            // Perceptual dB mapping (-52 dB silence floor .. -10 dB normal/loud speech -> 0...1)
            let db = 20.0 * log10(max(rms, 1e-6))
            let normalizedLevel = min(1.0, max(0.0, (db + 52.0) / 42.0))

            var hitMaxDuration = false
            self.lock.lock()
            if self.isRecordingFlag {
                let remaining = self.maxSamples - self.samples.count
                if remaining > 0 {
                    let countToAppend = min(remaining, frameCount)
                    self.samples.append(contentsOf: bufferPointer.prefix(countToAppend))
                }
                if self.samples.count >= self.maxSamples && !self.didTriggerMaxDuration {
                    self.didTriggerMaxDuration = true
                    hitMaxDuration = true
                }
            }
            self.lock.unlock()

            Task { @MainActor in
                onLevel(normalizedLevel)
                if hitMaxDuration {
                    onMaxDurationReached?()
                }
            }
        }

        do {
            engine.prepare()
            try engine.start()
        } catch {
            // Clean up tap, observer, and state on start failure
            cancelRecording()
            throw error
        }
    }

    public func stopRecording() throws -> RecordedAudio {
        lock.lock()
        guard isRecordingFlag else {
            lock.unlock()
            throw AudioRecorderError.notRecording
        }
        let activeEngine = engine
        let observer = configObserver
        let capturedSamples = samples
        let start = startedAt ?? Date()
        engine = nil
        configObserver = nil
        samples = []
        startedAt = nil
        isRecordingFlag = false
        didTriggerMaxDuration = false
        lock.unlock()

        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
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
        let observer = configObserver
        engine = nil
        configObserver = nil
        samples = []
        startedAt = nil
        isRecordingFlag = false
        didTriggerMaxDuration = false
        lock.unlock()

        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
        activeEngine?.inputNode.removeTap(onBus: 0)
        activeEngine?.stop()
    }
}
