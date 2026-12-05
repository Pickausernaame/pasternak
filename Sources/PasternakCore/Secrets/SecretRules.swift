// Generated from gitleaks config/gitleaks.toml (MIT), commit 09242ce9.
// \w replaced with an ASCII class (ICU \w matches all Unicode letters).
// See THIRD_PARTY_NOTICES.md.

struct SecretRule: Sendable {
    let id: String
    let pattern: String
    let minEntropy: Double
}

enum SecretRules {
    static let providers: [SecretRule] = [
        SecretRule(id: "anthropic-api-key", pattern: #"\b(sk-ant-api03-[a-zA-Z0-9_\-]{93}AA)(?:[\x60'"\s;]|\\[nr]|$)"#, minEntropy: 0),
        SecretRule(id: "anthropic-admin-api-key", pattern: #"\b(sk-ant-admin01-[a-zA-Z0-9_\-]{93}AA)(?:[\x60'"\s;]|\\[nr]|$)"#, minEntropy: 0),
        SecretRule(id: "openai-api-key", pattern: #"\b(sk-(?:proj|svcacct|admin)-(?:[A-Za-z0-9_-]{74}|[A-Za-z0-9_-]{58})T3BlbkFJ(?:[A-Za-z0-9_-]{74}|[A-Za-z0-9_-]{58})\b|sk-[a-zA-Z0-9]{20}T3BlbkFJ[a-zA-Z0-9]{20})(?:[\x60'"\s;]|\\[nr]|$)"#, minEntropy: 3),
        SecretRule(id: "github-pat", pattern: #"ghp_[0-9a-zA-Z]{36}"#, minEntropy: 3),
        SecretRule(id: "github-fine-grained-pat", pattern: #"github_pat_[A-Za-z0-9_]{82}"#, minEntropy: 0),
        SecretRule(id: "github-oauth", pattern: #"gho_[0-9a-zA-Z]{36}"#, minEntropy: 3),
        SecretRule(id: "github-app-token", pattern: #"(?:ghu|ghs)_[0-9a-zA-Z]{36}"#, minEntropy: 3),
        SecretRule(id: "github-refresh-token", pattern: #"ghr_[0-9a-zA-Z]{36}"#, minEntropy: 0),
        SecretRule(id: "gitlab-pat", pattern: #"glpat-[A-Za-z0-9_-]{20}"#, minEntropy: 3),
        SecretRule(id: "aws-access-token", pattern: #"\b((?:A3T[A-Z0-9]|AKIA|ASIA|ABIA|ACCA)[A-Z2-7]{16})\b"#, minEntropy: 3),
        SecretRule(id: "gcp-api-key", pattern: #"\b(AIza[A-Za-z0-9_-]{35})(?:[\x60'"\s;]|\\[nr]|$)"#, minEntropy: 4),
        SecretRule(id: "slack-bot-token", pattern: #"xoxb-[0-9]{10,13}-[0-9]{10,13}[a-zA-Z0-9-]*"#, minEntropy: 3),
        SecretRule(id: "slack-user-token", pattern: #"xox[pe](?:-[0-9]{10,13}){3}-[a-zA-Z0-9-]{28,34}"#, minEntropy: 2),
        SecretRule(id: "slack-app-token", pattern: #"(?i)xapp-\d-[A-Z0-9]+-\d+-[a-z0-9]+"#, minEntropy: 2),
        SecretRule(id: "slack-webhook-url", pattern: #"(?:https?://)?hooks.slack.com/(?:services|workflows|triggers)/[A-Za-z0-9+/]{43,56}"#, minEntropy: 0),
        SecretRule(id: "stripe-access-token", pattern: #"\b((?:sk|rk)_(?:test|live|prod)_[a-zA-Z0-9]{10,99})(?:[\x60'"\s;]|\\[nr]|$)"#, minEntropy: 2),
        SecretRule(id: "jwt", pattern: #"\b(ey[a-zA-Z0-9]{17,}\.ey[a-zA-Z0-9\/\\_-]{17,}\.(?:[a-zA-Z0-9\/\\_-]{10,}={0,2})?)(?:[\x60'"\s;]|\\[nr]|$)"#, minEntropy: 3),
        SecretRule(id: "private-key", pattern: #"(?i)-----BEGIN[ A-Z0-9_-]{0,100}PRIVATE KEY(?: BLOCK)?-----[\s\S-]{64,}?KEY(?: BLOCK)?-----"#, minEntropy: 0),
        SecretRule(id: "npm-access-token", pattern: #"(?i)\b(npm_[a-z0-9]{36})(?:[\x60'"\s;]|\\[nr]|$)"#, minEntropy: 2),
        SecretRule(id: "sendgrid-api-token", pattern: #"\b(SG\.(?i)[a-z0-9=_\-\.]{66})(?:[\x60'"\s;]|\\[nr]|$)"#, minEntropy: 2),
        SecretRule(id: "huggingface-access-token", pattern: #"\b(hf_(?i:[a-z]{34}))(?:[\x60'"\s;]|\\[nr]|$)"#, minEntropy: 2),
        SecretRule(id: "digitalocean-pat", pattern: #"\b(dop_v1_[a-f0-9]{64})(?:[\x60'"\s;]|\\[nr]|$)"#, minEntropy: 3),
        SecretRule(id: "pypi-upload-token", pattern: #"pypi-AgEIcHlwaS5vcmc[A-Za-z0-9_-]{50,1000}"#, minEntropy: 3),
        SecretRule(id: "shopify-access-token", pattern: #"shpat_[a-fA-F0-9]{32}"#, minEntropy: 2),
        SecretRule(id: "doppler-api-token", pattern: #"dp\.pt\.(?i)[a-z0-9]{43}"#, minEntropy: 2),
        SecretRule(id: "postman-api-token", pattern: #"\b(PMAK-(?i)[a-f0-9]{24}\-[a-f0-9]{34})(?:[\x60'"\s;]|\\[nr]|$)"#, minEntropy: 3),
        SecretRule(id: "telegram-bot-token", pattern: #"\b[0-9]{8,10}:AA[A-Za-z0-9_-]{33}\b"#, minEntropy: 0),
    ]

    static let generic = SecretRule(id: "generic-api-key", pattern: #"(?i)[A-Za-z0-9_.-]{0,50}?(?:access|auth(?!or)|(?-i:[Aa]pi|API)|credential|creds|key(?!board|word|note|chain|stroke)|passw(?:or)?d|secret|token)(?:[ \tA-Za-z0-9_.-]{0,20})[\s'"]{0,3}(?:=|>|:{1,3}=|\|\||:|=>|\?=)[\x60'"\s=]{0,5}([A-Za-z0-9_.=-]{10,150}|[a-z0-9][a-z0-9+/]{11,}={0,3})(?:[\x60'"\s;]|\\[nr]|$)"#, minEntropy: 3.5)
}
