import Foundation

/// Back-to-back dictations with no typing, clicking, or app switch between
/// them read as one sentence. The next paste joins the previous one with a
/// space and sentence-aware capitalization; any user input ends the
/// continuation.
struct Continuation {
    private var previous: (revision: Int, text: String)?

    /// `next` joined onto the previous paste when `revision` is still the
    /// same input session; `nil` means the paste stands alone.
    func join(revision: Int, next: String) -> String? {
        guard let previous = previous, previous.revision == revision else { return nil }
        return Self.join(previous.text, next)
    }

    mutating func record(revision: Int, inserted: String) {
        previous = (revision, inserted)
    }

    mutating func clear() {
        previous = nil
    }

    private static func join(_ previous: String, _ next: String) -> String {
        let sentenceStart = endsSentence(previous)
        var joined = setInitialCase(next, uppercase: sentenceStart)
        if let prev = previous.last, let first = joined.first, needsJoinSpace(previous: prev, first: first) {
            joined.insert(" ", at: joined.startIndex)
        }
        return joined
    }

    private static func needsJoinSpace(previous: Character, first: Character) -> Bool {
        if previous.isWhitespace || first.isWhitespace || isOpening(previous) || isClosing(first) {
            return false
        }
        return true
    }

    private static func endsSentence(_ text: String) -> Bool {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let trailing: Set<Character> = ["'", "\"", "”", "’", "»", ")", "]", "}"]
        while let last = s.last, trailing.contains(last) { s.removeLast() }
        guard let last = s.last else { return false }
        return ".?!؟".contains(last)
    }

    private static func isOpening(_ c: Character) -> Bool { "([{“".contains(c) }
    private static func isClosing(_ c: Character) -> Bool { ",.?!;:)]}”،؛؟".contains(c) }

    private static func setInitialCase(_ text: String, uppercase: Bool) -> String {
        guard let (index, character) = text.enumerated().first(where: { $0.element.isLetter }) else {
            return text
        }
        if uppercase && character.isLowercase {
            return replaceCharacter(text, at: index, with: String(character).uppercased())
        }
        if !uppercase && character.isUppercase && sentenceInitialWord(text, start: index) {
            return replaceCharacter(text, at: index, with: String(character).lowercased())
        }
        return text
    }

    private static func replaceCharacter(_ text: String, at offset: Int, with replacement: String) -> String {
        var chars = Array(text)
        chars.replaceSubrange(offset...offset, with: replacement)
        return String(chars)
    }

    /// Words that start a clause, joined in lowercase when an earlier
    /// dictation left the sentence open. Names and acronyms are untouched.
    private static let englishClauseWords: Set<String> = [
        "a", "an", "and", "as", "because", "but", "for", "if", "nor", "or", "so", "the", "then",
        "though", "to", "when", "while", "yet",
    ]

    private static func sentenceInitialWord(_ text: String, start: Int) -> Bool {
        let chars = Array(text)
        let word = String(chars[start...].prefix { $0.isLetter || $0 == "'" || $0 == "’" })
        // An all-caps word ("UN", "OR") is an acronym, not a capitalized word.
        if word.dropFirst().contains(where: { $0.isUppercase }) { return false }
        return englishClauseWords.contains(word.lowercased())
    }
}

/// Spacing rules for pasting after an arbitrary character before the caret.
enum SmartSpacing {
    static func needsLeadingSpace(previous: Character, text: String) -> Bool {
        guard let first = text.first else { return false }
        if first.isWhitespace || isClosing(first) { return false }
        return previous.isLetter || previous.isNumber
            || ".,;:!?…)]}\"”’»،؛؟".contains(previous)
    }

    private static func isClosing(_ c: Character) -> Bool { ",.?!;:)]}،؛؟".contains(c) }
}
