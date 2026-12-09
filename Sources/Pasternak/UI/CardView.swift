import AppKit
import PasternakCore
import SwiftUI

struct CardView: View {
    let item: ClipItem
    let index: Int
    let isSelected: Bool
    var reveal = false
    /// 1-based place among the ⇧-picked cards (the paste order), or nil.
    var pickNumber: Int?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            header
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
            footer
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .frame(width: Metrics.cardSize.width, height: Metrics.cardSize.height)
        .background(background, in: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
        .overlay {
            if pickNumber != nil {
                RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 2.5)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            // Paste order, over the ⌘N hint (which doesn't apply while picking).
            if let pickNumber {
                Text("\(pickNumber)")
                    .font(.system(size: 12, weight: .bold)).monospacedDigit()
                    .foregroundStyle(.white)
                    .frame(minWidth: 22, minHeight: 22)
                    .background(Color.accentColor, in: Circle())
                    .padding(8)
            }
        }
        .shadow(color: .black.opacity(isSelected ? 0.3 : 0), radius: 12, y: 8)
        .scaleEffect(isSelected ? 1.03 : 1)
        .offset(y: isSelected ? -4 : 0)
        .animation(.spring(duration: 0.2), value: isSelected)
        .contentShape(Rectangle())
    }

    private var background: Color {
        switch (scheme, isSelected) {
        case (.dark, false): .white.opacity(0.08)
        case (.dark, true): .white.opacity(0.20)
        case (_, false): .white.opacity(0.70)
        case (_, true): .white
        }
    }

    private var header: some View {
        HStack(spacing: 7) {
            Image(nsImage: item.source.fromAgent ? AppIcons.agentIcon(for: item.source.agentName)
                                                 : AppIcons.icon(for: item.source))
                .resizable()
                .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.source.fromAgent ? item.source.agentName : item.source.name)
                    .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                if item.source.fromAgent, let tag = item.source.agentTag {
                    Text(tag).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                        .help(item.source.name)
                } else if let host = item.sourceURL?.host() {
                    Text(host.hasPrefix("www.") ? String(host.dropFirst(4)) : host)
                        .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        .help(item.sourceURL?.absoluteString ?? "")
                }
            }
            Spacer(minLength: 4)
            if item.isPinned {
                Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(.orange)
                    .accessibilityLabel("Pinned")
            }
            Text(RelativeTime.short(item.createdAt)).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var content: some View {
        if item.isSecret {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: reveal ? "lock.open.fill" : "lock.fill").foregroundStyle(.secondary)
                Text(reveal ? (item.plainText ?? "") : Self.clipped(SecretDetector.mask(item.plainText ?? "", reason: item.secretReason)))
                    .font(.system(size: 12, design: .monospaced))
                    .lineLimit(5)
                if !reveal { Text("Hold ⌥ to show").font(.system(size: 11)).foregroundStyle(.tertiary) }
            }
        } else {
            plainContent
        }
    }

    @ViewBuilder
    private var plainContent: some View {
        switch item.kind {
        case .text:
            let text = item.plainText ?? ""
            Text(text.prefix(600))
                .font(looksLikeCode(text) ? .system(size: 12, design: .monospaced) : .system(size: 13))
        case .link:
            VStack(alignment: .leading, spacing: 2) {
                Text(item.url?.host ?? "").font(.system(size: 13, weight: .semibold))
                Text(linkTail).font(.system(size: 13)).foregroundStyle(.secondary)
            }
        case .image:
            if let data = item.thumbnailPNG, let image = NSImage(data: data) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        case .files:
            VStack(alignment: .leading, spacing: 6) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: item.fileURLs.first?.path ?? ""))
                    .resizable().frame(width: 56, height: 56)
                Text(item.fileURLs.map(\.lastPathComponent).joined(separator: ", ")).lineLimit(2)
                if item.missingFiles { Text("File not found").foregroundStyle(.red) }
            }
            .font(.system(size: 13))
        case .other:
            Text("\(item.source.name) data").font(.system(size: 13)).foregroundStyle(.secondary)
        }
    }

    private var footer: some View {
        HStack {
            Text(footerLabel)
            Spacer()
            if index < 9 { Text("⌘\(index + 1)") }
        }
        .font(.system(size: 11))
        .foregroundStyle(.tertiary)
    }

    /// First lines of a masked `.env` block plus how many did not fit.
    private static func clipped(_ text: String, maxLines: Int = 4) -> String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.count > maxLines else { return text }
        return lines.prefix(maxLines - 1).joined(separator: "\n") + "\n+\(lines.count - maxLines + 1) more"
    }

    private var footerLabel: String {
        if let reason = item.secretReason {
            return "Secret · " + (reason == .manual || reason == .concealedMarker || reason == .passwordManager
                                  ? item.source.name : reason.label)
        }
        return switch item.kind {
        case .text: "\(item.plainText?.count ?? 0) characters"
        case .link: "Link"
        case .files: item.fileURLs.count == 1 ? "File" : "\(item.fileURLs.count) files"
        case .image, .other: ByteCountFormatter.string(fromByteCount: Int64(item.byteSize), countStyle: .file)
        }
    }

    private var linkTail: String {
        guard let url = item.url else { return "" }
        return url.path + (url.query.map { "?" + $0 } ?? "")
    }

    private func looksLikeCode(_ text: String) -> Bool {
        text.contains("\n") && text.contains(where: { "{};=()".contains($0) })
    }
}

@MainActor
enum AppIcons {
    private static var cache: [String: NSImage] = [:]
    private static let fallback = NSImage(systemSymbolName: "app", accessibilityDescription: nil) ?? NSImage()

    /// Pasternak's own screenshots and recordings have no source app: they get the icon of macOS's Screenshot app.
    static func icon(for source: SourceApp) -> NSImage {
        if source.bundleID == nil, ["Screenshot", "Screen Recording"].contains(source.name) {
            let icon = icon(for: "com.apple.screenshot.launcher")
            if icon !== fallback { return icon }
            return NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: nil) ?? fallback
        }
        return icon(for: source.bundleID)
    }

    static func icon(for bundleID: String?) -> NSImage {
        guard let bundleID else { return fallback }
        if let cached = cache[bundleID] { return cached }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return fallback }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        cache[bundleID] = icon
        return icon
    }

    /// The icon of the agent's own app when it is installed (Claude, ChatGPT, Cursor…), else a sparkle.
    /// Pasternak ships no third-party logos: macOS provides the icons of apps the user has.
    static func agentIcon(for agentName: String) -> NSImage {
        let key = "agent:" + agentName
        if let cached = cache[key] { return cached }
        let installed = AgentClients.bundleIDs(for: agentName)
            .first { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
        let icon = installed.map { icon(for: $0) } ?? agentFallback
        cache[key] = icon
        return icon
    }

    private static let agentFallback: NSImage = {
        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            .applying(.init(paletteColors: [.white]))
        let glyph = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "AI agent")?.withSymbolConfiguration(config)
        return NSImage(size: NSSize(width: 20, height: 20), flipped: false) { rect in
            NSColor.systemPurple.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
            if let glyph {
                let size = glyph.size
                glyph.draw(in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height))
            }
            return true
        }
    }()
}

enum RelativeTime {
    static func short(_ date: Date, now: Date = Date()) -> String {
        let s = max(0, Int(now.timeIntervalSince(date)))
        switch s {
        case ..<60: return "now"
        case ..<3600: return "\(s / 60)m"
        case ..<86400: return "\(s / 3600)h"
        default: return "\(s / 86400)d"
        }
    }
}
