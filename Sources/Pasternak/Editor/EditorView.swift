import AppKit
import PasternakCore
import SwiftUI

struct EditorView: View {
    @Bindable var model: EditorModel
    let save: () -> Void
    let done: () -> Void
    @State private var draft: Annotation?
    @State private var dragStart: CGPoint?
    @State private var moving: Annotation?
    /// Dragging several selected objects (and maybe the image): where each started.
    @State private var group: (objects: [Annotation], image: CGSize?)?
    @State private var marquee: CGRect?  // in canvas pixels
    @State private var textValue = ""
    @State private var noSubject = false
    @State private var hexText = ""
    @FocusState private var textFocused: Bool
    @FocusState private var canvasFocused: Bool
    @State private var moved = false
    @State private var wasSelected = false
    @State private var showBackdrop = false
    /// What the current drag on the stage does, decided where it starts.
    private enum StageDrag {
        case annotate
        case move(from: CGSize)
        case scale(from: CGFloat)
        case rotate(from: Double)
        case layerScale(UUID, from: CGRect)
        case layerRotate(UUID, from: Double)
        case marquee(adding: Bool)
    }
    @State private var stageDrag: StageDrag?

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            GeometryReader { geo in
                let layout = model.layout
                let fit = min(geo.size.width / layout.canvas.width, geo.size.height / layout.canvas.height, 1)
                let size = CGSize(width: CGFloat(model.base.width) * fit, height: CGFloat(model.base.height) * fit)
                let unit = model.pixelsPerPoint * fit  // view points per image point
                let shadow = model.backdrop.map { $0.shadow && $0.isFramed } ?? false
                ZStack(alignment: .topLeading) {
                    if let background = model.backgroundImage {
                        Image(decorative: background, scale: 1).resizable()
                    }
                    image(scale: fit, size: size)
                        .scaleEffect(model.placement.scale)
                        .rotationEffect(.radians(model.placement.rotation))
                        .shadow(color: .black.opacity(shadow ? 0.45 : 0), radius: 15 * unit, y: 10 * unit)
                        .position(x: layout.center.x * fit, y: layout.center.y * fit)
                    marks(fit: fit, pictures: true)
                        .shadow(color: .black.opacity(shadow ? 0.45 : 0), radius: 15 * unit, y: 10 * unit)
                    marks(fit: fit, pictures: false)
                    textField(fit: fit)
                    if showsHandles { handles(fit: fit).allowsHitTesting(false) }
                    if let m = marquee {
                        Rectangle()
                            .fill(Color.accentColor.opacity(0.12))
                            .overlay(Rectangle().stroke(Color.accentColor, lineWidth: 1))
                            .frame(width: m.width * fit, height: m.height * fit)
                            .offset(x: m.minX * fit, y: m.minY * fit)
                            .allowsHitTesting(false)
                    }
                }
                .frame(width: layout.canvas.width * fit, height: layout.canvas.height * fit, alignment: .topLeading)
                .clipped()
                .contentShape(Rectangle())
                // One gesture in the stage's fixed coordinates: the image may move under the pointer
                // without the drag jumping, and points map into the image through its placement.
                .coordinateSpace(.named(Self.stage))
                .gesture(stageGesture(fit: fit))
                .onContinuousHover(coordinateSpace: .named(Self.stage)) { phase in hover(phase, fit: fit) }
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

    /// The image alone, rounded like the export; objects are drawn over the whole stage.
    private func image(scale: CGFloat, size: CGSize) -> some View {
        let backdrop = model.backdrop
        let radius = (backdrop?.cornerRadius ?? 0) >= 1 ? CGFloat(backdrop!.cornerRadius) * model.pixelsPerPoint * scale : 0
        return baseImage
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .circular))
    }

    /// The live text field over the text being typed.
    private func textField(fit scale: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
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
    }

    private static let stage = "stage"
    private static let handleRadius: CGFloat = 7   // corner squares: scale
    private static let rotateRadius: CGFloat = 24  // just outside a corner: rotate

    /// What the corner handles act on: a selected picture, or (Select tool on a background, nothing selected)
    /// the whole image.
    private enum Target { case image, layer(Annotation) }

    private var handleTarget: Target? {
        guard model.editingTextID == nil else { return nil }
        if let id = model.selectedID, let a = model.annotations.first(where: { $0.id == id }), a.isImage { return .layer(a) }
        if model.backdrop != nil, model.tool == .select, model.selectedIDs.isEmpty { return .image }
        return nil
    }

    private var showsHandles: Bool { handleTarget != nil }

    /// Center of what the handles act on, in stage points.
    private func targetCenter(fit: CGFloat) -> CGPoint {
        if case .layer(let a) = handleTarget, case .image(_, let r, _) = a.shape {
            return CGPoint(x: r.midX * fit, y: r.midY * fit)
        }
        return CGPoint(x: model.layout.center.x * fit, y: model.layout.center.y * fit)
    }

    /// Clockwise turn of what the handles act on (for the resize cursor).
    private var targetAngle: Double {
        if case .layer(let a) = handleTarget, case .image(_, _, let angle) = a.shape { return angle }
        return model.placement.rotation
    }

    /// Stage point (view points) → canvas pixel, where objects live.
    private func toCanvas(_ p: CGPoint, fit: CGFloat) -> CGPoint { CGPoint(x: p.x / fit, y: p.y / fit) }

    private func corners(fit: CGFloat) -> [CGPoint] {
        let t = CGAffineTransform(scaleX: fit, y: fit)
        if case .layer(let a) = handleTarget, case .image(_, let r, let angle) = a.shape {
            return Annotation.corners(of: r, turned: angle).map { $0.applying(t) }
        }
        return model.imageCorners.map { $0.applying(t) }
    }

    /// Whether a stage point is on what the handles act on.
    private func onTarget(_ p: CGPoint, fit: CGFloat) -> Bool {
        let q = toCanvas(p, fit: fit)
        if case .layer(let a) = handleTarget { return model.hit(q)?.id == a.id }
        return model.isOnImage(q)
    }

    private enum Handle { case scale(Int), rotate(Int) }

    private func handle(at p: CGPoint, fit: CGFloat) -> Handle? {
        guard showsHandles else { return nil }
        let cs = corners(fit: fit)
        if let i = cs.indices.first(where: { hypot(cs[$0].x - p.x, cs[$0].y - p.y) <= Self.handleRadius }) { return .scale(i) }
        if !onTarget(p, fit: fit), let i = cs.indices.first(where: { hypot(cs[$0].x - p.x, cs[$0].y - p.y) <= Self.rotateRadius }) {
            return .rotate(i)
        }
        return nil
    }

    private func handles(fit: CGFloat) -> some View {
        let cs = corners(fit: fit)
        return Canvas { context, _ in
            var frame = Path()
            frame.addLines(cs)
            frame.closeSubpath()
            context.stroke(frame, with: .color(.accentColor), lineWidth: 1)
            for c in cs {
                let r = CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)
                context.fill(Path(r), with: .color(.white))
                context.stroke(Path(r), with: .color(.accentColor), lineWidth: 1)
            }
        }
    }

    private func stageGesture(fit: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.stage))
            .onChanged { value in
                let center = targetCenter(fit: fit)
                if stageDrag == nil {
                    stageDrag = startDrag(at: value.startLocation, fit: fit)
                    if case .annotate = stageDrag { begin(at: toCanvas(value.startLocation, fit: fit)) }
                }
                switch stageDrag {
                case .annotate:
                    change(to: toCanvas(value.location, fit: fit), from: toCanvas(value.startLocation, fit: fit))
                case .marquee:
                    let a = toCanvas(value.startLocation, fit: fit), b = toCanvas(value.location, fit: fit)
                    marquee = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
                case .move(let from):
                    model.moveImage(to: CGSize(width: from.width + value.translation.width / fit,
                                               height: from.height + value.translation.height / fit))
                case .scale(let from):
                    let d0 = hypot(value.startLocation.x - center.x, value.startLocation.y - center.y)
                    let d1 = hypot(value.location.x - center.x, value.location.y - center.y)
                    if d0 > 1 { model.scaleImage(to: from * d1 / d0) }
                case .rotate(let from):
                    let a0 = atan2(value.startLocation.y - center.y, value.startLocation.x - center.x)
                    let a1 = atan2(value.location.y - center.y, value.location.x - center.x)
                    var angle = from + Double(a1 - a0)
                    if NSEvent.modifierFlags.contains(.shift) { angle = (angle / (.pi / 12)).rounded() * (.pi / 12) }
                    model.rotateImage(to: angle)
                case .layerScale(let id, let from):
                    let d0 = hypot(value.startLocation.x - center.x, value.startLocation.y - center.y)
                    let d1 = hypot(value.location.x - center.x, value.location.y - center.y)
                    guard d0 > 1, var a = model.annotations.first(where: { $0.id == id }),
                          case .image(let img, _, let angle) = a.shape else { break }
                    let k = max(d1 / d0, 16 / min(from.width, from.height))
                    let size = CGSize(width: from.width * k, height: from.height * k)
                    a.shape = .image(img, CGRect(x: from.midX - size.width / 2, y: from.midY - size.height / 2,
                                                 width: size.width, height: size.height), angle)
                    model.update(a)
                case .layerRotate(let id, let from):
                    guard var a = model.annotations.first(where: { $0.id == id }),
                          case .image(let img, let r, _) = a.shape else { break }
                    let a0 = atan2(value.startLocation.y - center.y, value.startLocation.x - center.x)
                    let a1 = atan2(value.location.y - center.y, value.location.x - center.x)
                    var angle = from + Double(a1 - a0)
                    if NSEvent.modifierFlags.contains(.shift) { angle = (angle / (.pi / 12)).rounded() * (.pi / 12) }
                    a.shape = .image(img, r, atan2(sin(angle), cos(angle)))
                    model.update(a)
                case nil: break
                }
            }
            .onEnded { value in
                switch stageDrag {
                case .annotate: end(at: toCanvas(value.location, fit: fit))
                case .marquee(let adding):
                    if let m = marquee, m.width + m.height > 4 / fit { model.select(in: m, adding: adding) }
                    else if !adding { model.selectedID = nil }
                    marquee = nil
                case .move, .scale, .rotate, .layerScale, .layerRotate:
                    if model.backdropUnchangedSinceCheckpoint { model.dropCheckpoint() }
                case nil: break
                }
                stageDrag = nil
            }
    }

    /// Handles scale or rotate. With Select: an object selects and drags it (⇧ adds it to the selection), the image
    /// moves it, empty space draws a selection rectangle. Other tools draw.
    private func startDrag(at p: CGPoint, fit: CGFloat) -> StageDrag {
        guard model.editingTextID == nil else { return .annotate }
        if let h = handle(at: p, fit: fit), let target = handleTarget {
            finishText()
            model.checkpoint()
            switch (h, target) {
            case (.scale, .image): return .scale(from: model.placement.scale)
            case (.rotate, .image): return .rotate(from: model.placement.rotation)
            case (.scale, .layer(let a)):
                if case .image(_, let r, _) = a.shape { return .layerScale(a.id, from: r) }
            case (.rotate, .layer(let a)):
                if case .image(_, _, let angle) = a.shape { return .layerRotate(a.id, from: angle) }
            }
        }
        let q = toCanvas(p, fit: fit)
        let shift = NSEvent.modifierFlags.contains(.shift)
        guard model.tool == .select, model.hit(q) == nil else { return .annotate }
        finishText()
        if model.backdrop != nil, model.isOnImage(q) {
            if shift { model.imageSelected.toggle(); return .marquee(adding: true) }
            model.checkpoint()
            if model.imageSelected, !model.selectedIDs.isEmpty {  // the image is part of a group: move them all
                group = (model.annotations.filter { model.selectedIDs.contains($0.id) }, model.placement.offset)
                return .annotate
            }
            model.selectedID = nil
            return .move(from: model.placement.offset)
        }
        return .marquee(adding: shift)
    }

    private func hover(_ phase: HoverPhase, fit: CGFloat) {
        guard case .active(let p) = phase else { NSCursor.arrow.set(); return }
        switch handle(at: p, fit: fit) {
        case .scale(let i):
            // Corners 0 and 2 run top-left ↔ bottom-right before the image is turned.
            let diagonal = (i % 2 == 0) == (abs(atan2(sin(targetAngle), cos(targetAngle))) < .pi / 2)
            Self.resizeCursor(diagonal).set()
        case .rotate: Self.rotateCursor.set()
        case nil:
            let q = toCanvas(p, fit: fit)
            let onImage = model.isOnImage(q)
            if model.backdrop != nil, model.tool == .select, onImage, model.hit(q) == nil {
                NSCursor.openHand.set()
            } else {
                NSCursor.arrow.set()
            }
        }
    }

    private static func resizeCursor(_ topLeftToBottomRight: Bool) -> NSCursor {
        NSCursor.frameResize(position: topLeftToBottomRight ? .topLeft : .topRight, directions: .all)
    }

    private static let rotateCursor: NSCursor = {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        let image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Rotate")?
            .withSymbolConfiguration(config) ?? NSImage()
        return NSCursor(image: image, hotSpot: CGPoint(x: image.size.width / 2, y: image.size.height / 2))
    }()

    private var backdropButton: some View {
        Button { finishText(); showBackdrop.toggle() } label: {
            Image(systemName: "rectangle.center.inset.filled").frame(width: 26, height: 22)
        }
        .buttonStyle(.borderless)
        .background(model.backdrop != nil ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 6))
        .help("Background: put the image on a color, gradient or picture")
        .popover(isPresented: $showBackdrop, arrowEdge: .bottom) {
            Form {
                Toggle("Background", isOn: Binding(get: { model.backdrop != nil }, set: { model.setBackdrop(on: $0) }))
                if model.backdrop != nil {
                    BackdropControls(backdrop: Binding(get: { model.backdrop ?? .default }, set: { model.setBackdrop($0) }),
                                     offersNone: false)
                    LabeledContent("Size") {
                        Slider(value: Binding(get: { model.placement.scale }, set: { model.scaleImage(to: $0) }),
                               in: EditorModel.scaleRange)
                        Text("\(Int((model.placement.scale * 100).rounded()))%").monospacedDigit()
                            .frame(width: 48, alignment: .trailing)
                    }
                    LabeledContent("Rotation") {
                        Slider(value: Binding(get: { model.placement.rotation * 180 / .pi },
                                              set: { model.rotateImage(to: $0 * .pi / 180) }), in: -180...180)
                        Text("\(Int((model.placement.rotation * 180 / .pi).rounded()))°").monospacedDigit()
                            .frame(width: 48, alignment: .trailing)
                    }
                    LabeledContent("Position") {
                        Button("Reset") { model.resetPlacement() }
                            .disabled(model.placement == .identity)
                    }
                }
            }
            .formStyle(.grouped)
            .frame(width: 400)
            .fixedSize(horizontal: false, vertical: true)
            .onAppear { model.checkpoint() }  // one undo step for everything changed in the popover
            .onDisappear { if model.backdropUnchangedSinceCheckpoint { model.dropCheckpoint() } }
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
            backdropButton
            Button {
                Task { if !(await model.removeBackground()) { noSubject = true } }
            } label: {
                if model.isRemovingBackground { ProgressView().controlSize(.small) }
                else { Image(systemName: "person.and.background.dotted") }
            }
            .disabled(model.isRemovingBackground)
            .help("Remove background, keeping only the subject")
            if !model.selectedIDs.isEmpty {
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

    private var baseImage: some View {
        Canvas { context, size in
            context.withCGContext { cg in
                // SwiftUI's CG context is top-left; draw the image the right way up.
                cg.translateBy(x: 0, y: size.height)
                cg.scaleBy(x: 1, y: -1)
                cg.draw(model.base, in: CGRect(origin: .zero, size: size))
            }
        }
    }

    /// Pictures (`pictures: true`) or the other marks, drawn over the whole stage through the placement, so
    /// they can reach past the image's edges onto the background, as in the export.
    private func marks(fit: CGFloat, pictures: Bool) -> some View {
        Canvas { context, _ in
            context.withCGContext { cg in
                cg.scaleBy(x: fit, y: fit)
                let all = model.annotations + (draft.map { [$0] } ?? [])
                if pictures {
                    for a in all where a.isImage { AnnotationRenderer.draw(a, base: model.base, in: cg, scale: 1) }
                    return
                }
                // Pixelation reads the pictures too.
                let under = all.contains(where: \.isImage) && all.contains { if case .blur = $0.shape { true } else { false } }
                    ? model.composite : model.base
                for a in all where !a.isImage && a.id != model.editingTextID {
                    AnnotationRenderer.draw(a, base: under, in: cg, scale: 1)
                }
                // Dashed outlines: every selected object (a lone picture shows handles instead), and the image
                // when it is part of the selection.
                let px = 1 / fit  // one screen point in canvas pixels
                cg.setStrokeColor(NSColor.controlAccentColor.cgColor)
                cg.setLineWidth(px)
                cg.setLineDash(phase: 0, lengths: [4 * px, 3 * px])
                let lonePicture = model.selectedID.flatMap { id in model.annotations.first { $0.id == id } }?.isImage ?? false
                for a in model.annotations where model.selectedIDs.contains(a.id) && !lonePicture {
                    if case .image(_, let r, let angle) = a.shape {
                        cg.addLines(between: Annotation.corners(of: r, turned: angle)); cg.closePath(); cg.strokePath()
                    } else {
                        cg.stroke(a.bounds.insetBy(dx: -4 * px, dy: -4 * px))
                    }
                }
                if model.imageSelected {
                    cg.addLines(between: model.imageCorners); cg.closePath(); cg.strokePath()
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

    private func begin(at p: CGPoint) {
        finishText()
        dragStart = p
        moved = false
        canvasFocused = true
        if group != nil { moving = nil; return }  // startDrag set up a group move (the image with objects)
        if let target = model.hit(p) {
            // Clicking an object with any tool selects it and lets you drag it; ⇧ adds or removes it, and
            // dragging one of several selected objects moves them all.
            wasSelected = model.selectedID == target.id
            moving = nil
            if NSEvent.modifierFlags.contains(.shift) {
                if model.selectedIDs.contains(target.id) { model.selectedIDs.remove(target.id) }
                else { model.selectedIDs.insert(target.id) }
            } else if !model.selectedIDs.contains(target.id) {
                model.selectedID = target.id
            }
            if model.selectedIDs.contains(target.id) {
                if model.selectedIDs.count > 1 || model.imageSelected {
                    group = (model.annotations.filter { model.selectedIDs.contains($0.id) },
                             model.imageSelected ? model.placement.offset : nil)
                } else {
                    moving = target
                }
                model.checkpoint()
            }
        } else {
            moving = nil
            model.selectedID = nil
        }
    }

    private func change(to p: CGPoint, from s: CGPoint) {
        let rect = CGRect(x: min(s.x, p.x), y: min(s.y, p.y), width: abs(p.x - s.x), height: abs(p.y - s.y))
        let w = model.strokeWidth
        if hypot(p.x - s.x, p.y - s.y) > 2 * model.pixelsPerPoint { moved = true }
        let d = CGSize(width: p.x - s.x, height: p.y - s.y)
        if let g = group {
            for a in g.objects { model.update(a.moved(by: d)) }
            if let from = g.image { model.moveImage(to: CGSize(width: from.width + d.width, height: from.height + d.height)) }
            return
        }
        if let m = moving {
            model.update(m.moved(by: d))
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
        defer { dragStart = nil; moving = nil; group = nil }
        if group != nil {
            if !moved { model.dropCheckpoint() }
            return
        }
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
        model.changeSelected { $0.color = color }
    }

    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
        if model.editingTextID == nil, press.modifiers == .command, press.characters == "a" {
            model.selectAll(); return .handled
        }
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
    private static var keyMonitors: [ObjectIdentifier: Any] = [:]

    /// The clipboard's picture and its pixels per point (Retina screenshots are 2).
    private static func clipboardImage() -> (CGImage, CGFloat)? {
        let pb = NSPasteboard.general
        guard let image = NSImage(pasteboard: pb),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let ppp = image.size.width > 0 ? max(1, CGFloat(cg.width) / image.size.width) : 1
        return (cg, ppp)
    }

    static func show(image: CGImage, backdrop: WindowBackdrop? = nil, pixelsPerPoint: CGFloat,
                     deliver: @escaping (Data, NSSize) -> Void) {
        show(EditorModel(image: image, backdrop: backdrop, pixelsPerPoint: pixelsPerPoint), deliver: deliver)
    }

    /// Several pictures (with their pixels per point) side by side on one background, each movable,
    /// scalable, rotatable and deletable.
    static func show(images: [(CGImage, CGFloat)], deliver: @escaping (Data, NSSize) -> Void) {
        guard let first = images.first else { return }
        if images.count == 1 { return show(image: first.0, pixelsPerPoint: first.1, deliver: deliver) }
        let ppp = images.map(\.1).max() ?? 1
        let sizes = images.map { CGSize(width: CGFloat($0.0.width) * ppp / $0.1, height: CGFloat($0.0.height) * ppp / $0.1) }
        let gap = (32 * ppp).rounded()
        let width = sizes.reduce(0) { $0 + $1.width } + gap * CGFloat(images.count - 1)
        let height = sizes.map(\.height).max() ?? 1
        guard let ctx = CGContext(data: nil, width: Int(width.rounded()), height: Int(height.rounded()), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let board = ctx.makeImage() else { return }  // a transparent board the pictures lie on
        let saved = WindowBackdrop.load(from: .standard)
        let model = EditorModel(image: board, backdrop: saved.isFramed ? saved : .default, pixelsPerPoint: ppp)
        var x: CGFloat = 0
        for (image, size) in zip(images.map(\.0), sizes) {
            let rect = CGRect(x: x, y: (height - size.height) / 2, width: size.width, height: size.height)
                .applying(model.imageToCanvas)  // board pixels → canvas pixels
            model.annotations.append(Annotation(shape: .image(image, rect, 0), color: model.color, width: model.strokeWidth))
            x += size.width + gap
        }
        model.tool = .select
        show(model, deliver: deliver)
    }

    private static func show(_ model: EditorModel, deliver: @escaping (Data, NSSize) -> Void) {
        let pixelsPerPoint = model.pixelsPerPoint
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
        let canvas = model.layout.canvas
        let natural = NSSize(width: canvas.width / pixelsPerPoint + 24, height: canvas.height / pixelsPerPoint + 24 + 46)
        let size = NSSize(width: min(max(natural.width, 760), screen.width * 0.85),
                          height: min(max(natural.height, 420), screen.height * 0.85))
        window.setContentSize(size)
        window.center()
        window.isReleasedWhenClosed = false
        // Delete / ⌦ remove the selected mark wherever focus went (toolbar, popover, a drag on the stage),
        // except while typing in a text field.
        let deleteKeys: Set<UInt16> = [51, 117]
        keyMonitors[ObjectIdentifier(window)] = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak window] event in
            // ⌘A selects every object and the image (text fields still select their text).
            if let window, event.window === window, event.keyCode == 0,
               event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
               !(window.firstResponder is NSText), model.editingTextID == nil {
                model.selectAll()
                return nil
            }
            // ⌘V puts a picture from the clipboard on the image (text fields still paste text).
            if let window, event.window === window, event.keyCode == 9,
               event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
               !(window.firstResponder is NSText), model.editingTextID == nil {
                guard let (image, ppp) = clipboardImage() else { NSSound.beep(); return nil }
                model.addImage(image, pixelsPerPoint: ppp)
                return nil
            }
            guard let window, event.window === window, deleteKeys.contains(event.keyCode),
                  event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
                  !(window.firstResponder is NSText), model.editingTextID == nil, !model.selectedIDs.isEmpty
            else { return event }
            model.deleteSelected()
            return nil
        }
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated {
                if let monitor = keyMonitors.removeValue(forKey: ObjectIdentifier(window)) { NSEvent.removeMonitor(monitor) }
                open.removeAll { $0 === window }
            }
        }
        open.append(window)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}
