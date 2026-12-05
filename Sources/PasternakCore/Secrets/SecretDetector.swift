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

    /// `sbx-*****ew`. Only detected keys keep a prefix: a provider's prefix (up to the last `-`/`_`
    /// in the first 16 characters) or, for other detections, a short leading tag like `sbx-`.
    /// Passwords and manual secrets show only the last 2 characters; multi-line text only a PEM header.
    public static func mask(_ value: String, reason: SecretReason? = nil) -> String {
        let stars = "*****"
        let detected: String? = if case .detected(let rule) = reason { rule } else { nil }
        if let newline = value.firstIndex(where: \.isNewline) {
            let first = value[..<newline]
            if first.hasPrefix("-----BEGIN") { return first + " " + stars }
            // A `.env` block: names stay, values are hidden only where they look secret.
            let lines = value.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            let pairs = lines.compactMap { assignment($0) }
            guard detected != nil, !pairs.isEmpty, pairs.count == lines.count else { return stars }
            return pairs.map { isSecretAssignment($0) ? $0.name + stars : $0.name + $0.value }
                .joined(separator: "\n")
        }
        // `NAME=value`: the name is not secret, only the value is masked.
        if detected != nil, let a = assignment(value) {
            return a.name + (a.value.count >= 12 ? stars + String(a.value.suffix(2)) : stars)
        }
        let chars = Array(value)
        guard chars.count >= 12 else { return stars }
        var prefix = ""
        if let rule = detected {
            if providerIDs.contains(rule) {
                prefix = chars.prefix(16).lastIndex(where: { $0 == "-" || $0 == "_" }).map { String(chars[...$0]) } ?? ""
            } else if let r = value.range(of: #"^[A-Za-z]{1,4}[-_]"#, options: .regularExpression) {
                prefix = String(value[r])
            }
        }
        return prefix + stars + String(chars.suffix(2))
    }

    private static let assignmentPattern = try! NSRegularExpression(
        pattern: #"^\s*((?:export\s+)?[A-Za-z_][A-Za-z0-9_.-]*\s*(?::=|=|:)\s*)(\S.*)$"#)

    private static let secretName = try! NSRegularExpression(
        pattern: #"(?i)key|secret|token|pass|pwd|auth|credential|private|cert|salt|dsn|cookie|session"#)
    private static let urlCredentials = try! NSRegularExpression(pattern: #"://[^/\s:@]+:[^/\s@]+@"#)

    /// One line of a `.env` block: secret if the name says so, the value carries credentials, or the detector fires.
    private static func isSecretAssignment(_ a: (name: String, value: String)) -> Bool {
        matches(secretName, a.name) || matches(urlCredentials, a.value)
            || detect(a.name + a.value) != nil || detect(a.value) != nil
    }

    /// Splits `NAME=value` / `NAME: value` / `export NAME=value` into the visible name part and the value.
    private static func assignment(_ line: String) -> (name: String, value: String)? {
        guard let m = assignmentPattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let n = Range(m.range(at: 1), in: line), let v = Range(m.range(at: 2), in: line) else { return nil }
        return (String(line[n]), String(line[v]))
    }

    private static let providerIDs = Set(SecretRules.providers.map(\.id))
    private static let fileExtension = try! NSRegularExpression(pattern: #"\.[A-Za-z][A-Za-z0-9]{1,4}$"#)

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
              !t.contains("/") || t.contains("+"),  // paths and branch names; base64 keeps `+`
              t.filter({ "-_.".contains($0) }).count < 3,  // slugs like Name-v2.3.1-Release
              !matches(fileExtension, t),
              !matches(uuid, t), !matches(hex, t) else { return false }
        let digits = t.filter(\.isNumber).count
        guard digits * 10 >= n, t.contains(where: \.isUppercase), t.contains(where: \.isLowercase) else { return false }
        return entropy(t) >= (n < 32 ? 4.0 : 4.3)
    }
}
