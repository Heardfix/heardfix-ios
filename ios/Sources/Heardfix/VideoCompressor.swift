import AVFoundation
import Foundation

/// Brings a video of the gallery under the limits of the contract before it
/// is queued: an MP4 at 800 kbit/s, H.264 and AAC with the sound kept, 720 px
/// on its shorter side and 30 frames per second at most, as the Flutter
/// plugin writes it through video_compress_next.
package enum VideoCompressor {
    static let videoBitsPerSecond = 800_000
    static let maxShortSide = 720
    static let maxFramesPerSecond = 30
    static let monoAudioBitsPerSecond = 64_000
    static let stereoAudioBitsPerSecond = 128_000
    private static let defaultSampleRate = 44_100.0
    private static let stereoChannels = 2

    /// The duration of the video at `url`, nil when it is not a video.
    package static func duration(of url: URL) -> TimeInterval? {
        let asset = AVURLAsset(url: url)
        guard !asset.tracks(withMediaType: .video).isEmpty else { return nil }
        return asset.duration.seconds
    }

    /// A new file for a compressed video, in the temporary files of the app.
    package static func newVideoURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("heardfix_video_\(UUID().uuidString.lowercased()).mp4")
    }

    /// Writes the compressed video to `destination`. `onProgress` receives the
    /// share done, from 0 to 1. Cancelling the task stops the compression and
    /// deletes what it wrote.
    package static func compress(_ source: URL, to destination: URL, onProgress: (@Sendable (Double) -> Void)? = nil) async throws {
        let job = try CompressionJob(source: source, destination: destination, onProgress: onProgress)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                job.run { result in continuation.resume(with: result) }
            }
        } onCancel: {
            job.cancel()
        }
    }

    /// The size of the compressed video: `maxShortSide` on its shorter side at
    /// most, never larger than the source, and even, as H.264 requires.
    static func outputSize(of naturalSize: CGSize) -> (width: Int, height: Int) {
        let shortSide = min(naturalSize.width, naturalSize.height)
        let scale = min(1, CGFloat(maxShortSide) / shortSide)
        func even(_ length: CGFloat) -> Int { Int((length * scale / 2).rounded()) * 2 }
        return (even(naturalSize.width), even(naturalSize.height))
    }

    static func audioSettings(of track: AVAssetTrack) -> (input: [String: Any], output: [String: Any]) {
        let format = track.formatDescriptions.first.flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0 as! CMAudioFormatDescription)?.pointee }
        let sampleRate = format.map { $0.mSampleRate > 0 ? $0.mSampleRate : defaultSampleRate } ?? defaultSampleRate
        let channels = min(Int(format?.mChannelsPerFrame ?? UInt32(stereoChannels)), stereoChannels)
        let decoded: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
        ]
        let encoded: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels,
            AVEncoderBitRateKey: channels == 1 ? monoAudioBitsPerSecond : stereoAudioBitsPerSecond,
        ]
        return (decoded, encoded)
    }
}

/// One compression: reads the source, writes the MP4, one queue per track.
private final class CompressionJob: @unchecked Sendable {
    private let reader: AVAssetReader
    private let writer: AVAssetWriter
    private let videoOutput: AVAssetReaderTrackOutput
    private let videoInput: AVAssetWriterInput
    private let audio: (output: AVAssetReaderTrackOutput, input: AVAssetWriterInput)?
    private let destination: URL
    private let durationSeconds: Double
    private let onProgress: (@Sendable (Double) -> Void)?
    private let lock = NSLock()
    private var isCancelled = false
    /// While the reader and the writer run, until the tracks end.
    private var isRunning = false
    /// Once the tracks ended, while the writer finishes the file.
    private var isFinishing = false
    /// Nil once called: the job ends once, whichever of the tracks, the
    /// writer or a cancellation ends it.
    private var completion: (@Sendable (Result<Void, Error>) -> Void)?
    /// The frames kept sit on a grid of a thirtieth of a second.
    private var nextFrameAt = -Double.infinity
    private static let frameInterval = 1 / Double(VideoCompressor.maxFramesPerSecond)
    /// Leaves room for timestamps a little early on the grid.
    private static let gridTolerance = 0.001

    init(source: URL, destination: URL, onProgress: (@Sendable (Double) -> Void)?) throws {
        let asset = AVURLAsset(url: source)
        guard let videoTrack = asset.tracks(withMediaType: .video).first else { throw CocoaError(.fileReadCorruptFile) }
        try? FileManager.default.removeItem(at: destination)
        reader = try AVAssetReader(asset: asset)
        writer = try AVAssetWriter(outputURL: destination, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        self.destination = destination
        self.onProgress = onProgress
        durationSeconds = asset.duration.seconds

        videoOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
        ])
        let size = VideoCompressor.outputSize(of: videoTrack.naturalSize)
        videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: size.width,
            AVVideoHeightKey: size.height,
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspect,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: VideoCompressor.videoBitsPerSecond,
                AVVideoExpectedSourceFrameRateKey: VideoCompressor.maxFramesPerSecond,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
        ])
        videoInput.transform = videoTrack.preferredTransform
        videoInput.expectsMediaDataInRealTime = false
        reader.add(videoOutput)
        writer.add(videoInput)

        if let audioTrack = asset.tracks(withMediaType: .audio).first {
            let settings = VideoCompressor.audioSettings(of: audioTrack)
            let output = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: settings.input)
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings.output)
            input.expectsMediaDataInRealTime = false
            reader.add(output)
            writer.add(input)
            audio = (output, input)
        } else {
            audio = nil
        }
    }

    func run(completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        lock.lock()
        self.completion = completion
        let cancelledEarly = isCancelled
        let started = !cancelledEarly && reader.startReading() && writer.startWriting()
        // Under the lock: `cancel` stops the writer once its session and its
        // tracks are set, never in between.
        if started { startTracks() }
        isRunning = started
        lock.unlock()
        if cancelledEarly { return fail(CancellationError()) }
        guard started else {
            return fail(reader.error ?? writer.error ?? CocoaError(.fileWriteUnknown))
        }
    }

    private func startTracks() {
        writer.startSession(atSourceTime: .zero)
        let tracks = DispatchGroup()
        tracks.enter()
        pump(videoOutput, into: videoInput, on: DispatchQueue(label: "heardfix.video"), isVideo: true) { tracks.leave() }
        if let audio {
            tracks.enter()
            pump(audio.output, into: audio.input, on: DispatchQueue(label: "heardfix.audio"), isVideo: false) { tracks.leave() }
        }
        tracks.notify(queue: .global()) { [self] in finish() }
    }

    /// Before `run`, the job only notes it: AVFoundation throws when a reader
    /// that never started is cancelled, then started. While the tracks run,
    /// the job ends here: a track the writer is not ready for may never be
    /// called again. While the writer finishes, the job ends once it did:
    /// deleting the file earlier would let the writer write it again.
    func cancel() {
        lock.lock()
        isCancelled = true
        let isFinishing = isFinishing
        if isRunning {
            reader.cancelReading()
            writer.cancelWriting()
        }
        lock.unlock()
        if !isFinishing { fail(CancellationError()) }
    }

    /// `queue` is the only one to touch `output` and `input` from here on.
    /// Each sample is read and appended under the lock: AVFoundation crashes
    /// when `cancel` stops the reader or the writer in the middle.
    private func pump(_ output: AVAssetReaderTrackOutput, into input: AVAssetWriterInput, on queue: DispatchQueue, isVideo: Bool, done: @escaping @Sendable () -> Void) {
        nonisolated(unsafe) let output = output
        nonisolated(unsafe) let input = input
        input.requestMediaDataWhenReady(on: queue) { [self] in
            while input.isReadyForMoreMediaData {
                lock.lock()
                if isCancelled {
                    lock.unlock()
                    return done()
                }
                guard let sample = output.copyNextSampleBuffer() else {
                    input.markAsFinished()
                    lock.unlock()
                    return done()
                }
                let (appended, progress) = isVideo ? appendFrame(sample, to: input) : (input.append(sample), nil)
                guard appended else {
                    // The writer failed, out of space for instance, and asks
                    // no track for samples again: the other track stops as on
                    // a cancellation.
                    isCancelled = true
                    isRunning = false
                    reader.cancelReading()
                    lock.unlock()
                    fail(writer.error ?? CocoaError(.fileWriteUnknown))
                    return done()
                }
                lock.unlock()
                if let progress { onProgress?(progress) }
            }
        }
    }

    /// Drops the frames between two points of the grid, which caps the rate.
    /// Gives the share done once a frame is kept, and false once the writer
    /// refused it.
    private func appendFrame(_ sample: CMSampleBuffer, to input: AVAssetWriterInput) -> (appended: Bool, progress: Double?) {
        let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
        guard time + Self.gridTolerance >= nextFrameAt else { return (true, nil) }
        nextFrameAt = max(nextFrameAt + Self.frameInterval, time + Self.frameInterval - Self.gridTolerance)
        guard input.append(sample) else { return (false, nil) }
        return (true, durationSeconds > 0 ? min(1, time / durationSeconds) : nil)
    }

    private func finish() {
        lock.lock()
        let cancelled = isCancelled
        isRunning = false
        isFinishing = !cancelled && reader.status != .failed
        lock.unlock()
        if cancelled { return fail(CancellationError()) }
        if reader.status == .failed { return fail(reader.error ?? CocoaError(.fileReadUnknown)) }
        writer.finishWriting { [self] in
            lock.lock()
            let cancelledMeanwhile = isCancelled
            lock.unlock()
            if cancelledMeanwhile { return fail(CancellationError()) }
            guard writer.status == .completed else {
                return fail(writer.error ?? CocoaError(.fileWriteUnknown))
            }
            onProgress?(1)
            end(.success(()))
        }
    }

    private func fail(_ error: Error) {
        end(.failure(error))
    }

    /// A failure deletes what was written, unless the job already ended: a
    /// cancellation that comes once the video is written keeps it.
    private func end(_ result: Result<Void, Error>) {
        lock.lock()
        let completion = completion
        self.completion = nil
        lock.unlock()
        guard let completion else { return }
        if case .failure = result { try? FileManager.default.removeItem(at: destination) }
        completion(result)
    }
}
