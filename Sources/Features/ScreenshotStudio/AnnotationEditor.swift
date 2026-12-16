import SwiftUI
import AppKit
import CoreImage
import UniformTypeIdentifiers

// MARK: - Model

enum AnnotationTool: String, CaseIterable, Identifiable {
    case arrow, rectangle, highlight, pen, text, pixelate

    var id: String { rawValue }

    var title: String {
        switch self {
        case .arrow: return "Arrow"
        case .rectangle: return "Box"
        case .highlight: return "Highlight"
        case .pen: return "Pen"
        case .text: return "Text"
        case .pixelate: return "Pixelate"
        }
    }

    var systemImage: String {
        switch self {
        case .arrow: return "arrow.up.right"
        case .rectangle: return "rectangle"
        case .highlight: return "highlighter"
        case .pen: return "scribble"
        case .text: return "textformat"
        case .pixelate: return "mosaic"
        }
    }
}

struct Annotation: Identifiable {
    let id = UUID()
    var tool: AnnotationTool
    var color: Color
    var lineWidth: CGFloat
    var start: CGPoint
    var end: CGPoint
    var points: [CGPoint] = []
    var text: String = ""

    var rect: CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
               width: abs(end.x - start.x), height: abs(end.y - start.y))
    }

    var fontSize: CGFloat { 10 + lineWidth * 3 }
}

final class EditorDocument: ObservableObject {
    let image: CGImage
    let pixelated: CGImage
    let scale: CGFloat
    /// Size in points; annotations use this coordinate space.
    let size: CGSize

    @Published var annotations: [Annotation] = []
    @Published var tool: AnnotationTool = .arrow
    @Published var color: Color = .red
    @Published var lineWidth: CGFloat = 4

    init(image: CGImage, scale: CGFloat) {
        self.image = image
        self.scale = scale
        self.size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        self.pixelated = Self.pixelate(image, blockSize: 12 * scale) ?? image
    }

    func undo() {
        _ = annotations.popLast()
    }

    @MainActor
    func renderedImage() -> CGImage? {
        let renderer = ImageRenderer(content: AnnotatedImage(document: self, annotations: annotations))
        renderer.scale = scale
        return renderer.cgImage
    }

    private static func pixelate(_ image: CGImage, blockSize: CGFloat) -> CGImage? {
        let input = CIImage(cgImage: image)
        guard let filter = CIFilter(name: "CIPixellate") else { return nil }
        filter.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
        filter.setValue(blockSize, forKey: kCIInputScaleKey)
        guard let output = filter.outputImage?.cropped(to: input.extent) else { return nil }
        return CIContext().createCGImage(output, from: input.extent)
    }
}

// MARK: - Rendering

/// The screenshot with annotations drawn on top, in point coordinates.
struct AnnotatedImage: View {
    @ObservedObject var document: EditorDocument
    let annotations: [Annotation]

    var body: some View {
        Canvas { context, _ in
            let bounds = CGRect(origin: .zero, size: document.size)
            context.draw(Image(decorative: document.image, scale: document.scale), in: bounds)
            for annotation in annotations {
                Self.draw(annotation, in: &context, document: document)
            }
        }
        .frame(width: document.size.width, height: document.size.height)
    }

    static func draw(_ a: Annotation, in context: inout GraphicsContext, document: EditorDocument) {
        let style = StrokeStyle(lineWidth: a.lineWidth, lineCap: .round, lineJoin: .round)
        switch a.tool {
        case .arrow:
            let dx = a.end.x - a.start.x, dy = a.end.y - a.start.y
            let length = hypot(dx, dy)
            guard length > 1 else { return }
            let angle = atan2(dy, dx)
            let head = max(12, a.lineWidth * 4)
            let spread: CGFloat = .pi / 7
            let base = CGPoint(x: a.end.x - cos(angle) * head * 0.8, y: a.end.y - sin(angle) * head * 0.8)
            var shaft = Path()
            shaft.move(to: a.start)
            shaft.addLine(to: base)
            context.stroke(shaft, with: .color(a.color), style: style)
            var tip = Path()
            tip.move(to: a.end)
            tip.addLine(to: CGPoint(x: a.end.x - cos(angle - spread) * head, y: a.end.y - sin(angle - spread) * head))
            tip.addLine(to: CGPoint(x: a.end.x - cos(angle + spread) * head, y: a.end.y - sin(angle + spread) * head))
            tip.closeSubpath()
            context.fill(tip, with: .color(a.color))

        case .rectangle:
            context.stroke(Path(roundedRect: a.rect, cornerRadius: 4), with: .color(a.color), style: style)

        case .highlight:
            var layer = context
            layer.blendMode = .multiply
            layer.fill(Path(a.rect), with: .color(a.color.opacity(0.4)))

        case .pen:
            guard let first = a.points.first else { return }
            var path = Path()
            path.move(to: first)
            for p in a.points.dropFirst() { path.addLine(to: p) }
            context.stroke(path, with: .color(a.color), style: style)

        case .text:
            guard !a.text.isEmpty else { return }
            let text = Text(a.text)
                .font(.system(size: a.fontSize, weight: .semibold))
                .foregroundColor(a.color)
            context.draw(text, at: a.start, anchor: .topLeading)

        case .pixelate:
            var layer = context
            layer.clip(to: Path(a.rect))
            layer.draw(Image(decorative: document.pixelated, scale: document.scale),
                       in: CGRect(origin: .zero, size: document.size))
        }
    }
}

// MARK: - Editor

struct AnnotationEditorView: View {
    @ObservedObject var document: EditorDocument
    let close: () -> Void

    @State private var draft: Annotation?
    @State private var editingText: Annotation?
    @State private var textValue = ""
    @State private var status: String?
    @FocusState private var textFocused: Bool

    private let swatches: [Color] = [.red, .orange, .yellow, .green, .blue, .purple, .black, .white]

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            canvas
        }
        .frame(minWidth: 600, minHeight: 320)
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: Spacing.medium) {
            Picker("Tool", selection: $document.tool) {
                ForEach(AnnotationTool.allCases) { tool in
                    Image(systemName: tool.systemImage).help(tool.title).tag(tool)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 260)

            HStack(spacing: 4) {
                ForEach(swatches, id: \.self) { color in
                    Circle()
                        .fill(color)
                        .overlay(Circle().stroke(Color.primary.opacity(document.color == color ? 0.9 : 0.2),
                                                 lineWidth: document.color == color ? 2 : 1))
                        .frame(width: 16, height: 16)
                        .onTapGesture { document.color = color }
                }
            }

            Slider(value: $document.lineWidth, in: 1...12) { Text("Size") }
                .labelsHidden()
                .frame(width: 90)
                .help("Stroke and text size")

            Spacer()

            if let status {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }

            Button { commitText(); document.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .keyboardShortcut("z")
                .help("Undo (⌘Z)")
                .disabled(document.annotations.isEmpty)

            Button("Save…") { save() }
                .keyboardShortcut("s")

            Button("Copy") { copy(andClose: false) }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .help("Copy (⇧⌘C)")

            Button("Copy & Close") { copy(andClose: true) }
                .keyboardShortcut(.return, modifiers: .command)
                .buttonStyle(.borderedProminent)
                .help("Copy and close (⌘↩)")
        }
        .padding(.horizontal, Spacing.medium)
        .padding(.vertical, 10)
    }

    // MARK: Canvas

    private var canvas: some View {
        GeometryReader { geo in
            let size = document.size
            let fit = min(1, (geo.size.width - 32) / size.width, (geo.size.height - 32) / size.height)
            let shown = draft.map { document.annotations + [$0] } ?? document.annotations

            AnnotatedImage(document: document, annotations: shown)
                .scaleEffect(fit, anchor: .topLeading)
                .frame(width: size.width * fit, height: size.height * fit, alignment: .topLeading)
                .contentShape(Rectangle())
                .gesture(drawGesture(scale: fit))
                .overlay(alignment: .topLeading) {
                    if let editing = editingText {
                        TextField("Type text", text: $textValue)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: max(12, editing.fontSize * fit)))
                            .frame(width: 260)
                            .focused($textFocused)
                            .onSubmit(commitText)
                            .offset(x: editing.start.x * fit, y: editing.start.y * fit)
                    }
                }
                .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .background(Color(nsColor: .underPageBackgroundColor))
    }

    private func drawGesture(scale: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let start = CGPoint(x: value.startLocation.x / scale, y: value.startLocation.y / scale)
                let current = CGPoint(x: value.location.x / scale, y: value.location.y / scale)
                guard document.tool != .text else { return }
                if draft == nil {
                    commitText()
                    draft = Annotation(tool: document.tool, color: document.color, lineWidth: document.lineWidth,
                                       start: start, end: current, points: [start])
                } else {
                    draft?.end = current
                    if document.tool == .pen { draft?.points.append(current) }
                }
            }
            .onEnded { value in
                let point = CGPoint(x: value.location.x / scale, y: value.location.y / scale)
                if document.tool == .text {
                    commitText()
                    editingText = Annotation(tool: .text, color: document.color, lineWidth: document.lineWidth,
                                             start: point, end: point)
                    textValue = ""
                    DispatchQueue.main.async { textFocused = true }
                    return
                }
                if var finished = draft {
                    finished.end = point
                    let tiny = finished.tool == .pen ? finished.points.count < 2 : max(finished.rect.width, finished.rect.height) < 3
                    if !tiny { document.annotations.append(finished) }
                }
                draft = nil
            }
    }

    // MARK: Actions

    private func commitText() {
        guard var editing = editingText else { return }
        let trimmed = textValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            editing.text = trimmed
            document.annotations.append(editing)
        }
        editingText = nil
        textValue = ""
    }

    private func copy(andClose: Bool) {
        commitText()
        guard let image = document.renderedImage() else { return }
        ScreenshotService.copyToClipboard(image, scale: document.scale) {
            if andClose { close() } else { flash("Copied") }
        }
    }

    private func save() {
        commitText()
        guard let image = document.renderedImage() else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        panel.nameFieldStringValue = "Screenshot \(formatter.string(from: Date())).png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        do {
            try rep.representation(using: .png, properties: [:])?.write(to: url)
            flash("Saved")
        } catch {
            flash("Save failed")
        }
    }

    private func flash(_ message: String) {
        status = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if status == message { status = nil }
        }
    }
}
