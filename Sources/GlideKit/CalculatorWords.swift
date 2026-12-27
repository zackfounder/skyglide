import Foundation

/// "What is 48 times 17? Work it out in Calculator": the app is named behind the sum.
public enum CalculatorWords {
    private static let tail = try! NSRegularExpression(pattern: "[ ,.;:?!]*(?:(?:and |then |et |puis )?(?:work (?:it|that) out|calculate it|do it|do that|show me|show it|show that|fais-le|fais ça|montre-le|calcule-le|calcule ça)\\s+)?(?:in|on|with|using|dans|sur|avec|à) (?:the |my |la |ma )?(?:calculator|calculatrice|calculette)(?: app)?(?:,? (?:please|stp|s'il te pla[iî]t))?[ .?!]*$", options: .caseInsensitive)
    public static func cut(_ t: String) -> String { tail.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: "") }
    public static func isNamed(_ t: String) -> Bool { cut(t) != t }
}
