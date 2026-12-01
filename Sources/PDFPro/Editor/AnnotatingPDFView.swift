import AppKit
import PDFKit

/// PDFView subclass that turns mouse input into annotations for the active tool,
/// and supports selecting, moving and deleting annotations.
final class AnnotatingPDFView: PDFView {
    weak var editor: EditorState?

    private var dragPage: PDFPage?
    private var dragStart: CGPoint = .zero
    private var liveAnnotation: PDFAnnotation?
    private var inkPath: NSBezierPath?
    private var movingAnnotation: PDFAnnotation?
    private var moveOffset: CGPoint = .zero
    private var didCheckpointMove = false

    override var acceptsFirstResponder: Bool { true }

    // MARK: - Geometry helpers

    private func pageAndPoint(for event: NSEvent) -> (PDFPage, CGPoint)? {
        let viewPoint = convert(event.locationInWindow, from: nil)
        guard let page = page(for: viewPoint, nearest: true) else { return nil }
        return (page, convert(viewPoint, to: page))
    }

    // MARK: - Mouse

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let editor, let (page, point) = pageAndPoint(for: event) else {
            return super.mouseDown(with: event)
        }
        let tool = editor.tool

        if tool == .select || tool.isTextMarkup {
            if tool == .select, let ann = page.annotation(at: point), AnnotationFactory.isUserEditable(ann) {
                editor.selectedAnnotation = ann
                movingAnnotation = ann
                dragPage = page
                moveOffset = CGPoint(x: point.x - ann.bounds.minX, y: point.y - ann.bounds.minY)
                didCheckpointMove = false
                if event.clickCount == 2 { editor.inspectorFocusRequested = true }
                return
            }
            if tool == .select { editor.selectedAnnotation = nil }
            return super.mouseDown(with: event)
        }

        dragPage = page
        dragStart = point
        let style = editor.currentStyle

        switch tool {
        case .note:
            editor.checkpoint()
            let ann = AnnotationFactory.note(at: point, color: style.color)
            page.addAnnotation(ann)
            editor.didAdd(ann)
            editor.inspectorFocusRequested = true
            dragPage = nil
        case .text:
            editor.checkpoint()
            let ann = AnnotationFactory.textBox(at: point, style: style)
            page.addAnnotation(ann)
            editor.didAdd(ann)
            editor.inspectorFocusRequested = true
            editor.setToolAfterPlacement()
            dragPage = nil
        case .signature:
            guard let signature = editor.pendingSignature else {
                editor.activeSheet = .signatures
                dragPage = nil
                return
            }
            editor.checkpoint()
            let ann = AnnotationFactory.signature(signature, centeredAt: point, height: editor.signatureHeight)
            page.addAnnotation(ann)
            editor.didAdd(ann)
            editor.setToolAfterPlacement()
            dragPage = nil
        case .ink:
            editor.checkpoint()
            let path = NSBezierPath()
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: point)
            inkPath = path
        default:
            editor.checkpoint()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let editor, let page = dragPage else { return super.mouseDragged(with: event) }
        let viewPoint = convert(event.locationInWindow, from: nil)
        let point = convert(viewPoint, to: page)

        if let ann = movingAnnotation {
            if !didCheckpointMove {
                // Snapshot before the first movement, then re-find the annotation in the
                // live document (checkpoint does not replace the document).
                editor.checkpoint()
                didCheckpointMove = true
            }
            var bounds = ann.bounds
            bounds.origin = CGPoint(x: point.x - moveOffset.x, y: point.y - moveOffset.y)
            ann.bounds = bounds
            annotationsChanged(on: page)
            editor.markDirty(thumbnails: false)
            return
        }

        let tool = editor.tool
        let style = editor.currentStyle
        if tool == .ink, let path = inkPath {
            path.line(to: point)
            replaceLive(with: AnnotationFactory.ink(path: path, style: style), on: page)
        } else if tool.isShape {
            var end = point
            if event.modifierFlags.contains(.shift) { end = constrain(from: dragStart, to: point, tool: tool) }
            replaceLive(with: AnnotationFactory.shape(tool, from: dragStart, to: end, style: style), on: page)
        } else {
            super.mouseDragged(with: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            dragPage = nil
            liveAnnotation = nil
            inkPath = nil
            movingAnnotation = nil
        }
        guard let editor else { return super.mouseUp(with: event) }
        let tool = editor.tool

        if movingAnnotation != nil {
            if didCheckpointMove { editor.markDirty() }
            return
        }

        if tool.isTextMarkup {
            super.mouseUp(with: event)
            applyMarkup(tool)
            return
        }

        if let live = liveAnnotation {
            editor.didAdd(live)
            return
        }

        if tool == .select {
            super.mouseUp(with: event)
        } else if (tool.isShape || tool == .ink), dragPage != nil {
            // Click without drag: discard the checkpoint so undo isn't polluted.
            editor.discardLastCheckpoint()
        }
    }

    override func mouseMoved(with event: NSEvent) {
        if let tool = editor?.tool, tool != .select, !tool.isTextMarkup {
            NSCursor.crosshair.set()
        } else {
            super.mouseMoved(with: event)
        }
    }

    // MARK: - Keyboard

    override func keyDown(with event: NSEvent) {
        guard let editor else { return super.keyDown(with: event) }
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        if event.keyCode == 51 || event.keyCode == 117 { // delete / forward delete
            if editor.selectedAnnotation != nil {
                editor.deleteSelectedAnnotation()
                return
            }
        }
        if event.keyCode == 53 { // escape
            editor.selectedAnnotation = nil
            editor.selectTool(.select)
            return
        }
        if mods.isEmpty || mods == .shift,
           let char = event.charactersIgnoringModifiers?.lowercased().first,
           let tool = EditorTool.allCases.first(where: { $0.key == char }) {
            editor.selectTool(tool)
            return
        }
        super.keyDown(with: event)
    }

    // MARK: - Private

    private func replaceLive(with ann: PDFAnnotation, on page: PDFPage) {
        if let live = liveAnnotation { page.removeAnnotation(live) }
        page.addAnnotation(ann)
        liveAnnotation = ann
    }

    private func applyMarkup(_ tool: EditorTool) {
        guard let editor, let selection = currentSelection,
              let text = selection.string, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        editor.checkpoint()
        let color = editor.currentStyle.color
        var added: PDFAnnotation?
        for line in selection.selectionsByLine() {
            for page in line.pages {
                let bounds = line.bounds(for: page)
                guard bounds.width > 0.5, bounds.height > 0.5 else { continue }
                let ann = AnnotationFactory.markup(tool, bounds: bounds, color: color)
                page.addAnnotation(ann)
                added = ann
            }
        }
        clearSelection()
        if let added { editor.didAdd(added) } else { editor.discardLastCheckpoint() }
    }

    private func constrain(from start: CGPoint, to end: CGPoint, tool: EditorTool) -> CGPoint {
        let dx = end.x - start.x, dy = end.y - start.y
        if tool == .line || tool == .arrow {
            // Snap to 45° increments.
            let angle = (atan2(dy, dx) / (.pi / 4)).rounded() * (.pi / 4)
            let length = hypot(dx, dy)
            return CGPoint(x: start.x + cos(angle) * length, y: start.y + sin(angle) * length)
        }
        let side = max(abs(dx), abs(dy))
        return CGPoint(x: start.x + (dx < 0 ? -side : side), y: start.y + (dy < 0 ? -side : side))
    }
}
