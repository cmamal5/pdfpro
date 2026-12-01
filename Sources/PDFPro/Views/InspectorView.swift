import PDFKit
import SwiftUI

struct InspectorView: View {
    @ObservedObject var editor: EditorState
    @FocusState private var textFocused: Bool

    var body: some View {
        Form {
            Section("Tool — \(editor.tool.title)") {
                if editor.tool != .select && editor.tool != .redact && editor.tool != .signature {
                    ColorPicker("Color", selection: colorBinding, supportsOpacity: false)
                    ColorSwatches(selection: colorBinding)
                }
                if editor.tool.usesStroke && editor.tool != .redact {
                    LabeledContent("Line width") {
                        Slider(value: $editor.lineWidth, in: 0.5...12)
                        Text(String(format: "%.1f", editor.lineWidth)).monospacedDigit().frame(width: 32)
                    }
                }
                if editor.tool == .rectangle || editor.tool == .oval {
                    Toggle("Fill", isOn: $editor.fillShapes)
                }
                if editor.tool == .text {
                    Stepper("Font size: \(Int(editor.fontSize))", value: $editor.fontSize, in: 6...96)
                }
                if editor.tool == .signature {
                    Button(editor.pendingSignature == nil ? "Choose Signature…" : "Change Signature…") {
                        editor.activeSheet = .signatures
                    }
                    Slider(value: $editor.signatureHeight, in: 20...140) { Text("Size") }
                }
                if [.text, .signature, .note].contains(editor.tool) {
                    Toggle("Keep tool after placing", isOn: $editor.stickyTool)
                }
                Text(hint).font(.caption).foregroundStyle(.secondary)
            }

            if let ann = editor.selectedAnnotation {
                selectionSection(ann)
            }

            Section("Document") {
                LabeledContent("Pages", value: "\(editor.pageCount)")
                LabeledContent("Zoom", value: "\(editor.zoomPercent)%")
                Picker("Layout", selection: $editor.displayMode) {
                    Text("Continuous").tag(PDFDisplayMode.singlePageContinuous)
                    Text("Single Page").tag(PDFDisplayMode.singlePage)
                    Text("Two Pages").tag(PDFDisplayMode.twoUpContinuous)
                }
                if let attrs = editor.document?.documentAttributes {
                    if let author = attrs[PDFDocumentAttribute.authorAttribute] as? String, !author.isEmpty {
                        LabeledContent("Author", value: author)
                    }
                    if let creator = attrs[PDFDocumentAttribute.creatorAttribute] as? String, !creator.isEmpty {
                        LabeledContent("Creator", value: creator)
                    }
                }
                if editor.protection != nil {
                    Label("Password protected", systemImage: "lock.fill").foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: editor.inspectorFocusRequested) { _, requested in
            if requested {
                textFocused = true
                editor.inspectorFocusRequested = false
            }
        }
    }

    private var hint: String {
        switch editor.tool {
        case .select: return "Click an annotation to select it. Drag to move, ⌫ to delete."
        case .highlight, .underline, .strikeOut: return "Drag across text to mark it up."
        case .note: return "Click to drop a sticky note, then type in the inspector."
        case .text: return "Click to place a text box, then edit its text here."
        case .ink: return "Drag to draw freehand."
        case .rectangle, .oval: return "Drag to draw. Hold ⇧ for a square/circle."
        case .line, .arrow: return "Drag to draw. Hold ⇧ to snap to 45°."
        case .redact: return "Drag over content to mark it, then Tools ▸ Apply Redactions."
        case .signature: return "Click where the signature should go."
        }
    }

    private var colorBinding: Binding<Color> {
        Binding(
            get: { Color(nsColor: editor.currentColor) },
            set: { editor.currentColor = NSColor($0) }
        )
    }

    @ViewBuilder
    private func selectionSection(_ ann: PDFAnnotation) -> some View {
        Section("Selected — \(AnnotationFactory.displayName(ann))") {
            if ann.type == "FreeText" || ann.type == "Text" || ann.type == "Square" || ann.type == "Circle" || ann.type == "Highlight" {
                TextEditor(text: Binding(
                    get: { ann.contents ?? "" },
                    set: { value in
                        ann.contents = value
                        if ann.type == "FreeText" { AnnotationFactory.fitTextBox(ann) }
                        editor.refresh(ann)
                    }
                ))
                .focused($textFocused)
                .font(.body)
                .frame(minHeight: 70)
                .overlay(alignment: .topLeading) {
                    if (ann.contents ?? "").isEmpty {
                        Text(ann.type == "FreeText" ? "Text" : "Comment").foregroundStyle(.tertiary).padding(4)
                            .allowsHitTesting(false)
                    }
                }
            }
            if ann.type == "FreeText" {
                Stepper("Font size: \(Int(ann.font?.pointSize ?? 14))", onIncrement: {
                    setFont(ann, delta: 1)
                }, onDecrement: {
                    setFont(ann, delta: -1)
                })
            }
            if !RedactionService.isRedaction(ann) {
                ColorPicker("Color", selection: Binding(
                    get: { Color(nsColor: ann.type == "FreeText" ? (ann.fontColor ?? .black) : ann.color) },
                    set: { editor.applyColorToSelection(NSColor($0)) }
                ), supportsOpacity: false)
            }
            if let page = ann.page, let index = editor.document?.index(for: page) {
                LabeledContent("Page", value: "\(index + 1)")
            }
            Button("Delete Annotation", role: .destructive) { editor.deleteSelectedAnnotation() }
        }
    }

    private func setFont(_ ann: PDFAnnotation, delta: CGFloat) {
        let size = max(6, min(96, (ann.font?.pointSize ?? 14) + delta))
        ann.font = NSFont.systemFont(ofSize: size)
        AnnotationFactory.fitTextBox(ann)
        editor.refresh(ann)
    }
}

private struct ColorSwatches: View {
    @Binding var selection: Color
    private let colors: [NSColor] = [.systemYellow, .systemGreen, .systemBlue, .systemPink, .systemRed, .systemOrange, .systemPurple, .black]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(colors, id: \.self) { color in
                Circle()
                    .fill(Color(nsColor: color))
                    .frame(width: 18, height: 18)
                    .overlay(Circle().stroke(.primary.opacity(0.2)))
                    .onTapGesture { selection = Color(nsColor: color) }
            }
        }
    }
}
