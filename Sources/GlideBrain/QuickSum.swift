import GlideKit

/// A plain sum worked out on the spot, for the quick commands. "48 × 17 = 816". Nil unless it is certain.
public enum QuickSum {
    @Sendable public static func answer(_ text: String, _ language: Language) -> String? { Arithmetic.parse(text, language)?.sentence(language) }
}
