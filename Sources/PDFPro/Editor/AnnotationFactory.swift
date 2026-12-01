import AppKit
import PDFKit

/// Creates PDFKit annotations for each tool. All rects/points are in page space.
enum AnnotationFactory {
    struct Style {
        var color: NSColor
        var lineWidth: CGFloat
        var fontSize: CGFloat
        var fill: Bool
    }

    static func border(_ width: CGFloat) -> PDFBorder {
        let b = PDFBorder()
        b.lineWidth = width
        return b
    }

    static func markup(_ tool: EditorTool, bounds: CGRect, color: NSColor) -> PDFAnnotation {
        let type: PDFAnnotationSubtype
        switch tool {
        case .underline: type = .underline
        case .strikeOut: type = .strikeOut
        default: type = .highlight
        }
        let ann = PDFAnnotation(bounds: bounds, forType: type, withProperties: nil)
        ann.color = tool == .highlight ? color.withAlphaComponent(0.45) : color
        return ann
    }

    static func ink(path: NSBezierPath, style: Style) -> PDFAnnotation {
        let pad = style.lineWidth * 2 + 2
        let bounds = path.bounds.insetBy(dx: -pad, dy: -pad)
        let ann = PDFAnnotation(bounds: bounds, forType: .ink, withProperties: nil)
        let local = path.copy() as! NSBezierPath
        local.transform(using: AffineTransform(translationByX: -bounds.minX, byY: -bounds.minY))
        local.lineWidth = style.lineWidth
        ann.add(local)
        ann.border = border(style.lineWidth)
        ann.color = style.color
        return ann
    }

    static func signature(_ signature: Signature, centeredAt center: CGPoint, height: CGFloat) -> PDFAnnotation {
        let width = height * signature.aspect
        let lineWidth = max(1, height / 28)
        let pad = lineWidth * 2
        let bounds = CGRect(x: center.x - width / 2 - pad, y: center.y - height / 2 - pad,
                            width: width + pad * 2, height: height + pad * 2)
        let ann = PDFAnnotation(bounds: bounds, forType: .ink, withProperties: nil)
        for path in signature.paths(height: height, lineWidth: lineWidth) {
            path.transform(using: AffineTransform(translationByX: pad, byY: pad))
            ann.add(path)
        }
        ann.border = border(lineWidth)
        ann.color = signature.nsColor
        ann.userName = "Signature"
        return ann
    }

    static func shape(_ tool: EditorTool, from start: CGPoint, to end: CGPoint, style: Style) -> PDFAnnotation {
        let rect = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                          width: abs(end.x - start.x), height: abs(end.y - start.y))
        switch tool {
        case .line, .arrow:
            let pad = max(style.lineWidth * 4, 8)
            let bounds = rect.insetBy(dx: -pad, dy: -pad)
            let ann = PDFAnnotation(bounds: bounds, forType: .line, withProperties: nil)
            ann.startPoint = CGPoint(x: start.x - bounds.minX, y: start.y - bounds.minY)
            ann.endPoint = CGPoint(x: end.x - bounds.minX, y: end.y - bounds.minY)
            ann.endLineStyle = tool == .arrow ? .closedArrow : .none
            ann.startLineStyle = .none
            ann.border = border(style.lineWidth)
            ann.color = style.color
            if tool == .arrow { ann.interiorColor = style.color }
            return ann
        case .redact:
            let ann = PDFAnnotation(bounds: rect, forType: .square, withProperties: nil)
            ann.color = .black
            ann.interiorColor = .black
            ann.border = border(0)
            ann.contents = "Redaction (apply via Tools ▸ Apply Redactions)"
            ann.setValue("1", forAnnotationKey: RedactionService.markerKey)
            return ann
        default:
            let ann = PDFAnnotation(bounds: rect, forType: tool == .oval ? .circle : .square, withProperties: nil)
            ann.color = style.color
            ann.border = border(style.lineWidth)
            if style.fill { ann.interiorColor = style.color.withAlphaComponent(0.25) }
            return ann
        }
    }

    static func textBox(at point: CGPoint, style: Style, text: String = "Type here") -> PDFAnnotation {
        let font = NSFont.systemFont(ofSize: style.fontSize)
        let width = max(PDFRenderer.textWidth(text, font: font) + 16, 120)
        let height = style.fontSize * 1.6 + 6
        let bounds = CGRect(x: point.x, y: point.y - height, width: width, height: height)
        let ann = PDFAnnotation(bounds: bounds, forType: .freeText, withProperties: nil)
        ann.contents = text
        ann.font = font
        ann.fontColor = style.color
        ann.color = .clear
        ann.border = border(0)
        return ann
    }

    /// Resizes a free-text annotation to fit its contents.
    static func fitTextBox(_ ann: PDFAnnotation) {
        guard ann.type == "FreeText" else { return }
        let font = ann.font ?? NSFont.systemFont(ofSize: 14)
        let lines = (ann.contents ?? "").components(separatedBy: "\n")
        let width = max(lines.map { PDFRenderer.textWidth($0, font: font) }.max() ?? 0, 40) + 16
        let height = CGFloat(max(lines.count, 1)) * font.pointSize * 1.3 + 8
        let top = ann.bounds.maxY
        ann.bounds = CGRect(x: ann.bounds.minX, y: top - height, width: width, height: height)
    }

    static func note(at point: CGPoint, color: NSColor) -> PDFAnnotation {
        let ann = PDFAnnotation(bounds: CGRect(x: point.x - 10, y: point.y - 10, width: 22, height: 22),
                                forType: .text, withProperties: nil)
        ann.color = color
        ann.iconType = .comment
        ann.contents = ""
        return ann
    }

    /// Annotations the user is allowed to select/move/delete in the editor.
    static func isUserEditable(_ ann: PDFAnnotation) -> Bool {
        let t = ann.type ?? ""
        return !["Widget", "Link", "Popup"].contains(t)
    }

    static func displayName(_ ann: PDFAnnotation) -> String {
        if RedactionService.isRedaction(ann) { return "Redaction" }
        if ann.userName == "Signature" { return "Signature" }
        switch ann.type ?? "" {
        case "Highlight": return "Highlight"
        case "Underline": return "Underline"
        case "StrikeOut": return "Strikethrough"
        case "Ink": return "Drawing"
        case "FreeText": return "Text"
        case "Text": return "Note"
        case "Square": return "Rectangle"
        case "Circle": return "Oval"
        case "Line": return ann.endLineStyle == .closedArrow ? "Arrow" : "Line"
        case "Stamp": return "Stamp"
        default: return ann.type ?? "Annotation"
        }
    }
}
