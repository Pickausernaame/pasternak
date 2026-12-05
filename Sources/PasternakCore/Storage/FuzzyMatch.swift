/// Subsequence match: every needle character appears in order. Higher score = tighter match.
enum FuzzyMatch {
    static func score(_ needle: [Character], in haystack: String) -> Int? {
        guard !needle.isEmpty else { return nil }
        var i = 0, score = 0, lastHit = -2, pos = 0
        for c in haystack {
            if i < needle.count, c == needle[i] {
                score += pos == lastHit + 1 ? 3 : 1  // consecutive letters count more
                lastHit = pos
                i += 1
            }
            pos += 1
        }
        guard i == needle.count else { return nil }
        return score * 1000 - min(pos, 999)  // ties: shorter text first
    }
}
