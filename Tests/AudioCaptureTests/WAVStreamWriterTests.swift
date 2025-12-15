import XCTest
@testable import AudioCapture

final class WAVStreamWriterTests: XCTestCase {
    func testWAVHeaderPatchedSizes() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioCaptureTests", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        let url = tmp.appendingPathComponent("test.wav")

        // 1 second of stereo samples at 48kHz => 48k frames, 96k int16 samples
        let frames = 48_000
        let channels = 2
        let sampleCount = frames * channels
        let samples = Array(repeating: Int16(1234), count: sampleCount)

        let writer = try WAVStreamWriter(fileURL: url, sampleRate: 48_000, channels: 2, bitsPerSample: 16)
        try samples.withUnsafeBufferPointer { buf in
            try writer.appendInterleavedInt16(buf)
        }
        writer.finalize()

        let data = try Data(contentsOf: url)
        XCTAssertGreaterThan(data.count, 44)

        func readU32LE(_ offset: Int) -> UInt32 {
            let sub = data[offset..<(offset + 4)]
            return sub.withUnsafeBytes { $0.load(as: UInt32.self) }.littleEndian
        }

        // RIFF magic
        XCTAssertEqual(String(data: data[0..<4], encoding: .ascii), "RIFF")
        XCTAssertEqual(String(data: data[8..<12], encoding: .ascii), "WAVE")

        // Sizes
        let riffChunkSize = readU32LE(4)
        let dataChunkSize = readU32LE(40)

        let expectedDataBytes = UInt32(sampleCount * MemoryLayout<Int16>.size)
        XCTAssertEqual(dataChunkSize, expectedDataBytes)

        // RIFF chunk size should be 36 + data bytes
        XCTAssertEqual(riffChunkSize, 36 + expectedDataBytes)

        // File size should be 44 + data bytes
        XCTAssertEqual(UInt32(data.count), 44 + expectedDataBytes)
    }
}
