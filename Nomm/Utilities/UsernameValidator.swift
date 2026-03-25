import Foundation

enum UsernameValidator {
    static let minLength = 3
    static let maxLength = 20

    /// Returns an error message if the username is invalid, or nil if valid.
    /// Returns nil for empty input (no error shown until user starts typing).
    static func validate(_ username: String) -> String? {
        let t = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if t.count < minLength { return "Must be at least \(minLength) characters" }
        if t.count > maxLength { return "Must be \(maxLength) characters or fewer" }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_"))
        if t.unicodeScalars.contains(where: { !allowed.contains($0) }) {
            return "Letters, numbers, and underscores only"
        }
        return nil
    }

    /// Clamp input to max length (for onChange handlers).
    static func clamp(_ input: String) -> String {
        input.count > maxLength ? String(input.prefix(maxLength)) : input
    }
}
