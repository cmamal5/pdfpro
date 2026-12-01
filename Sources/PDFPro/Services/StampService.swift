import AppKit
import PDFKit

struct WatermarkSettings {
    var text = "CONFIDENTIAL"
    var fontSize: Double = 64
    var color: NSColor = .systemRed
    var opacity: Double = 0.18
    var angle: Double = 45
    var pageRange = ""   // empty = all pages
}

struct PageNumberSettings {
    enum Position: String, CaseIterable, Identifiable {
        case bottomCenter = "Bottom Center"
        case bottomRight = "Bottom Right"
        case bottomLeft = "Bottom Left"
        case topCenter = "Top Center"
        case topRight = "Top Right"
        case topLeft = "Top Left"
        var id: String { rawValue }
    }

    enum Style: String, CaseIterable, Identifiable {
        case plain = "1"
        case pageOfTotal = "Page 1 of N"
        case bates = "Bates (PREFIX000001)"
        var id: String { rawValue }
    }

    var position: Position = .bottomCenter
    var style: Style = .plain
    var startAt = 1
    var batesPrefix = "DOC"
    var batesDigits = 6
    var fontSize: Double = 10
    var margin: Double = 28
    var skipFirstPage = false

    func label(forPageIndex i: Int, total: Int) -> String {
        let n = startAt + i
        switch style {
        case .plain: return "\(n)"
        case .pageOfTotal: return "Page \(n) of \(total + startAt - 1)"
        case .bates: return batesPrefix + String(format: "%0\(batesDigits)d", n)
        }
    }
}

/// Burns watermarks and page numbers into the document (annotations are flattened first).
enum StampService {
    static func watermark(_ doc: PDFDocument, settings: WatermarkSettings) throws -> Data {
        let pages = settings.pageRange.isEmpty ? nil :
            PageOperations.parseRanges(settings.pageRange, pageCount: doc.pageCount).map { Set($0.flatMap { $0 }) }
        let font = NSFont.boldSystemFont(ofSize: settings.fontSize)
        let color = settings.color.withAlphaComponent(settings.opacity)
        let width = PDFRenderer.textWidth(settings.text, font: font)

        return try PDFRenderer.stamp(try PDFRenderer.flattenedData(doc)) { ctx, rect, index in
            if let pages, !pages.contains(index) { return }
            ctx.translateBy(x: rect.midX, y: rect.midY)
            ctx.rotate(by: settings.angle * .pi / 180)
            PDFRenderer.drawText(
                settings.text, font: font, color: color,
                at: CGPoint(x: -width / 2, y: -settings.fontSize / 3), in: ctx
            )
        }
    }

    static func pageNumbers(_ doc: PDFDocument, settings: PageNumberSettings) throws -> Data {
        let font = NSFont.monospacedDigitSystemFont(ofSize: settings.fontSize, weight: .regular)
        let total = doc.pageCount
        return try PDFRenderer.stamp(try PDFRenderer.flattenedData(doc)) { ctx, rect, index in
            if settings.skipFirstPage && index == 0 { return }
            let label = settings.label(forPageIndex: index, total: total)
            let w = PDFRenderer.textWidth(label, font: font)
            let m = settings.margin
            let x: CGFloat
            switch settings.position {
            case .bottomLeft, .topLeft: x = m
            case .bottomCenter, .topCenter: x = rect.midX - w / 2
            case .bottomRight, .topRight: x = rect.maxX - m - w
            }
            let y: CGFloat
            switch settings.position {
            case .bottomLeft, .bottomCenter, .bottomRight: y = m
            case .topLeft, .topCenter, .topRight: y = rect.maxY - m - settings.fontSize
            }
            PDFRenderer.drawText(label, font: font, color: .black, at: CGPoint(x: x, y: y), in: ctx)
        }
    }
}
