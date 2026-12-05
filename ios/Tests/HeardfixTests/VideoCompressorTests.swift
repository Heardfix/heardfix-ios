import AVFoundation
@testable import Heardfix
import XCTest

final class VideoCompressorTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("heardfix-video-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    func testWritesA720pMp4At30FramesPerSecondWithItsSound() async throws {
        let source = folder.appendingPathComponent("source.mov")
        try await SampleVideo.write(to: source, width: 1920, height: 1080, framesPerSecond: 60, seconds: 1)
        let compressed = folder.appendingPathComponent("compressed.mp4")
        let progress = ProgressLog()

        try await VideoCompressor.compress(source, to: compressed, onProgress: progress.add)

        let written = try await MediaFile.read(compressed)
        XCTAssertEqual(written.size, CGSize(width: 1280, height: 720))
        XCTAssertLessThanOrEqual(written.framesPerSecond, Float(VideoCompressor.maxFramesPerSecond) + 1)
        XCTAssertEqual(written.audioTracks, 1)
        XCTAssertEqual(written.seconds, 1, accuracy: 0.1)
        XCTAssertEqual(VideoCompressor.duration(of: compressed) ?? 0, 1, accuracy: 0.1)
        XCTAssertEqual(progress.values.last, 1)
    }

    func testKeepsTheSizeOfAVideoAlreadySmallEnough() {
        XCTAssertEqual(VideoCompressor.outputSize(of: CGSize(width: 640, height: 480)).width, 640)
        XCTAssertEqual(VideoCompressor.outputSize(of: CGSize(width: 1080, height: 1920)).width, 720)
        XCTAssertEqual(VideoCompressor.outputSize(of: CGSize(width: 1080, height: 1920)).height, 1280)
    }

    func testRefusesAFileThatIsNotAVideo() async throws {
        let text = folder.appendingPathComponent("notes.mov")
        try Data("not a video".utf8).write(to: text)

        XCTAssertNil(VideoCompressor.duration(of: text))
        do {
            try await VideoCompressor.compress(text, to: folder.appendingPathComponent("out.mp4"))
            XCTFail("A file that is not a video must not compress")
        } catch {}
    }

    func testStopsAndDeletesItsFileWhenTheTaskIsCancelled() async throws {
        let source = folder.appendingPathComponent("source.mov")
        try await SampleVideo.write(to: source, width: 1920, height: 1080, framesPerSecond: 60, seconds: 3)
        let compressed = folder.appendingPathComponent("compressed.mp4")

        let task = Task { try await VideoCompressor.compress(source, to: compressed) }
        task.cancel()

        do {
            try await task.value
            XCTFail("A cancelled compression must throw")
        } catch {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: compressed.path))
    }

    /// Cancelled while it writes, whatever track the writer waits for.
    func testEndsWhenCancelledWhileItWrites() async throws {
        let source = folder.appendingPathComponent("source.mov")
        try await SampleVideo.write(to: source, width: 1920, height: 1080, framesPerSecond: 60, seconds: 3)

        for attempt in 0..<5 {
            let compressed = folder.appendingPathComponent("compressed-\(attempt).mp4")
            let writing = expectation(description: "writing")
            writing.assertForOverFulfill = false
            let task = Task { try await VideoCompressor.compress(source, to: compressed) { _ in writing.fulfill() } }
            await fulfillment(of: [writing], timeout: 10)
            task.cancel()
            let ended = expectation(description: "ended")
            Task {
                do {
                    try await task.value
                } catch is CancellationError {
                    ended.fulfill()
                }
            }

            await fulfillment(of: [ended], timeout: 10)
            XCTAssertFalse(FileManager.default.fileExists(atPath: compressed.path))
        }
    }
}

/// What a test checks of a video file.
private struct MediaFile {
    var size: CGSize
    var framesPerSecond: Float
    var audioTracks: Int
    var seconds: Double

    /// The tests run on the latest systems, which load media properties
    /// asynchronously.
    static func read(_ url: URL) async throws -> MediaFile {
        guard #available(macOS 13, iOS 16, *) else { throw XCTSkip("Needs macOS 13 or iOS 16") }
        let asset = AVURLAsset(url: url)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let video = try XCTUnwrap(videoTracks.first)
        return MediaFile(
            size: try await video.load(.naturalSize),
            framesPerSecond: try await video.load(.nominalFrameRate),
            audioTracks: try await asset.loadTracks(withMediaType: .audio).count,
            seconds: try await asset.load(.duration).seconds
        )
    }
}

private final class ProgressLog: @unchecked Sendable {
    private let lock = NSLock()
    private var shares: [Double] = []

    var values: [Double] { lock.lock(); defer { lock.unlock() }; return shares }

    @Sendable func add(_ share: Double) { lock.lock(); shares.append(share); lock.unlock() }
}

/// A video of grey frames and silence, as a phone would record it.
enum SampleVideo {
    private static let sampleRate = 44_100
    private static let channels = 2
    private static let bytesPerSample = 2
    private static let audioChunkFrames = 4410

    static func write(to url: URL, width: Int, height: Int, framesPerSecond: Int, seconds: Int) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: nil)
        let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: channels,
        ])
        video.expectsMediaDataInRealTime = true
        audio.expectsMediaDataInRealTime = true
        writer.add(video)
        writer.add(audio)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        for frame in 0 ..< framesPerSecond * seconds {
            while !video.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
            adaptor.append(try greyFrame(width: width, height: height), withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(framesPerSecond)))
        }
        for chunk in 0 ..< sampleRate * seconds / audioChunkFrames {
            while !audio.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 1_000_000) }
            audio.append(try silence(startingAt: chunk * audioChunkFrames))
        }
        video.markAsFinished()
        audio.markAsFinished()
        await writer.finishWriting()
        if let error = writer.error { throw error }
    }

    private static func greyFrame(width: Int, height: Int) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, nil, &buffer)
        let frame = try XCTUnwrap(buffer)
        CVPixelBufferLockBaseAddress(frame, [])
        memset(CVPixelBufferGetBaseAddress(frame), 0x80, CVPixelBufferGetDataSize(frame))
        CVPixelBufferUnlockBaseAddress(frame, [])
        return frame
    }

    private static func silence(startingAt firstFrame: Int) throws -> CMSampleBuffer {
        var format = AudioStreamBasicDescription(
            mSampleRate: Float64(sampleRate), mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: UInt32(channels * bytesPerSample), mFramesPerPacket: 1,
            mBytesPerFrame: UInt32(channels * bytesPerSample), mChannelsPerFrame: UInt32(channels),
            mBitsPerChannel: UInt32(bytesPerSample * 8), mReserved: 0
        )
        var description: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &format, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &description)
        let byteCount = audioChunkFrames * channels * bytesPerSample
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: byteCount, blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0, dataLength: byteCount, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        CMBlockBufferFillDataBytes(with: 0, blockBuffer: try XCTUnwrap(block), offsetIntoDestination: 0, dataLength: byteCount)
        var sample: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault, dataBuffer: try XCTUnwrap(block), formatDescription: try XCTUnwrap(description),
            sampleCount: audioChunkFrames, presentationTimeStamp: CMTime(value: CMTimeValue(firstFrame), timescale: CMTimeScale(sampleRate)),
            packetDescriptions: nil, sampleBufferOut: &sample
        )
        return try XCTUnwrap(sample)
    }
}
