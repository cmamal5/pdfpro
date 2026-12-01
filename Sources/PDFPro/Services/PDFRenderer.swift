import AppKit
import CoreText
import PDFKit

/// Rebuilds a PDF page-by-page through Core Graphics so content can be drawn on
/// top of each page while keeping the original vector content intact.
enum PDFRenderer {
    enum RenderError: LocalizedError {
        case cannotRead, cannotWrite
        var errorDescription: String? {
            switch self {
            case .cannotRead: return "The document could not be read."
            case .cannotWrite: return "The document could not be written."
            }
        }
    }

    /// Writes `doc` with annotations burned in and returns the data.
    static func flattenedData(_ doc: PDFDocument) throws -> Data {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: tmp) }
        guard doc.write(to: tmp, withOptions: [.burnInAnnotationsOption: true]) else { throw RenderError.cannotWrite }
        return try Data(contentsOf: tmp)
    }

    /// Draws every page of `data` into a new PDF and lets `overlay` draw on top.
    /// The overlay receives the context, the visible page rect (origin 0,0, rotation applied)
    /// and the 0-based page index.
    static func stamp(_ data: Data, overlay: (CGContext, CGRect, Int) -> Void) throws -> Data {
        guard let provider = CGDataProvider(data: data as CFData),
              let source = CGPDFDocument(provider) else { throw RenderError.cannotRead }

        let output = NSMutableData()
        guard let consumer = CGDataConsumer(data: output as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: nil, nil) else { throw RenderError.cannotWrite }

        for pageNumber in 1...max(1, source.numberOfPages) {
            guard let page = source.page(at: pageNumber) else { continue }
            let crop = page.getBoxRect(.cropBox)
            let rotated = page.rotationAngle % 180 != 0
            let size = rotated ? CGSize(width: crop.height, height: crop.width) : crop.size
            var mediaBox = CGRect(origin: .zero, size: size)

            ctx.beginPage(mediaBox: &mediaBox)
            ctx.saveGState()
            ctx.concatenate(page.getDrawingTransform(.cropBox, rect: mediaBox, rotate: 0, preserveAspectRatio: true))
            ctx.drawPDFPage(page)
            ctx.restoreGState()

            ctx.saveGState()
            overlay(ctx, mediaBox, pageNumber - 1)
            ctx.restoreGState()
            ctx.endPage()
        }
        ctx.closePDF()
        return output as Data
    }

    /// Draws a single line of text with Core Text at `point` (baseline-left).
    static func drawText(_ text: String, font: NSFont, color: NSColor, at point: CGPoint, in ctx: CGContext) {
        let attributed = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let line = CTLineCreateWithAttributedString(attributed)
        ctx.textMatrix = .identity
        ctx.textPosition = point
        CTLineDraw(line, ctx)
    }

    static func textWidth(_ text: String, font: NSFont) -> CGFloat {
        let attributed = NSAttributedString(string: text, attributes: [.font: font])
        let line = CTLineCreateWithAttributedString(attributed)
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    /// Renders a page (including annotations, rotation applied) to a bitmap.
    static func image(of page: PDFPage, dpi: CGFloat) -> NSImage {
        let bounds = page.bounds(for: .cropBox)
        let rotated = page.rotation % 180 != 0
        let points = rotated ? CGSize(width: bounds.height, height: bounds.width) : bounds.size
        let scale = dpi / 72
        let pixels = CGSize(width: (points.width * scale).rounded(), height: (points.height * scale).rounded())
        return page.thumbnail(of: pixels, for: .cropBox)
    }

    static func bitmapData(of page: PDFPage, dpi: CGFloat, type: NSBitmapImageRep.FileType, quality: Double = 0.85) -> Data? {
        let image = image(of: page, dpi: dpi)
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        let props: [NSBitmapImageRep.PropertyKey: Any] = type == .jpeg ? [.compressionFactor: quality] : [:]
        return rep.representation(using: type, properties: props)
    }
}
