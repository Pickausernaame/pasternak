/// Well-known MCP clients: the name shown on items they add, the `clientInfo.name` values they send,
/// and apps whose icon stands for them (best first; only apps the user has installed are used).
/// Client names come from the clients' source code and apify/mcp-client-capabilities (2026).
public struct AgentClient: Sendable {
    public let name: String
    public let clientIDs: [String]  // normalized; a client also matches by prefix ("jetbrains-…")
    public let bundleIDs: [String]
}

public enum AgentClients {
    private static let claude = ["com.anthropic.claudefordesktop"]
    private static let chatGPT = ["com.openai.codex", "com.openai.chat"]  // ChatGPT.app took over Codex's id in 2026
    private static let vsCode = ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders"]

    // Order matters: the first match wins, so "claude-code" comes before "claude".
    public static let known: [AgentClient] = [
        AgentClient(name: "Claude Code", clientIDs: ["claude-code"], bundleIDs: claude),
        AgentClient(name: "Claude", clientIDs: ["claude-ai", "claude"], bundleIDs: claude),
        AgentClient(name: "Codex", clientIDs: ["codex-mcp-client", "codex-cli-rs", "codex"], bundleIDs: chatGPT),
        AgentClient(name: "ChatGPT", clientIDs: ["chatgpt"], bundleIDs: chatGPT),
        AgentClient(name: "Cursor", clientIDs: ["cursor-vscode", "cursor"], bundleIDs: ["com.todesktop.230313mzl4w4u92"]),
        AgentClient(name: "GitHub Copilot", clientIDs: ["github-copilot"], bundleIDs: vsCode),
        AgentClient(name: "VS Code", clientIDs: ["visual-studio-code"], bundleIDs: vsCode),
        AgentClient(name: "Gemini CLI", clientIDs: ["gemini-cli-mcp-client", "gemini-cli"], bundleIDs: []),
        AgentClient(name: "Windsurf", clientIDs: ["windsurf-client", "windsurf"], bundleIDs: ["com.exafunction.windsurf"]),
        AgentClient(name: "Cline", clientIDs: ["cline", "cline-core"], bundleIDs: vsCode),
        AgentClient(name: "Roo Code", clientIDs: ["roo-code"], bundleIDs: vsCode),
        AgentClient(name: "Kilo Code", clientIDs: ["kilo-code"], bundleIDs: vsCode),
        AgentClient(name: "Continue", clientIDs: ["continue-client", "continue-cli-client"], bundleIDs: vsCode),
        AgentClient(name: "OpenCode", clientIDs: ["opencode"], bundleIDs: ["ai.opencode.desktop"]),
        AgentClient(name: "Goose", clientIDs: ["goose-desktop", "goose-cli", "goose"],
                    bundleIDs: ["com.electron.goose", "com.block.goose"]),
        AgentClient(name: "Zed", clientIDs: ["zed"], bundleIDs: ["dev.zed.Zed", "dev.zed.Zed-Preview"]),
        AgentClient(name: "JetBrains AI", clientIDs: ["jetbrains"],
                    bundleIDs: ["com.jetbrains.intellij", "com.jetbrains.pycharm", "com.jetbrains.goland",
                                "com.jetbrains.WebStorm", "com.jetbrains.toolbox"]),
        AgentClient(name: "Amp", clientIDs: ["amp-mcp-client", "amp"], bundleIDs: []),
        AgentClient(name: "Hermes", clientIDs: ["hermes-agent", "hermes"], bundleIDs: []),  // Nous Research, CLI
        AgentClient(name: "DeepSeek", clientIDs: ["deepseek"], bundleIDs: []),  // no official client known; for community ones
        AgentClient(name: "Raycast", clientIDs: ["com-raycast-macos", "raycast"], bundleIDs: ["com.raycast.macos"]),
        AgentClient(name: "Warp", clientIDs: ["warp"], bundleIDs: ["dev.warp.Warp-Stable"]),
        AgentClient(name: "LM Studio", clientIDs: ["lm-studio", "lmstudio"], bundleIDs: ["ai.elementlabs.lmstudio"]),
    ]

    /// The name to show for a client's `clientInfo.name`; unknown clients keep their own name.
    public static func displayName(client raw: String) -> String {
        let id = normalized(raw)
        if id.isEmpty { return "AI" }
        return known.first { $0.clientIDs.contains { id == $0 || id.hasPrefix($0 + "-") } }?.name ?? raw
    }

    public static func bundleIDs(for name: String) -> [String] {
        known.first { $0.name == name }?.bundleIDs ?? []
    }

    /// Lowercased, every run of other characters turned into one "-": "Roo Code", "Roo-Code" and "roo_code" match.
    static func normalized(_ raw: String) -> String {
        raw.lowercased()
            .split { !($0.isLetter || $0.isNumber) }
            .joined(separator: "-")
    }
}
