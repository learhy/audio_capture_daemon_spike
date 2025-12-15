import Foundation
import AVFoundation
import CoreMedia

class WAVWriter {
    private let logger = DualLogger(category: "WAVWriter")
    let fileURL: URL
    private var assetWriter: AVAssetWriter?
    private var assetWriterInput: AVAssetWriterInput?
    private(set) var bufferCount = 0
    
    init() throws {
        // Create output directory if it doesn't exist
        let documentsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let outputDir = documentsDir.appendingPathComponent("AudioCapture")

        logger.info("Resolved documents directory: \(documentsDir.path)")
        logger.info("Resolved output directory: \(outputDir.path)")

        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        
        // Generate filename with timestamp
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let timestamp = formatter.string(from: Date())
        let filename = "meeting_\(timestamp).wav"
        
        fileURL = outputDir.appendingPathComponent(filename)

        logger.info("Creating WAV file: \(self.fileURL.path)")
        
        // Create asset writer
        assetWriter = try AVAssetWriter(url: fileURL, fileType: .wav)
        
        // Configure audio settings for WAV format
        let audioSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 48000,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        
        assetWriterInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
        assetWriterInput?.expectsMediaDataInRealTime = true
        
        guard let input = assetWriterInput else {
            throw NSError(domain: "WAVWriter", code: 2,
                         userInfo: [NSLocalizedDescriptionKey: "Failed to create asset writer input"])
        }
        
        guard let writer = assetWriter else {
            throw NSError(domain: "WAVWriter", code: 3,
                         userInfo: [NSLocalizedDescriptionKey: "Failed to create asset writer"])
        }
        
        guard writer.canAdd(input) else {
            throw NSError(domain: "WAVWriter", code: 4,
                         userInfo: [NSLocalizedDescriptionKey: "Cannot add input to asset writer"])
        }
        
        writer.add(input)
        
        guard writer.startWriting() else {
            throw NSError(domain: "WAVWriter", code: 5,
                         userInfo: [NSLocalizedDescriptionKey: "Failed to start writing: \(writer.error?.localizedDescription ?? "unknown")"])
        }
        
        writer.startSession(atSourceTime: .zero)
        
        logger.info("✅ WAV writer ready")
    }
    
    func write(sampleBuffer: CMSampleBuffer) throws {
        guard let input = assetWriterInput else {
            throw NSError(domain: "WAVWriter", code: 6,
                         userInfo: [NSLocalizedDescriptionKey: "Asset writer input not available"])
        }
        
        guard let writer = assetWriter else {
            throw NSError(domain: "WAVWriter", code: 7,
                         userInfo: [NSLocalizedDescriptionKey: "Asset writer not available"])
        }
        
        guard writer.status == .writing else {
            throw NSError(domain: "WAVWriter", code: 8,
                         userInfo: [NSLocalizedDescriptionKey: "Writer not in writing state: \(writer.status.rawValue)"])
        }
        
        if input.isReadyForMoreMediaData {
            if input.append(sampleBuffer) {
                bufferCount += 1
            } else {
                logger.warning("Failed to append sample buffer")
            }
        } else {
            logger.debug("Input not ready for more media data")
        }
    }
    
    func finalize() {
        logger.info("Finalizing WAV file...")
        logger.info("Total buffers written: \(self.bufferCount)")
        
        guard let writer = assetWriter else {
            logger.warning("No asset writer to finalize")
            return
        }
        
        guard let input = assetWriterInput else {
            logger.warning("No asset writer input to finalize")
            return
        }
        
        input.markAsFinished()
        
        writer.finishWriting {
            if writer.status == .completed {
                self.logger.info("✅ WAV file finalized successfully")
                self.logger.info("File location: \(self.fileURL.path)")
                
                // Log file size
                if let attributes = try? FileManager.default.attributesOfItem(atPath: self.fileURL.path),
                   let fileSize = attributes[.size] as? Int64 {
                    let sizeInMB = Double(fileSize) / 1_048_576.0
                    self.logger.info("File size: \(String(format: "%.2f", sizeInMB)) MB")
                }
            } else {
                self.logger.error("Failed to finalize WAV file: \(writer.error?.localizedDescription ?? "unknown")")
            }
        }
        
        assetWriter = nil
        assetWriterInput = nil
    }
    
    deinit {
        // Do NOT call finalize() from deinit.
        // AVAssetWriter.finishWriting is async and uses closures; calling it from deinit can
        // resurrect `self` and trigger "deallocated with non-zero retain count" aborts.
        if assetWriter != nil {
            logger.warning("WAVWriter deallocated without finalize() being called")
        }
    }
}
