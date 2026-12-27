import Foundation

/// How much of a long text in a window is worth showing. The reader of the screen and the practice Mac use the same rule.
public enum LongText {
    /// Apps that are one command line and nothing else. Code editors, which also hold files, are not among them.
    public static let shells = ["com.apple.terminal", "com.googlecode.iterm2", "dev.warp", "com.mitchellh.ghostty", "net.kovidgoyal.kitty", "org.alacritty", "io.alacritty", "co.zeit.hyper"]
    public static func isShell(_ bundle: String) -> Bool { let b = bundle.lowercased(); return shells.contains { b.hasPrefix($0) } }

    /// For the line of one control. `last`: the newest words stand at the end, as in a terminal.
    public static func line(_ s: String, last: Bool = false) -> String {
        if last { return s.count > 3000 ? "… \(tail(s, 3000))" : s }
        return s.count > 900 ? "\(s.prefix(600)) … \(s.suffix(250))" : s
    }
    /// The end of a text, from the start of a line where there is one, so that no word and no key is cut in two.
    static func tail(_ s: String, _ n: Int) -> Substring {
        guard s.count > n else { return s[...] }
        let t = s.suffix(n); return t.firstIndex(where: \.isNewline).map { t[t.index(after: $0)...] } ?? t
    }
    /// The whole of what the lines show cut off, so that the passages that fit the request can be found in it. Empty when nothing was cut.
    public static func whole(_ s: [ScreenElement], shell: Bool) -> String {
        s.filter { !$0.isWeb && !$0.isFromPicture && ($0.value?.count ?? 0) > (shell ? 3000 : 900) }.map { String(tail($0.value!, 200_000)) }.joined(separator: "\n")
    }
}
