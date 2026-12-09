import AppKit
import PasternakCore
import SwiftUI
import UniformTypeIdentifiers

/// Settings › Screenshots: how window screenshots (⌥⇧2) are framed. Stored by `WindowBackdrop.save`.
struct WindowBackdropSection: View {
    @State private var backdrop = WindowBackdrop.load(from: .standard)

    var body: some View {
        Section {
            BackdropControls(backdrop: $backdrop, keepsImage: true)
            Button("Restore Defaults") { backdrop = .default }
        } header: {
            Text("Window screenshots")
        } footer: {
            Text("Applies to window screenshots (⌥⇧2). The window is always captured without the system shadow, so with “None” the image is exactly the window. The editor can change the background of any image.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .onChange(of: backdrop) { _, new in new.save(to: .standard) }
    }
}

/// Background, padding, shadow and corner rows; shared by Settings and the editor's Background popover.
struct BackdropControls: View {
    @Binding var backdrop: WindowBackdrop
    /// Settings copy a picked image next to the history so it keeps working; the editor uses it in place.
    var keepsImage = false
    /// The editor hides "None" (it has its own on/off switch).
    var offersNone = true

    private enum Kind: String { case none, color, gradient, image }

    private var kind: Binding<Kind> {
        Binding {
            switch backdrop.fill {
            case .none: .none
            case .color: .color
            case .gradient, .custom: .gradient
            case .image: .image
            }
        } set: { new in
            switch new {
            case .none: backdrop.fill = .none
            case .color: backdrop.fill = .color(WindowBackdrop.defaultColor)
            case .gradient: backdrop.fill = .gradient(0)
            case .image: chooseImage()
            }
        }
    }

    var body: some View {
        Picker("Background", selection: kind) {
            if offersNone { Text("None").tag(Kind.none) }
            Text("Color").tag(Kind.color)
            Text("Gradient").tag(Kind.gradient)
            Text("Image").tag(Kind.image)
        }
        switch backdrop.fill {
        case .color:
            ColorPicker("Color", selection: color, supportsOpacity: false)
        case .gradient(let selected):
            LabeledContent("Gradient") { swatches(selected) }
        case .custom:
            LabeledContent("Gradient") { swatches(-1) }
        case .image(let url):
            LabeledContent("Image") {
                HStack {
                    Text(url.lastPathComponent).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Button("Choose…", action: chooseImage)
                }
            }
        case .none:
            EmptyView()
        }
        if backdrop.fill != .none {
            LabeledContent("Padding") {
                Slider(value: $backdrop.padding, in: 16...128)
                Text("\(Int(backdrop.padding)) pt").monospacedDigit().frame(width: 48, alignment: .trailing)
            }
            Toggle("Shadow", isOn: $backdrop.shadow)
        }
        LabeledContent("Corner radius") {
            Slider(value: $backdrop.cornerRadius, in: 0...32)
            Text(backdrop.cornerRadius < 1 ? "As is" : "\(Int(backdrop.cornerRadius)) pt")
                .monospacedDigit().frame(width: 48, alignment: .trailing)
        }
    }

    /// Presets, the current random gradient (if any) and a dice that rolls a new one.
    private func swatches(_ selected: Int) -> some View {
        HStack(spacing: 8) {
            ForEach(WindowBackdrop.gradients.indices, id: \.self) { i in
                let (a, b) = WindowBackdrop.gradients[i]
                swatch(a, b, selected: selected == i).onTapGesture { backdrop.fill = .gradient(i) }
            }
            if case .custom(let a, let b) = backdrop.fill { swatch(a, b, selected: true) }
            Button { backdrop.fill = WindowBackdrop.randomGradient() } label: {
                Image(systemName: "dice").frame(width: 22, height: 22)
            }
            .buttonStyle(.borderless)
            .help("Random gradient (click again for another)")
        }
    }

    private func swatch(_ a: RGBA, _ b: RGBA, selected: Bool) -> some View {
        Circle()
            .fill(LinearGradient(colors: [Color(cgColor: a.cgColor), Color(cgColor: b.cgColor)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 22, height: 22)
            .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: selected ? 2.5 : 0).padding(-3))
            .contentShape(Circle())
    }

    private var color: Binding<Color> {
        Binding {
            if case .color(let c) = backdrop.fill { Color(cgColor: c.cgColor) } else { .white }
        } set: { new in
            guard let c = NSColor(new).usingColorSpace(.sRGB) else { return }
            backdrop.fill = .color(RGBA(r: c.redComponent, g: c.greenComponent, b: c.blueComponent))
        }
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard keepsImage else { backdrop.fill = .image(url); return }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pasternak", isDirectory: true)
        let dest = dir.appendingPathComponent("backdrop-\(UUID().uuidString.prefix(8)).\(url.pathExtension.lowercased())")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            for old in (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            where old.lastPathComponent.hasPrefix("backdrop") {
                try? FileManager.default.removeItem(at: old)
            }
            try FileManager.default.copyItem(at: url, to: dest)
            backdrop.fill = .image(dest)
        } catch {
            NSSound.beep()
        }
    }
}
