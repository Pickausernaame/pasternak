import AppKit
import SwiftUI

struct EditorView: View {
    @Bindable var model: EditorModel
    let save: () -> Void
    let done: () -> Void
    @State private var draft: Annotation?
    @State private var dragStart: CGPoint?
    @State private var moving: Annotation?
    @State private var textValue = ""
    @State private var noSubject = false
    @State private var hexText = ""
    @FocusState private var textFocused: Bool
    @FocusState private var canvasFocused: Bool
    @State private var moved = false
    @State private var wasSelected = false

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            GeometryReader { geo in
                let fit = min(geo.size.width / CGFloat(model.base.width), geo.size.height / CGFloat(model.base.height), 1 / 1)
                let scale = min(fit, 1)
                let size = CGSize(width: CGFloat(model.base.width) * scale, height: CGFloat(model.base.height) * scale)
                ZStack(alignment: .topLeading) {
                    canvas(scale: scale)
                        .frame(width: size.width, height: size.height)
                        .gesture(drag(scale: scale))
                    if let id = model.editingTextID, let a = model.annotations.first(where: { $0.id == id }),
                       case .text(let p, _) = a.shape {
                        TextField("Text", text: $textValue)
                            .textFieldStyle(.plain)
                            .font(.system(size: Annotation.font(width: a.width).pointSize * scale, weight: .semibold))
                            .foregroundStyle(Color(nsColor: a.filled ? a.color.contrastingText : a.color))
                            .padding(.horizontal, a.width * 2 * scale)
                            .padding(.vertical, a.width * scale)
                            .background(a.filled ? Color(nsColor: a.color) : .clear,
                                        in: RoundedRectangle(cornerRadius: 6 * scale))
                            .fixedSize()
                            .offset(x: p.x * scale, y: p.y * scale)
                            .focused($textFocused)
                            .onSubmit(commitText)
                            .onAppear { textFocused = true }
                    }
                }
                .frame(width: size.width, height: size.height)
                .background(checkerboard)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(12)
            .background(Color(nsColor: .underPageBackgroundColor))
        }
        .focusable()
        .focusEffectDisabled()
        .focused($canvasFocused)
        .onAppear { canvasFocused = true }
        .onKeyPress(phases: .down) { press in handleKey(press) }
        .alert("No subject found", isPresented: $noSubject) {} message: {
            Text("Vision couldn't find a person, animal or object to keep.")
        }
    }

    // MARK: toolbar

    private var toolbar: some View {
        HStack(spacing: 10) {
            ForEach(EditorModel.Tool.allCases, id: \.self) { tool in
                Button { finishText(); model.tool = tool } label: {
                    Image(systemName: symbol(tool)).frame(width: 26, height: 22)
                }
                .buttonStyle(.borderless)
                .background(model.tool == tool ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .help(help(tool))
            }
            Divider().frame(height: 20)
            ColorPicker("", selection: Binding(
                get: { Color(nsColor: model.color) },
                set: { setColor(NSColor($0)) }
            ), supportsOpacity: false)
            .labelsHidden()
            .help("Color of new marks and the selected one")
            HStack(spacing: 2) {
                Text("#").foregroundStyle(.secondary)
                TextField("FF3B30", text: $hexText)
                    .textFieldStyle(.plain)
                    .font(.system(.body, design: .monospaced))
                    .frame(width: 62)
                    .onSubmit { if let c = NSColor(hex: hexText) { setColor(c) } else { hexText = model.color.hex } }
            }
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
            .help("Hex color, Return to apply")
            .onAppear { hexText = model.color.hex }
            if model.tool == .text || selectedText != nil {
                Button { toggleTextBackground() } label: {
                    Image(systemName: textBackgroundOn ? "character.textbox" : "character").frame(width: 26, height: 22)
                }
                .buttonStyle(.borderless)
                .background(textBackgroundOn ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .help(textBackgroundOn ? "Text on a colored background (click for plain text)" : "Plain text (click for a background)")
            }
            Divider().frame(height: 20)
            ForEach(EditorModel.widths.indices, id: \.self) { i in
                Button { model.widthIndex = i; model.changeSelected { $0.width = model.strokeWidth } } label: {
                    Capsule().frame(width: 16, height: EditorModel.widths[i]).frame(width: 24, height: 22)
                }
                .buttonStyle(.borderless)
                .background(model.widthIndex == i ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .help(["Thin line", "Medium line", "Thick line"][min(i, 2)])
            }
            Divider().frame(height: 20)
            Button {
                Task { if !(await model.removeBackground()) { noSubject = true } }
            } label: {
                if model.isRemovingBackground { ProgressView().controlSize(.small) }
                else { Image(systemName: "person.and.background.dotted") }
            }
            .disabled(model.isRemovingBackground)
            .help("Remove background, keeping only the subject")
            if model.selectedID != nil {
                Button { model.deleteSelected() } label: { Image(systemName: "trash") }
                    .help("Delete selected (⌫)")
            }
            Spacer()
            Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .keyboardShortcut("z").disabled(!model.canUndo).help("Undo (⌘Z)")
            Button { model.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!model.canRedo).help("Redo (⌘⇧Z)")
            Button { finishText(); save() } label: { Image(systemName: "square.and.arrow.down") }
                .keyboardShortcut("s").help("Save to a file… (⌘S)")
            Button("Done") { finishText(); done() }.keyboardShortcut(.defaultAction).disabled(model.editingTextID != nil)
                .help("Copy the edited image and add it to history (Return). The original stays.")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func symbol(_ tool: EditorModel.Tool) -> String {
        switch tool {
        case .select: "cursorarrow"
        case .arrow: "arrow.up.right"
        case .rect: "rectangle"
        case .text: "textformat"
        case .blur: "eye.slash"
        case .number: "1.circle"
        }
    }

    private func help(_ tool: EditorModel.Tool) -> String {
        switch tool {
        case .select: "Select and move (V)"
        case .arrow: "Arrow (A)"
        case .rect: "Rectangle (R)"
        case .text: "Text (T)"
        case .blur: "Pixelate to hide private details (B)"
        case .number: "Numbered step (N)"
        }
    }

    // MARK: canvas

    private func canvas(scale: CGFloat) -> some View {
        Canvas { context, size in
            context.withCGContext { cg in
                // SwiftUI's CG context is top-left; draw the image the right way up.
                cg.saveGState()
                cg.translateBy(x: 0, y: size.height)
                cg.scaleBy(x: 1, y: -1)
                cg.draw(model.base, in: CGRect(origin: .zero, size: size))
                cg.restoreGState()
                for a in model.annotations + (draft.map { [$0] } ?? []) where a.id != model.editingTextID {
                    AnnotationRenderer.draw(a, base: model.base, in: cg, scale: scale)
                }
                if let id = model.selectedID, let a = model.annotations.first(where: { $0.id == id }) {
                    let b = a.bounds
                    let r = CGRect(x: b.minX * scale, y: b.minY * scale, width: b.width * scale, height: b.height * scale)
                        .insetBy(dx: -4, dy: -4)
                    cg.setStrokeColor(NSColor.controlAccentColor.cgColor)
                    cg.setLineWidth(1)
                    cg.setLineDash(phase: 0, lengths: [4, 3])
                    cg.stroke(r)
                }
            }
        }
    }

    private var checkerboard: some View {
        Canvas { context, size in
            let s: CGFloat = 8
            for y in stride(from: 0, to: size.height, by: s) {
                for x in stride(from: 0, to: size.width, by: s) where (Int(x / s) + Int(y / s)) % 2 == 0 {
                    context.fill(Path(CGRect(x: x, y: y, width: s, height: s)), with: .color(.gray.opacity(0.18)))
                }
            }
        }
    }

    private func drag(scale: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let p = CGPoint(x: value.location.x / scale, y: value.location.y / scale)
                let start = CGPoint(x: value.startLocation.x / scale, y: value.startLocation.y / scale)
                if dragStart == nil { begin(at: start) }
                change(to: p, from: start)
            }
            .onEnded { value in
                let p = CGPoint(x: value.location.x / scale, y: value.location.y / scale)
                end(at: p)
            }
    }

    private func begin(at p: CGPoint) {
        finishText()
        dragStart = p
        moved = false
        canvasFocused = true
        if let target = model.hit(p) {
            // Clicking an existing annotation with any tool selects it and lets you drag it.
            wasSelected = model.selectedID == target.id
            moving = target
            model.selectedID = target.id
            model.checkpoint()
        } else {
            moving = nil
            model.selectedID = nil
        }
    }

    private func change(to p: CGPoint, from s: CGPoint) {
        let rect = CGRect(x: min(s.x, p.x), y: min(s.y, p.y), width: abs(p.x - s.x), height: abs(p.y - s.y))
        let w = model.strokeWidth
        if hypot(p.x - s.x, p.y - s.y) > 2 * model.pixelsPerPoint { moved = true }
        if let m = moving {
            model.update(m.moved(by: CGSize(width: p.x - s.x, height: p.y - s.y)))
            return
        }
        switch model.tool {
        case .select:
            break
        case .arrow: draft = Annotation(shape: .arrow(s, p), color: model.color, width: w)
        case .rect: draft = Annotation(shape: .rect(rect), color: model.color, width: w)
        case .blur: draft = Annotation(shape: .blur(rect), color: model.color, width: w)
        case .text, .number: break
        }
    }

    private func end(at p: CGPoint) {
        defer { dragStart = nil; moving = nil }
        if let m = moving {
            if !moved {
                model.dropCheckpoint()  // a plain click moved nothing
                model.selectedID = m.id
                // Click an already selected text again to edit its words.
                if wasSelected, case .text(_, let s) = m.shape {
                    model.checkpoint()
                    textValue = s
                    model.editingTextID = m.id
                }
            }
            return
        }
        switch model.tool {
        case .select: break
        case .arrow, .rect, .blur:
            if let d = draft, d.bounds.width + d.bounds.height > 6 * model.pixelsPerPoint {
                model.checkpoint()
                model.annotations.append(d)
            }
            draft = nil
        case .number:
            model.checkpoint()
            model.annotations.append(Annotation(shape: .number(p, model.nextNumber), color: model.color,
                                                width: model.strokeWidth))
        case .text:
            model.checkpoint()
            var a = Annotation(shape: .text(p, ""), color: model.color, width: model.strokeWidth)
            a.filled = model.textBackground
            model.annotations.append(a)
            textValue = ""
            model.editingTextID = a.id
        }
    }

    private func commitText() { finishText() }

    private func finishText() {
        guard let id = model.editingTextID else { return }
        model.editingTextID = nil
        guard let i = model.annotations.firstIndex(where: { $0.id == id }), case .text(let p, _) = model.annotations[i].shape
        else { return }
        let text = textValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { model.annotations.remove(at: i) } else { model.annotations[i].shape = .text(p, text) }
        canvasFocused = true
    }

    private func setColor(_ color: NSColor) {
        let c = color.usingColorSpace(.sRGB) ?? color
        model.color = c
        hexText = c.hex
        recolorSelection(c)
    }

    private var selectedText: Annotation? {
        let id = model.editingTextID ?? model.selectedID
        guard let a = model.annotations.first(where: { $0.id == id }), case .text = a.shape else { return nil }
        return a
    }

    private var textBackgroundOn: Bool { selectedText?.filled ?? model.textBackground }

    private func toggleTextBackground() {
        let on = !textBackgroundOn
        model.textBackground = on
        if var a = selectedText {
            model.checkpoint()
            a.filled = on
            model.update(a)
        }
    }

    private func recolorSelection(_ color: NSColor) {
        guard let id = model.selectedID, var a = model.annotations.first(where: { $0.id == id }) else { return }
        model.checkpoint()
        a.color = color
        model.update(a)
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        guard model.editingTextID == nil, press.modifiers.isEmpty || press.modifiers == .numericPad else {
            if press.key == .escape { finishText(); return .handled }
            return .ignored
        }
        switch press.key {
        case .delete, .deleteForward: model.deleteSelected(); return .handled
        case .escape: model.selectedID = nil; return .handled
        default: break
        }
        let tools: [Character: EditorModel.Tool] = ["v": .select, "a": .arrow, "r": .rect, "t": .text, "b": .blur, "n": .number]
        if let c = press.characters.lowercased().first, let tool = tools[c] { model.tool = tool; return .handled }
        return .ignored
    }
}

/// One editor window per image. The result goes to history + clipboard (the original stays).
@MainActor
enum EditorWindow {
    private static var open: [NSWindow] = []

    static func show(image: CGImage, pixelsPerPoint: CGFloat, deliver: @escaping (Data, NSSize) -> Void) {
        let model = EditorModel(image: image, pixelsPerPoint: pixelsPerPoint)
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
        func export() -> (Data, NSSize)? {
            guard let out = model.render() else { return nil }
            let rep = NSBitmapImageRep(cgImage: out)
            let size = NSSize(width: CGFloat(out.width) / pixelsPerPoint, height: CGFloat(out.height) / pixelsPerPoint)
            rep.size = size
            return rep.representation(using: .png, properties: [:]).map { ($0, size) }
        }
        let view = EditorView(model: model, save: {
            guard let (png, _) = export() else { return }
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = "Screenshot (edited).png"
            panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            panel.beginSheetModal(for: window) { response in
                if response == .OK, let url = panel.url { try? png.write(to: url) }
            }
        }, done: {
            if let (png, size) = export() { deliver(png, size) }
            window.close()
        })
        window.title = "Edit Image"
        window.contentViewController = NSHostingController(rootView: view)
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1200, height: 800)
        let natural = NSSize(width: CGFloat(image.width) / pixelsPerPoint + 24,
                             height: CGFloat(image.height) / pixelsPerPoint + 24 + 46)
        let size = NSSize(width: min(max(natural.width, 760), screen.width * 0.85),
                          height: min(max(natural.height, 420), screen.height * 0.85))
        window.setContentSize(size)
        window.center()
        window.isReleasedWhenClosed = false
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated { open.removeAll { $0 === window } }
        }
        open.append(window)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}
