import Foundation

public struct SecretMatch: Equatable, Sendable {
    public var rule: String
    public var secret: String
}

/// Detects API keys, tokens and private keys in copied text.
/// Order: provider rules (gitleaks) → generic `KEY=value` → entropy of a single token.
public enum SecretDetector {
    static let maxScanLength = 64 * 1024

    private struct Compiled: @unchecked Sendable {
        let rule: SecretRule
        let regex: NSRegularExpression
    }

    private static let providers: [Compiled] = SecretRules.providers.compactMap(compile)
    private static let generic: Compiled? = compile(SecretRules.generic)
    private static let lettersOnly = try! NSRegularExpression(pattern: "^[a-zA-Z_.-]+$")
    private static let uuid = try! NSRegularExpression(
        pattern: "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$")
    private static let hex = try! NSRegularExpression(pattern: "^[0-9a-fA-F]{1,64}$")
    private static let tokenCharset = try! NSRegularExpression(pattern: "^[A-Za-z0-9+/=_.-]+$")

    private static func compile(_ rule: SecretRule) -> Compiled? {
        (try? NSRegularExpression(pattern: rule.pattern)).map { Compiled(rule: rule, regex: $0) }
    }

    public static func detect(_ text: String) -> SecretMatch? {
        guard !text.isEmpty, text.utf8.count <= maxScanLength else { return nil }
        for p in providers {
            if let secret = matchedSecret(p, in: text) { return SecretMatch(rule: p.rule.id, secret: secret) }
        }
        if let g = generic, let secret = matchedSecret(g, in: text), !matches(lettersOnly, secret) {
            return SecretMatch(rule: g.rule.id, secret: secret)
        }
        let token = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if looksLikeRandomToken(token) { return SecretMatch(rule: "high-entropy", secret: token) }
        return nil
    }

    /// `sbx-*****ew`: keeps a short prefix up to the last `-`/`_` in the first 16 characters and the last 2 characters.
    public static func mask(_ value: String) -> String {
        let stars = "*****"
        if let newline = value.firstIndex(where: \.isNewline) {
            return String(value[..<newline]) + " " + stars
        }
        let chars = Array(value)
        guard chars.count >= 12 else { return stars }
        let head = chars.prefix(16)
        let prefix = head.lastIndex(where: { $0 == "-" || $0 == "_" }).map { String(chars[...$0]) } ?? ""
        return prefix + stars + String(chars.suffix(2))
    }

    static func entropy(_ s: String) -> Double {
        guard !s.isEmpty else { return 0 }
        var counts: [Character: Int] = [:]
        for c in s { counts[c, default: 0] += 1 }
        let n = Double(s.count)
        return counts.values.reduce(0) { acc, c in
            let p = Double(c) / n
            return acc - p * log2(p)
        }
    }

    private static func matchedSecret(_ c: Compiled, in text: String) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        for m in c.regex.matches(in: text, range: range) {
            let r = (m.numberOfRanges > 1 && m.range(at: 1).location != NSNotFound) ? m.range(at: 1) : m.range
            guard let sr = Range(r, in: text) else { continue }
            let secret = String(text[sr])
            if c.rule.minEntropy == 0 || entropy(secret) >= c.rule.minEntropy { return secret }
        }
        return nil
    }

    private static func matches(_ regex: NSRegularExpression, _ s: String) -> Bool {
        regex.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    private static func looksLikeRandomToken(_ t: String) -> Bool {
        let n = t.count
        guard (20...256).contains(n), matches(tokenCharset, t),
              !t.contains("://"), !t.hasPrefix("/"), !t.hasPrefix("~"), !t.hasPrefix("\\"),
              !matches(uuid, t), !matches(hex, t) else { return false }
        let digits = t.filter(\.isNumber).count
        guard digits * 10 >= n, t.contains(where: \.isUppercase), t.contains(where: \.isLowercase) else { return false }
        return entropy(t) >= (n < 32 ? 4.0 : 4.3)
    }
}
