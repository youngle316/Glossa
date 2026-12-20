import Foundation

public enum WAVEncoder {
    public static func encode(samples: [Float], sampleRate: Int = 16_000) -> Data {
        let int16Samples = samples.map { sample -> Int16 in
            if sample.isNaN { return 0 }
            if sample == .infinity { return Int16.max }
            if sample == -.infinity { return -Int16.max }
            let clamped = max(-1.0, min(1.0, sample))
            return Int16(clamped * Float(Int16.max))
        }
        return encode(int16Samples: int16Samples, sampleRate: sampleRate)
    }

    public static func encode(int16Samples: [Int16], sampleRate: Int = 16_000) -> Data {
        let channels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let byteRate = UInt32(sampleRate) * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign = channels * (bitsPerSample / 8)
        let dataByteCount = UInt32(int16Samples.count * MemoryLayout<Int16>.size)
        let riffChunkSize: UInt32 = 36 + dataByteCount

        var data = Data()
        data.reserveCapacity(44 + Int(dataByteCount))

        data.append(contentsOf: [0x52, 0x49, 0x46, 0x46]) // "RIFF"
        data.appendLittleEndian(riffChunkSize)
        data.append(contentsOf: [0x57, 0x41, 0x56, 0x45]) // "WAVE"

        data.append(contentsOf: [0x66, 0x6D, 0x74, 0x20]) // "fmt "
        data.appendLittleEndian(UInt32(16))               // PCM fmt chunk size
        data.appendLittleEndian(UInt16(1))                // AudioFormat = 1 (PCM)
        data.appendLittleEndian(channels)
        data.appendLittleEndian(UInt32(sampleRate))
        data.appendLittleEndian(byteRate)
        data.appendLittleEndian(blockAlign)
        data.appendLittleEndian(bitsPerSample)

        data.append(contentsOf: [0x64, 0x61, 0x74, 0x61]) // "data"
        data.appendLittleEndian(dataByteCount)

        for sample in int16Samples {
            data.appendLittleEndian(UInt16(bitPattern: sample))
        }

        return data
    }
}

private extension Data {
    mutating func appendLittleEndian(_ value: UInt16) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    mutating func appendLittleEndian(_ value: UInt32) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}
