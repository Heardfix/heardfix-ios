import Foundation

/// One line for the console of the developer: what the back office answered
/// and what Heardfix does next. The user only reads "No connection" while a
/// report waits.
enum AttemptDescription {
    static func report(_ reportId: String, result: SendResult, outcome: SendOutcome) -> String {
        "Heardfix report \(reportId): \(answer(of: result)). \(nextStep(of: outcome))"
    }

    /// The signed address of a video answers other statuses than a report:
    /// the status code alone, see the upload section of the contract.
    static func video(_ reportId: String, result: SendResult, outcome: SendOutcome) -> String {
        let answer = result.statusCode.map { "HTTP \($0)" } ?? noAnswer
        return "Heardfix video of report \(reportId): \(answer). \(nextStep(of: outcome))"
    }

    private static let noAnswer = "no answer from the back office (network error or timeout)"

    private static func answer(of result: SendResult) -> String {
        guard let statusCode = result.statusCode else { return noAnswer }
        return "HTTP \(statusCode)\(reason(of: statusCode, result: result))"
    }

    private static func reason(of statusCode: Int, result: SendResult) -> String {
        switch statusCode {
        case HTTPStatus.ok:
            ", already received"
        case HTTPStatus.created:
            ""
        case HTTPStatus.unauthorized, HTTPStatus.forbidden:
            ", the back office does not accept the authentication of this app. Check the app key and the "
                + "authentication methods of the app in the back office: key_only, or firebase_app_check with appCheckToken"
        case HTTPStatus.paymentRequired:
            ", the organization reached the reception ceiling of its plan, or its storage ceiling"
        case HTTPStatus.tooManyRequests where result.isReceptionCeiling:
            ", the organization reached the reception ceiling of its plan"
        case HTTPStatus.tooManyRequests:
            ", a rate limit or the daily limit of the app is reached"
        case HTTPStatus.notFound:
            ", the back office does not know this app key"
        case HTTPStatus.firstServerError...:
            ", the back office failed"
        default:
            ", see the API contract for this status"
        }
    }

    private static func nextStep(of outcome: SendOutcome) -> String {
        switch outcome {
        case .delivered: "Sent."
        case .dropped: "Dropped."
        case let .retry(later): "Sent again in \(later.delaySeconds) s."
        }
    }
}
