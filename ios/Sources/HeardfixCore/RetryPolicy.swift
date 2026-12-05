import Foundation

/// What one attempt got from the back office. A nil `statusCode` is a network
/// error or a timeout.
struct SendResult: Sendable, Equatable {
    var statusCode: Int?
    var retryAfterSeconds: Int?
    /// The body carries `"code": "reception_ceiling"`.
    var isReceptionCeiling: Bool
    /// Where to upload the video the report declares, from a `201` or `200`.
    var videoUploadURL: URL?

    init(statusCode: Int?, retryAfterSeconds: Int? = nil, isReceptionCeiling: Bool = false, videoUploadURL: URL? = nil) {
        self.statusCode = statusCode
        self.retryAfterSeconds = retryAfterSeconds
        self.isReceptionCeiling = isReceptionCeiling
        self.videoUploadURL = videoUploadURL
    }

    static let networkError = SendResult(statusCode: nil)

    /// A `Retry-After` header in seconds, nil when absent or not a number.
    static func retryAfterSeconds(header: String?) -> Int? {
        header.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
    }
}

/// What the queue does with a report, or a video, after an attempt.
package enum SendOutcome: Sendable, Equatable {
    /// The back office has it: it leaves the queue.
    case delivered
    /// The back office will never accept it: it is dropped.
    case dropped(statusCode: Int, isReceptionCeiling: Bool)
    /// It stays, and goes again after `delaySeconds`.
    case retry(RetryLater)

    /// The organization reached the reception ceiling of its plan, or its
    /// storage ceiling: the user is told to contact the developer of the app.
    var isReceptionCeiling: Bool {
        switch self {
        case .delivered: false
        case let .dropped(_, isReceptionCeiling): isReceptionCeiling
        case let .retry(later): later.isReceptionCeiling
        }
    }
}

package struct RetryLater: Sendable, Equatable {
    var delaySeconds: Int
    /// Answered `429`: the delay holds even at app start.
    var isRateLimited: Bool
    /// Answered `401` or `403`: the key or the authentication of the app is
    /// refused.
    var isAuthenticationRefused: Bool
    var isReceptionCeiling: Bool

    init(delaySeconds: Int, isRateLimited: Bool = false, isAuthenticationRefused: Bool = false, isReceptionCeiling: Bool = false) {
        self.delaySeconds = delaySeconds
        self.isRateLimited = isRateLimited
        self.isAuthenticationRefused = isAuthenticationRefused
        self.isReceptionCeiling = isReceptionCeiling
    }
}

/// The status table of the contract: what a report, or a video, becomes after
/// each answer.
enum RetryPolicy {
    /// `attempt` counts the earlier failed attempts of the report.
    static func outcome(of result: SendResult, attempt: Int) -> SendOutcome {
        guard let statusCode = result.statusCode else { return .retry(RetryLater(delaySeconds: backoffSeconds(attempt))) }
        switch statusCode {
        case HTTPStatus.ok, HTTPStatus.created:
            return .delivered
        case HTTPStatus.paymentRequired:
            return .dropped(statusCode: statusCode, isReceptionCeiling: true)
        case HTTPStatus.tooManyRequests:
            return rateLimited(result, attempt: attempt)
        case HTTPStatus.unauthorized, HTTPStatus.forbidden:
            return .retry(RetryLater(delaySeconds: backoffSeconds(attempt), isAuthenticationRefused: true))
        case HTTPStatus.firstServerError...:
            return .retry(RetryLater(delaySeconds: backoffSeconds(attempt)))
        default:
            return .dropped(statusCode: statusCode, isReceptionCeiling: false)
        }
    }

    /// `attempt` counts the earlier failed uploads of the video. A `409` that
    /// reaches here followed a `HEAD` whose offset the back office refused in
    /// turn: the upload starts again later, from a new `HEAD`.
    static func videoOutcome(of result: SendResult, attempt: Int) -> SendOutcome {
        guard let statusCode = result.statusCode else { return .retry(RetryLater(delaySeconds: backoffSeconds(attempt))) }
        switch statusCode {
        case HTTPStatus.ok, HTTPStatus.noContent:
            return .delivered
        case HTTPStatus.tooManyRequests:
            return .retry(RetryLater(delaySeconds: result.retryAfterSeconds ?? backoffSeconds(attempt), isRateLimited: true))
        case HTTPStatus.conflict, HTTPStatus.firstServerError...:
            return .retry(RetryLater(delaySeconds: backoffSeconds(attempt)))
        default:
            return .dropped(statusCode: statusCode, isReceptionCeiling: false)
        }
    }

    /// Doubles from the first delay at each attempt, up to the longest.
    static func backoffSeconds(_ attempt: Int) -> Int {
        var delay = Limits.Retry.firstDelaySeconds
        for _ in 0 ..< max(0, attempt) where delay < Limits.Retry.maxDelaySeconds {
            delay *= 2
        }
        return min(delay, Limits.Retry.maxDelaySeconds)
    }

    /// A delay longer than the queue keeps a report would only hold its place
    /// until it expires: it is dropped now.
    private static func rateLimited(_ result: SendResult, attempt: Int) -> SendOutcome {
        if let retryAfter = result.retryAfterSeconds, TimeInterval(retryAfter) > Limits.Queue.maxAge {
            return .dropped(statusCode: HTTPStatus.tooManyRequests, isReceptionCeiling: result.isReceptionCeiling)
        }
        let delay = result.retryAfterSeconds ?? backoffSeconds(attempt)
        return .retry(RetryLater(delaySeconds: delay, isRateLimited: true, isReceptionCeiling: result.isReceptionCeiling))
    }
}

/// The HTTP statuses the contract names.
public enum HTTPStatus {
    public static let ok = 200
    public static let created = 201
    public static let noContent = 204
    public static let unauthorized = 401
    public static let paymentRequired = 402
    public static let forbidden = 403
    public static let notFound = 404
    public static let conflict = 409
    public static let preconditionFailed = 412
    public static let payloadTooLarge = 413
    public static let tooManyRequests = 429
    public static let firstServerError = 500
}
