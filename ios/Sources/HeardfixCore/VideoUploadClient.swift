import Foundation

/// Sends the video of a received report to its signed `video_upload_url`, in
/// chunks, with the core of the tus 1.0 protocol. The back office holds the
/// offset: each attempt starts by asking it, so that an upload the network or
/// the app stopped resumes where the back office stopped.
package struct VideoUploadClient: Sendable {
    static let tusVersion = "1.0.0"
    static let maxChunkSizeHeader = "Heardfix-Max-Chunk-Size"
    private static let offsetStatuses: Set<Int> = [HTTPStatus.ok, HTTPStatus.noContent]

    private let transport: HTTPTransport

    package init(transport: HTTPTransport) {
        self.transport = transport
    }

    /// Sends what the back office lacks, and returns the answer that ended the
    /// attempt: `204` once the video is complete.
    func upload(_ video: QueuedVideo) async -> SendResult {
        do {
            let file = try FileHandle(forReadingFrom: video.fileURL)
            defer { file.closeFile() }
            return try await sendMissingChunks(of: file, to: video.uploadURL)
        } catch {
            return .networkError
        }
    }

    private func sendMissingChunks(of file: FileHandle, to uploadURL: URL) async throws -> SendResult {
        let length = Int64(file.seekToEndOfFile())
        var answer = try await head(uploadURL)
        // Without the header, the back office takes 1 MiB at most. A size under a byte would never move the offset.
        let chunkBytes = max(1, answer.header(Self.maxChunkSizeHeader).flatMap { Int($0) } ?? Limits.Video.defaultMaxChunkBytes)
        while let offset = Self.offset(in: answer) {
            if offset >= length { return SendResult(statusCode: HTTPStatus.noContent) }
            answer = try await patch(uploadURL, file: file, offset: offset, chunkBytes: chunkBytes)
            if answer.statusCode == HTTPStatus.conflict {
                answer = try await head(uploadURL)
            }
            // The back office keeps the very offset it gave: try later rather than send the chunk again and again.
            if Self.offset(in: answer) == offset { return SendResult(statusCode: HTTPStatus.conflict) }
        }
        return Self.result(of: answer)
    }

    private func head(_ uploadURL: URL) async throws -> HTTPResponse {
        try await transport.send(
            HTTPRequest(method: "HEAD", url: uploadURL, headers: ["Tus-Resumable": Self.tusVersion], timeouts: .videoChunk),
            onBytesSent: nil
        )
    }

    private func patch(_ uploadURL: URL, file: FileHandle, offset: Int64, chunkBytes: Int) async throws -> HTTPResponse {
        file.seek(toFileOffset: UInt64(offset))
        let chunk = file.readData(ofLength: chunkBytes)
        let headers = [
            "Tus-Resumable": Self.tusVersion,
            "Content-Type": "application/offset+octet-stream",
            "Upload-Offset": String(offset),
        ]
        return try await transport.send(
            HTTPRequest(method: "PATCH", url: uploadURL, headers: headers, body: chunk, timeouts: .videoChunk),
            onBytesSent: nil
        )
    }

    /// The bytes the back office holds, nil when it answered anything else.
    private static func offset(in answer: HTTPResponse) -> Int64? {
        guard offsetStatuses.contains(answer.statusCode) else { return nil }
        return answer.header("Upload-Offset").flatMap { Int64($0) }
    }

    /// An offset answer without its offset gives nothing to resume from: it is
    /// retried as a network error.
    private static func result(of answer: HTTPResponse) -> SendResult {
        if offsetStatuses.contains(answer.statusCode) { return .networkError }
        return SendResult(
            statusCode: answer.statusCode,
            retryAfterSeconds: SendResult.retryAfterSeconds(header: answer.header("Retry-After"))
        )
    }
}
