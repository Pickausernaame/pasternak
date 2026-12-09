import PasternakCore
import SwiftUI

enum Metrics {
    static let panelRadius: CGFloat = 26
    static let padding: CGFloat = 12
    static var cardRadius: CGFloat { panelRadius - padding }
    static let cardSize = CGSize(width: 200, height: 176)
}

struct RibbonView: View {
    let model: PanelViewModel
    let menu: MenuActions
    let onPaste: (ClipItem, Bool) -> Void
    let onImage: (ClipItem, ImageAction) -> Void
    var onTogglePin: (ClipItem) -> Void = { _ in }
    var onMoveToTop: (ClipItem) -> Void = { _ in }
    @State private var hoveringHideAI = false
    /// The card being dragged upward and how far; released past `liftThreshold`, it moves to the front.
    @State private var lift: (id: UUID, dy: CGFloat)?
    private let liftThreshold: CGFloat = 40

    var body: some View {
        let items = model.visibleItems
        VStack(spacing: 12) {
            header.zIndex(1)  // the Hide AI slop hint hangs over the cards
            if items.isEmpty {
                Text(model.query.isEmpty ? "Nothing copied yet" : "No matches")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ribbon(items)
            }
        }
        .padding(Metrics.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .panelGlass()
    }

    private var header: some View {
        HStack {
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                HStack(spacing: 1) {
                    // Like a native field: caret before the placeholder, after typed text.
                    if model.query.isEmpty {
                        Caret()
                        Text("Search").foregroundStyle(.secondary)
                    } else {
                        Text(model.query).lineLimit(1).truncationMode(.head)
                        Caret()
                    }
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 12)
            .frame(maxWidth: 340, minHeight: 30)
            .background(.quaternary.opacity(0.6), in: Capsule())
            if model.hasAgentItems {
                Button {
                    model.hideAgentItems.toggle()
                    UserDefaults.standard.set(model.hideAgentItems, forKey: Prefs.hideAgentItems)
                } label: {
                    // A toggle: highlighted while items added by agents are hidden.
                    Text("Hide AI slop")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .foregroundStyle(model.hideAgentItems ? Color.white : Color.primary)
                        .background(model.hideAgentItems ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary.opacity(0.6)),
                                    in: Capsule())
                }
                .buttonStyle(.plain)
                // The panel doesn't activate Pasternak, and AppKit tooltips (.help) only show in the active app.
                .onHover { hoveringHideAI = $0 }
                .overlay(alignment: .bottom) {
                    if hoveringHideAI {
                        Text(model.hideAgentItems
                             ? "Showing only what you copied. Click to show items added by AI agents too."
                             : "Hide items that AI agents added over MCP, such as text and screenshots.")
                            .font(.system(size: 11))
                            .fixedSize()
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
                            .offset(y: 32)
                            .allowsHitTesting(false)
                            .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.12).delay(hoveringHideAI ? 0.4 : 0), value: hoveringHideAI)
                .zIndex(1)
            }
            Spacer()
            Menu {
                Button(menu.isPaused() ? "Resume Capturing" : "Pause Capturing", action: menu.togglePause)
                Button("Clear History…", action: menu.clearHistory)
                Button("Settings…", action: menu.openSettings)
                Divider()
                Button("Quit Pasternak", action: menu.quit)
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 30, height: 30)
                    .background(.quaternary.opacity(0.6), in: Circle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }

    /// Drag a card up to put it first. Horizontal drags are left to the scroll view.
    private func liftGesture(_ item: ClipItem, index: Int) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { v in
                guard v.translation.height < 0, abs(v.translation.height) > abs(v.translation.width) else {
                    if lift?.id == item.id { lift = nil }
                    return
                }
                lift = (item.id, max(v.translation.height, -80))
            }
            .onEnded { v in
                let moved = lift?.id == item.id && v.translation.height < -liftThreshold
                withAnimation(.snappy(duration: 0.2)) {
                    lift = nil
                    if moved, index > 0 {
                        onMoveToTop(item)
                        model.select(0)
                    }
                }
            }
    }

    private func ribbon(_ items: [ClipItem]) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        CardView(item: item, index: index, isSelected: index == model.selectedIndex,
                                 reveal: index == model.selectedIndex && model.isRevealing,
                                 pickNumber: model.pickedIDs.firstIndex(of: item.id).map { $0 + 1 })
                            .id(item.id)
                            // Select on the first click right away; a plain second `.onTapGesture` would wait
                            // out the double-click interval before selecting.
                            .onTapGesture(count: 2) { onPaste(item, false) }
                            .simultaneousGesture(TapGesture().onEnded {
                                // ⇧-click picks several cards; a plain click starts over with this one.
                                if NSEvent.modifierFlags.contains(.shift) { model.togglePick(index) }
                                else { model.clearPicks(); model.select(index) }
                            })
                            .offset(y: lift?.id == item.id ? lift!.dy : 0)
                            .opacity(lift?.id == item.id && lift!.dy < -liftThreshold ? 0.6 : 1)
                            .simultaneousGesture(liftGesture(item, index: index))
                            .contextMenu {
                                Button(item.isPinned ? "Unpin" : "Pin",
                                       systemImage: item.isPinned ? "pin.slash" : "pin") { onTogglePin(item) }
                                    .keyboardShortcut("p")
                                if item.kind == .image {
                                    Divider()
                                    Button("Edit", systemImage: "pencil.tip.crop.circle") { onImage(item, .edit) }
                                        .keyboardShortcut("e")
                                    Button("Save…", systemImage: "square.and.arrow.down") { onImage(item, .save) }
                                    Button("Open in Window", systemImage: "macwindow") { onImage(item, .pinToScreen) }
                                }
                            }
                    }
                }
                .padding(.vertical, 14)
                .padding(.horizontal, 6)
            }
            .scrollClipDisabled()  // the lifted card and its shadow may extend past the scroll bounds
            .onChange(of: model.selectedItem?.id) { _, id in
                guard let id else { return }
                withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }
}

/// Off only when drawing README images offscreen, where glass has no backdrop and washes out the text.
@MainActor var panelUsesGlass = true

extension View {
    /// Liquid Glass on the macOS 26 SDK; a regular material on older SDKs.
    @ViewBuilder
    func panelGlass() -> some View {
        #if compiler(>=6.2)
        if !panelUsesGlass {
            // Glass clips the scrolling cards in the app; the plain fill has to do it itself.
            self.clipShape(RoundedRectangle(cornerRadius: Metrics.panelRadius, style: .continuous))
                .background(.background.opacity(0.45), in: RoundedRectangle(cornerRadius: Metrics.panelRadius, style: .continuous))
        } else if #available(macOS 26, *) {
            self.glassEffect(.regular, in: .rect(cornerRadius: Metrics.panelRadius))
        } else {
            // macOS 15: no Liquid Glass; clip the cards like the plain fill does.
            self.clipShape(RoundedRectangle(cornerRadius: Metrics.panelRadius, style: .continuous))
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: Metrics.panelRadius, style: .continuous))
        }
        #else
        self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: Metrics.panelRadius, style: .continuous))
            .shadow(color: .black.opacity(0.3), radius: 25, y: 10)
        #endif
    }
}

/// Blinking text caret for the type-to-search field (the panel takes keys itself, there is no NSTextField).
private struct Caret: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.53)) { context in
            let on = Int(context.date.timeIntervalSinceReferenceDate / 0.53) % 2 == 0
            RoundedRectangle(cornerRadius: 1)
                .fill(Color.accentColor)
                .frame(width: 2, height: 16)
                .opacity(on ? 1 : 0)
        }
        .accessibilityHidden(true)
    }
}
