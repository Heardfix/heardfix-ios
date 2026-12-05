import Foundation

/// The field rules of the contract, checked before a report is queued so that
/// the back office never refuses it. Texts count their Unicode code points, as
/// the back office does, never their graphemes: a letter followed by its
/// combining accent counts twice. The email counts its UTF-8 bytes.
public enum ReportFormRules {
    public static func isValidTitle(_ title: String) -> Bool {
        let length = codePointCount(trimmed(title))
        return length >= Limits.Report.titleMinLength && length <= Limits.Report.titleMaxLength
    }

    public static func isValidDescription(_ description: String) -> Bool {
        let length = codePointCount(trimmed(description))
        return length > 0 && length <= Limits.Report.descriptionMaxLength
    }

    /// The email is optional: a blank one is valid.
    public static func isValidEmail(_ email: String) -> Bool {
        let value = trimmed(email)
        if value.isEmpty { return true }
        let range = NSRange(value.startIndex..., in: value)
        return value.utf8.count <= Limits.Report.emailMaxBytes
            && emailPattern.firstMatch(in: value, range: range) != nil
    }

    static func codePointCount(_ text: String) -> Int {
        text.unicodeScalars.count
    }

    /// Trimmed as Dart and PHP trim: spaces, tabs and line breaks at both ends.
    package static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // Dot atoms on both sides, as the RFC check of the back office requires:
    // no leading, trailing or doubled dot, no hyphen at either end of a label.
    private static let localAtom = #"[\p{L}0-9!#$%&'*+/=?^_`{|}~-]+"#
    private static let domainLabel = #"[\p{L}0-9](?:[\p{L}0-9-]*[\p{L}0-9])?"#
    private static let emailPattern = try! NSRegularExpression(
        pattern: "^\(localAtom)(?:\\.\(localAtom))*@\(domainLabel)(?:\\.\(domainLabel))+$"
    )
}

/// Cuts a diagnostic text over `maxLength` code points to its first ones
/// followed by the truncation marker, `maxLength` code points in all.
func truncateToLimit(_ text: String, maxLength: Int) -> String {
    let codePoints = text.unicodeScalars
    if codePoints.count <= maxLength { return text }
    let marker = Limits.Diagnostics.truncationMarker
    var kept = String.UnicodeScalarView()
    kept.append(contentsOf: codePoints.prefix(maxLength - marker.unicodeScalars.count))
    return String(kept) + marker
}
