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
    "MyDocument_2024-03-15_Final.pdf",
    "feature/ABC-123-add-OAuth2-login",
    "ProjectName-v2.3.1-Release-Build42",
    "author: John_Smith_1985",
    "keyboard, Logitech-MX-Keys-2023",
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
        let entropy = SecretReason.detected("high-entropy")
        #expect(SecretDetector.mask("sbx-9f8a7b6c5d4e3few", reason: entropy) == "sbx-*****ew")
        #expect(SecretDetector.mask("ghp_aB3dE5fG7hJ9kL1mN3pQ5rS7tU9vW1xY3zF2", reason: .detected("github-pat")) == "ghp_*****F2")
        #expect(SecretDetector.mask(anthropicKey, reason: .detected("anthropic-api-key")) == "sk-ant-api03-*****AA")
        #expect(SecretDetector.mask("Zx81kQp2Lm4Nv7Rt9Wb3Yc", reason: entropy) == "*****Yc")
        #expect(SecretDetector.mask("hunter2", reason: .manual) == "*****")
        #expect(SecretDetector.mask(pem, reason: .detected("private-key")) == "-----BEGIN OPENSSH PRIVATE KEY----- *****")
    }

    @Test func maskNeverShowsMostOfAPassword() {
        // Passwords and unknown formats keep no prefix; multi-line text shows nothing but a PEM header.
        #expect(SecretDetector.mask("abcdEf-ghij2k-lmnopq", reason: .concealedMarker) == "*****pq")
        #expect(SecretDetector.mask("pw_secret_hunter2x", reason: .manual) == "*****2x")
        #expect(SecretDetector.mask("abcdEf-ghij2k-lmnopq", reason: .detected("high-entropy")) == "*****pq")
        #expect(SecretDetector.mask("Admin:Xyz12345678", reason: .concealedMarker) == "*****78")
        #expect(SecretDetector.mask("some text\nsk_live_abc123XYZ", reason: .detected("high-entropy")) == "*****")
    }

    @Test func maskShowsVariableNames() {
        let generic = SecretReason.detected("generic-api-key")
        #expect(SecretDetector.mask("OPENAI_API_KEY=Zx81kQp2Lm4Nv7Rt9Wb3Yc6", reason: generic) == "OPENAI_API_KEY=*****c6")
        #expect(SecretDetector.mask("REDIS_PASSWORD: Tb7Xq2Mv9Kr4Wz6Lp1Nc8Hd", reason: generic) == "REDIS_PASSWORD: *****Hd")
        #expect(SecretDetector.mask("API_KEY=sk_live_abc123XYZ\n\n# db\nexport DB_PASSWORD=Vf6Jt1Rq8Mz3", reason: generic)
                == "API_KEY=*****\nexport DB_PASSWORD=*****")
    }

    @Test func envBlockHidesOnlySecretValues() {
        let block = """
        # app
        APP_NAME=pasternak-demo
        DEBUG=true
        OPENAI_API_KEY=Zx81kQp2Lm4Nv7Rt9Wb3Yc6
        DB_URL=postgres://admin:p4ssw0rd@db.local/app
        SESSION=Ck9Vm2Qx7Tr4Ln8Pz5Wb3Fh
        PASSPHRASE=correct horse battery
        """
        #expect(SecretDetector.mask(block, reason: .detected("generic-api-key")) == """
        APP_NAME=pasternak-demo
        DEBUG=true
        OPENAI_API_KEY=*****
        DB_URL=*****
        SESSION=*****
        PASSPHRASE=*****
        """)
    }
}
