import Foundation

/// Every capability that is gated behind the Pro subscription.
/// Free users can open, read, search, highlight, add notes, rotate, print and save.
enum ProFeature: String, CaseIterable, Identifiable {
    case drawing
    case shapes
    case textBox
    case signatures
    case redaction
    case pageEditing
    case mergeSplit
    case ocr
    case security
    case compression
    case watermark
    case pageNumbers
    case export
    case imagesToPDF
    case flatten

    var id: String { rawValue }

    var title: String {
        switch self {
        case .drawing: return "Freehand Drawing"
        case .shapes: return "Shapes & Arrows"
        case .textBox: return "Text Boxes"
        case .signatures: return "E-Signatures"
        case .redaction: return "Permanent Redaction"
        case .pageEditing: return "Page Management"
        case .mergeSplit: return "Merge & Split"
        case .ocr: return "OCR (Searchable Scans)"
        case .security: return "Password Protection"
        case .compression: return "Compress PDF"
        case .watermark: return "Watermarks"
        case .pageNumbers: return "Page Numbers & Bates"
        case .export: return "Export to Images & Text"
        case .imagesToPDF: return "Images to PDF"
        case .flatten: return "Flatten Annotations"
        }
    }

    var detail: String {
        switch self {
        case .drawing: return "Sketch and mark up with the pen tool."
        case .shapes: return "Rectangles, ovals, lines and arrows."
        case .textBox: return "Type anywhere on the page."
        case .signatures: return "Draw, save and place your signature."
        case .redaction: return "Black out sensitive content for good."
        case .pageEditing: return "Reorder, delete, insert, duplicate and extract pages."
        case .mergeSplit: return "Combine documents or split them apart."
        case .ocr: return "Turn scanned pages into selectable, searchable text."
        case .security: return "Encrypt with passwords and restrict printing or copying."
        case .compression: return "Shrink file size for email and upload."
        case .watermark: return "Stamp CONFIDENTIAL, DRAFT or any text on every page."
        case .pageNumbers: return "Add page numbers, headers and Bates numbering."
        case .export: return "Save pages as PNG/JPEG or extract all text."
        case .imagesToPDF: return "Build a PDF from photos and scans."
        case .flatten: return "Burn annotations and form fields into the page."
        }
    }

    var symbol: String {
        switch self {
        case .drawing: return "pencil.tip"
        case .shapes: return "square.on.circle"
        case .textBox: return "character.textbox"
        case .signatures: return "signature"
        case .redaction: return "eye.slash"
        case .pageEditing: return "doc.on.doc"
        case .mergeSplit: return "arrow.triangle.merge"
        case .ocr: return "text.viewfinder"
        case .security: return "lock.doc"
        case .compression: return "arrow.down.right.and.arrow.up.left"
        case .watermark: return "seal"
        case .pageNumbers: return "number"
        case .export: return "square.and.arrow.up"
        case .imagesToPDF: return "photo.on.rectangle"
        case .flatten: return "square.stack.3d.down.right"
        }
    }
}
