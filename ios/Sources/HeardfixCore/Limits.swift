import Foundation

/// The limits and delays of the appendix of the API contract, the values of
/// `sdk-spec/limits.json`, which a test compares them to.
package enum Limits {
    package enum Report {
        static let titleMinLength = 3
        static let titleMaxLength = 120
        static let descriptionMaxLength = 5000
        static let emailMaxBytes = 254
        package static let maxImages = 3
        package static let maxImageBytes = 10 * bytesPerMebibyte
        static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic"]
    }

    package enum Video {
        package static let maxBytes = 40 * bytesPerMebibyte
        package static let maxDurationSeconds = 180
        static let defaultMaxChunkBytes = bytesPerMebibyte
        static let requestTimeoutSeconds = 120
    }

    enum Diagnostics {
        static let maxLogs = 200
        static let maxErrors = 20
        static let maxSentryEventIds = 20
        static let messageMaxLength = 2000
        static let stacktraceMaxLength = 20000
        static let truncationMarker = "[truncated]"
    }

    enum Queue {
        static let maxReports = 10
        static let maxAgeDays = 7
        static let maxAge: TimeInterval = TimeInterval(maxAgeDays) * secondsPerDay
    }

    enum Retry {
        static let firstDelaySeconds = 30
        static let maxDelaySeconds = 1800
    }

    enum Sending {
        static let stalledAfterSeconds = 20
        static let answerTimeoutSeconds = 60
    }

    enum SentReports {
        static let maxReports = 100
        static let retentionMonths = 13
    }

    enum Shake {
        static let pauseAfterDeclineMinutes = 10
    }

    static let bytesPerMebibyte = 1024 * 1024
    static let secondsPerDay: TimeInterval = 24 * 60 * 60
}
