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

    var body: some View {
        let items = model.visibleItems
        VStack(spacing: 12) {
            header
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
                Text(model.query.isEmpty ? "Search" : model.query)
                    .foregroundStyle(model.query.isEmpty ? .secondary : .primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 12)
            .frame(maxWidth: 340, minHeight: 30)
            .background(.quaternary.opacity(0.6), in: Capsule())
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

    private func ribbon(_ items: [ClipItem]) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        CardView(item: item, index: index, isSelected: index == model.selectedIndex,
                                 reveal: index == model.selectedIndex && model.isRevealing)
                            .id(item.id)
                            .onTapGesture(count: 2) { onPaste(item, false) }
                            .onTapGesture { model.select(index) }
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

extension View {
    /// Liquid Glass on the macOS 26 SDK; a regular material on older SDKs.
    @ViewBuilder
    func panelGlass() -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            self.glassEffect(.regular, in: .rect(cornerRadius: Metrics.panelRadius))
        } else {
            self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: Metrics.panelRadius, style: .continuous))
        }
        #else
        self.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: Metrics.panelRadius, style: .continuous))
            .shadow(color: .black.opacity(0.3), radius: 25, y: 10)
        #endif
    }
}
