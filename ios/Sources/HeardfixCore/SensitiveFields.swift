import Foundation

/// The sensitive fields of the appendix of the API contract: secrets,
/// payment and identity numbers, which no screenshot needs, whatever the
/// `maskFields` option says.
package enum SensitiveFields {
    /// The color of the boxes covering a screenshot, `#3a3a3a`, the same on
    /// every SDK.
    package static let coverColor: (red: UInt8, green: UInt8, blue: UInt8) = (0x3A, 0x3A, 0x3A)

    /// Whether the `accessibilityIdentifier` of a field names a secret.
    package static func isSensitiveIdentifier(_ identifier: String) -> Bool {
        let lowercase = identifier.lowercased()
        return identifierKeywords.contains { lowercase.contains($0) }
    }

    /// Whether the raw value of the `textContentType` of a field, or an
    /// autofill hint of another platform, asks for a secret or a card.
    package static func isSensitiveHint(_ hint: String) -> Bool {
        let word = String(hint.lowercased().unicodeScalars.filter(lettersAndDigits.contains))
        return secretHintWords.contains { word.contains($0) } || paymentHintPrefixes.contains { word.hasPrefix($0) }
    }

    /// Whether what a field holds is shaped like an IBAN or a French social
    /// security number.
    package static func isSensitiveValue(_ value: String) -> Bool {
        let trimmed = ReportFormRules.trimmed(value)
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        return [ibanValue, socialSecurityValue].contains { $0.firstMatch(in: trimmed, range: range) != nil }
            || isCardNumber(trimmed)
    }

    private static func isCardNumber(_ value: String) -> Bool {
        let digits = value.unicodeScalars.filter { !CharacterSet.whitespaces.contains($0) && $0 != "-" }
        guard cardDigitCount.contains(digits.count), digits.allSatisfy(asciiDigits.contains) else { return false }
        return passesLuhnCheck(digits.map { Int($0.value - asciiZero) })
    }

    /// Every second digit from the right is doubled, 9 less when over 9, and
    /// the sum must end with 0.
    private static func passesLuhnCheck(_ digits: [Int]) -> Bool {
        let sum = digits.reversed().enumerated().reduce(0) { total, item in
            let weighted = item.offset % luhnWeight == 1 ? item.element * luhnWeight : item.element
            return total + (weighted > luhnDoubledDigitMax ? weighted - luhnDoubledDigitMax : weighted)
        }
        return sum % decimalBase == 0
    }

    // `password` and `passe` (mot de passe): a password the user shows in
    // clear often turns into a plain field.
    private static let identifierKeywords = ["password", "passe", "pwd", "mdp", "otp", "iban", "ssn", "secu", "cvv", "cvc"]
    private static let secretHintWords = ["password", "otp", "onetimecode"]
    private static let paymentHintPrefixes = ["creditcard", "cc"]
    private static let cardDigitCount = 13...19
    private static let asciiDigits = CharacterSet(charactersIn: "0123456789")
    private static let asciiZero = UnicodeScalar("0").value
    private static let luhnWeight = 2
    private static let luhnDoubledDigitMax = 9
    private static let decimalBase = 10
    private static let lettersAndDigits = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789")
    // ASCII digits, as the other SDKs read them: `\d` would take other scripts.
    private static let ibanValue = try! NSRegularExpression(
        pattern: #"^[A-Z]{2}[0-9]{2}(?:\s?[A-Z0-9]){11,30}$"#,
        options: .caseInsensitive
    )
    // Sex, year, month, department (2A and 2B for Corsica), town, order, key.
    private static let socialSecurityValue = try! NSRegularExpression(
        pattern: #"^[12]\s?[0-9]{2}\s?[0-9]{2}\s?(?:[0-9]{2}|2A|2B)\s?[0-9]{3}\s?[0-9]{3}(?:\s?[0-9]{2})?$"#,
        options: .caseInsensitive
    )
}
