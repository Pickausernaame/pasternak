import Testing
@testable import PasternakCore

private let anthropicKey = "sk-ant-api03-" + String(repeating: "aB3_x-Z9", count: 11) + "aB3_x" + "AA"
private let pemBody = String(repeating: "b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQ", count: 3)
private let pem = "-----BEGIN OPENSSH PRIVATE KEY-----\n" + pemBody + "\n-----END OPENSSH PRIVATE KEY-----"
private let positives: [(String, String)] = [
    ("ghp_aB3dE5fG7hJ9kL1mN3pQ5rS7tU9vW1xY3zA5", "github-pat"),
    ("AKIA" + "Z7QW3ERT5YUI2OPL", "aws-access-token"),
    (anthropicKey, "anthropic-api-key"),
    (pem, "private-key"),
    ("OPENAI_API_KEY=Zx81kQp2Lm4Nv7Rt9Wb3Yc6", "generic-api-key"),
    ("Zx81kQp2Lm4Nv7Rt9Wb3" + "Yc6Hd5Fg0Js8Ke1Ua2Vi", "high-entropy"),
]
private let negatives: [String] = [
    "The quick brown fox jumps over the lazy dog, then copies some text.",
    "let items = store.search(query).filter { $0.kind == .text }",
    "https://grafana.example.com/d/ceph-osd?from=now-6h&to=now",
    "/Users/me/Library/Application Support/Pasternak/history.sealed",
    "3F2504E0-4F89-11D3-9A0C-0305E82C3301",
    "da39a3ee5e6b4b0d3255bfef95601890afd80709",
    "d41d8cd98f00b204e9800998ecf8427e",
    "NSPasteboardTypeFileURLPromiseIdentifier",
    "Intel N100",
]

struct SecretDetectorTests {
    @Test(arguments: positives)
    func detectsProviderKeys(text: String, rule: String) {
        #expect(SecretDetector.detect(text)?.rule == rule)
    }

    @Test(arguments: negatives)
    func detectorIgnoresNonSecrets(text: String) {
        #expect(SecretDetector.detect(text) == nil)
    }

    @Test func mask() {
        #expect(SecretDetector.mask("sbx-9f8a7b6c5d4e3few") == "sbx-*****ew")
        #expect(SecretDetector.mask("ghp_aB3dE5fG7hJ9kL1mN3pQ5rS7tU9vW1xY3zF2") == "ghp_*****F2")
        #expect(SecretDetector.mask(anthropicKey) == "sk-ant-api03-*****AA")
        #expect(SecretDetector.mask("Zx81kQp2Lm4Nv7Rt9Wb3Yc") == "*****Yc")
        #expect(SecretDetector.mask("hunter2") == "*****")
        #expect(SecretDetector.mask(pem) == "-----BEGIN OPENSSH PRIVATE KEY----- *****")
    }
}
