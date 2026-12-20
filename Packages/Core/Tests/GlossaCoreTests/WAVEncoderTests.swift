import XCTest
@testable import GlossaCore

final class WAVEncoderTests: XCTestCase {
    func testEncodesValid16kHzMonoPCMHeaderAndClampedSamples() {
        let samples: [Float] = [0.0, 1.0, -1.0, 1.5, -2.0]
        let wav = WAVEncoder.encode(samples: samples, sampleRate: 16_000)

        // 44-byte RIFF header + 5 samples * 2 bytes = 54 bytes
        XCTAssertEqual(wav.count, 54)
        XCTAssertEqual(String(data: wav[0..<4], encoding: .ascii), "RIFF")
        XCTAssertEqual(String(data: wav[8..<12], encoding: .ascii), "WAVE")
        XCTAssertEqual(String(data: wav[12..<16], encoding: .ascii), "fmt ")
        XCTAssertEqual(String(data: wav[36..<40], encoding: .ascii), "data")

        let chunkSize = wav.readUInt32LE(at: 4)
        XCTAssertEqual(chunkSize, 46) // 54 - 8

        let audioFormat = wav.readUInt16LE(at: 20)
        XCTAssertEqual(audioFormat, 1) // PCM

        let channels = wav.readUInt16LE(at: 22)
        XCTAssertEqual(channels, 1)

        let sampleRate = wav.readUInt32LE(at: 24)
        XCTAssertEqual(sampleRate, 16_000)

        let bitsPerSample = wav.readUInt16LE(at: 34)
        XCTAssertEqual(bitsPerSample, 16)

        let dataSize = wav.readUInt32LE(at: 40)
        XCTAssertEqual(dataSize, 10)

        XCTAssertEqual(wav.readInt16LE(at: 44), 0)
        XCTAssertEqual(wav.readInt16LE(at: 46), Int16.max)
        XCTAssertEqual(wav.readInt16LE(at: 48), -Int16.max)
        XCTAssertEqual(wav.readInt16LE(at: 50), Int16.max)
        XCTAssertEqual(wav.readInt16LE(at: 52), -Int16.max)
    }

    func testEmptyAndNonFiniteSamplesProduceValidSafeWAV() {
        let emptyWav = WAVEncoder.encode(samples: [], sampleRate: 16_000)
        XCTAssertEqual(emptyWav.count, 44)
        XCTAssertEqual(emptyWav.readUInt32LE(at: 40), 0)

        let badSamples: [Float] = [.nan, .infinity, -.infinity, 0.5]
        let safeWav = WAVEncoder.encode(samples: badSamples, sampleRate: 16_000)
        XCTAssertEqual(safeWav.count, 52)
        XCTAssertEqual(safeWav.readInt16LE(at: 44), 0)
        XCTAssertEqual(safeWav.readInt16LE(at: 46), Int16.max)
        XCTAssertEqual(safeWav.readInt16LE(at: 48), -Int16.max)
    }
}

private extension Data {
    func readUInt16LE(at offset: Int) -> UInt16 {
        UInt16(self[offset]) | (UInt16(self[offset + 1]) << 8)
    }

    func readUInt32LE(at offset: Int) -> UInt32 {
        UInt32(self[offset])
            | (UInt32(self[offset + 1]) << 8)
            | (UInt32(self[offset + 2]) << 16)
            | (UInt32(self[offset + 3]) << 24)
    }

    func readInt16LE(at offset: Int) -> Int16 {
        Int16(bitPattern: readUInt16LE(at: offset))
    }
}
