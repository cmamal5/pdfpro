import SwiftUI

struct SignatureSheet: View {
    @ObservedObject var editor: EditorState
    @ObservedObject private var store = SignatureStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var strokes: [[CGPoint]] = []
    @State private var current: [CGPoint] = []
    @State private var inkColor = Color(nsColor: NSColor(hex: "#1B2A6B")!)
    @State private var typedName = ""
    @State private var mode = 0  // 0 draw, 1 type

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Signatures").font(.title2.bold())

            if !store.signatures.isEmpty {
                Text("Saved").font(.headline)
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(store.signatures) { sig in
                            SignaturePreview(signature: sig)
                                .frame(width: 150, height: 60)
                                .padding(6)
                                .background(.background, in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
                                .onTapGesture { use(sig) }
                                .contextMenu { Button("Delete", role: .destructive) { store.remove(sig) } }
                                .help("Click to place this signature")
                        }
                    }
                }
                Divider()
            }

            Picker("", selection: $mode) {
                Text("Draw").tag(0)
                Text("Type").tag(1)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if mode == 0 {
                drawPad
            } else {
                TextField("Your name", text: $typedName)
                    .textFieldStyle(.roundedBorder)
                Text(typedName.isEmpty ? "Preview" : typedName)
                    .font(.custom("Snell Roundhand", size: 44))
                    .foregroundStyle(inkColor)
                    .frame(maxWidth: .infinity, minHeight: 90)
                    .background(.white, in: RoundedRectangle(cornerRadius: 8))
            }

            HStack {
                ColorPicker("Ink", selection: $inkColor, supportsOpacity: false).fixedSize()
                if mode == 0 { Button("Clear") { strokes = []; current = [] } }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save & Use", action: saveNew)
                    .keyboardShortcut(.defaultAction)
                    .disabled(mode == 0 ? strokes.isEmpty : typedName.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 560)
    }

    private var drawPad: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8).fill(.white)
            Path { p in
                p.move(to: CGPoint(x: 30, y: 140)); p.addLine(to: CGPoint(x: 480, y: 140))
            }
            .stroke(.gray.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4]))
            Canvas { ctx, _ in
                for stroke in strokes + [current] where !stroke.isEmpty {
                    var path = Path()
                    path.addLines(stroke)
                    ctx.stroke(path, with: .color(inkColor), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }
            }
            if strokes.isEmpty && current.isEmpty {
                Text("Sign here with your trackpad or mouse").foregroundStyle(.gray)
            }
        }
        .frame(height: 180)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { current.append($0.location) }
                .onEnded { _ in strokes.append(current); current = [] }
        )
    }

    private func saveNew() {
        let sig: Signature?
        if mode == 0 {
            sig = Signature.from(strokes: strokes, name: "Signature \(store.signatures.count + 1)", color: NSColor(inkColor))
        } else {
            sig = TypedSignatureRenderer.signature(from: typedName, color: NSColor(inkColor))
        }
        guard let sig else { return }
        store.add(sig)
        use(sig)
    }

    private func use(_ sig: Signature) {
        editor.pendingSignature = sig
        if editor.tool != .signature { editor.selectTool(.signature) }
        dismiss()
    }
}

struct SignaturePreview: View {
    let signature: Signature
    var body: some View {
        Canvas { ctx, size in
            let height = min(size.height, size.width / max(signature.aspect, 0.01))
            let width = height * signature.aspect
            let ox = (size.width - width) / 2, oy = (size.height - height) / 2
            for stroke in signature.strokes {
                var path = Path()
                path.addLines(stroke.map { CGPoint(x: ox + $0.x * height, y: oy + (1 - $0.y) * height) })
                ctx.stroke(path, with: .color(Color(nsColor: signature.nsColor)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }
        }
    }
}

/// Converts a typed name into vector strokes using the glyph outlines of a script font,
/// so typed signatures are stored the same way as drawn ones.
enum TypedSignatureRenderer {
    static func signature(from text: String, color: NSColor) -> Signature? {
        let font = NSFont(name: "Snell Roundhand", size: 100) ?? NSFont.systemFont(ofSize: 100)
        let attributed = NSAttributedString(string: text, attributes: [.font: font])
        let line = CTLineCreateWithAttributedString(attributed)
        let runs = CTLineGetGlyphRuns(line) as! [CTRun]
        var strokes: [[CGPoint]] = []

        for run in runs {
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            for (glyph, pos) in zip(glyphs, positions) {
                guard let path = CTFontCreatePathForGlyph(font, glyph, nil) else { continue }
                var currentStroke: [CGPoint] = []
                var last = CGPoint.zero
                path.applyWithBlock { element in
                    let e = element.pointee
                    func pt(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + pos.x, y: -(p.y + pos.y)) }
                    switch e.type {
                    case .moveToPoint:
                        if currentStroke.count > 1 { strokes.append(currentStroke) }
                        last = pt(e.points[0]); currentStroke = [last]
                    case .addLineToPoint:
                        last = pt(e.points[0]); currentStroke.append(last)
                    case .addQuadCurveToPoint:
                        let c = pt(e.points[0]), end = pt(e.points[1])
                        for t in stride(from: 0.2, through: 1.0, by: 0.2) {
                            let x = (1 - t) * (1 - t) * last.x + 2 * (1 - t) * t * c.x + t * t * end.x
                            let y = (1 - t) * (1 - t) * last.y + 2 * (1 - t) * t * c.y + t * t * end.y
                            currentStroke.append(CGPoint(x: x, y: y))
                        }
                        last = end
                    case .addCurveToPoint:
                        let c1 = pt(e.points[0]), c2 = pt(e.points[1]), end = pt(e.points[2])
                        for t in stride(from: 0.2, through: 1.0, by: 0.2) {
                            let mt = 1 - t
                            let x = mt * mt * mt * last.x + 3 * mt * mt * t * c1.x + 3 * mt * t * t * c2.x + t * t * t * end.x
                            let y = mt * mt * mt * last.y + 3 * mt * mt * t * c1.y + 3 * mt * t * t * c2.y + t * t * t * end.y
                            currentStroke.append(CGPoint(x: x, y: y))
                        }
                        last = end
                    case .closeSubpath:
                        if let first = currentStroke.first { currentStroke.append(first) }
                    @unknown default: break
                    }
                }
                if currentStroke.count > 1 { strokes.append(currentStroke) }
            }
        }
        return Signature.from(strokes: strokes, name: text, color: color)
    }
}
