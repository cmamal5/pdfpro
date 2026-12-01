import AppKit
import SwiftUI

enum EditorTool: String, CaseIterable, Identifiable {
    case select, highlight, underline, strikeOut, note, text, ink, rectangle, oval, line, arrow, redact, signature

    var id: String { rawValue }

    var title: String {
        switch self {
        case .select: return "Select"
        case .highlight: return "Highlight"
        case .underline: return "Underline"
        case .strikeOut: return "Strikethrough"
        case .note: return "Note"
        case .text: return "Text Box"
        case .ink: return "Draw"
        case .rectangle: return "Rectangle"
        case .oval: return "Oval"
        case .line: return "Line"
        case .arrow: return "Arrow"
        case .redact: return "Redact"
        case .signature: return "Signature"
        }
    }

    var symbol: String {
        switch self {
        case .select: return "cursorarrow"
        case .highlight: return "highlighter"
        case .underline: return "underline"
        case .strikeOut: return "strikethrough"
        case .note: return "note.text"
        case .text: return "character.textbox"
        case .ink: return "pencil.tip"
        case .rectangle: return "rectangle"
        case .oval: return "circle"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .redact: return "rectangle.fill"
        case .signature: return "signature"
        }
    }

    /// Bare-key shortcut when the page has focus (also ⌃⌘ + key from the Tools menu).
    var key: Character {
        switch self {
        case .select: return "v"
        case .highlight: return "h"
        case .underline: return "u"
        case .strikeOut: return "k"
        case .note: return "n"
        case .text: return "t"
        case .ink: return "d"
        case .rectangle: return "r"
        case .oval: return "o"
        case .line: return "l"
        case .arrow: return "a"
        case .redact: return "x"
        case .signature: return "g"
        }
    }

    var isTextMarkup: Bool { self == .highlight || self == .underline || self == .strikeOut }
    var isShape: Bool { self == .rectangle || self == .oval || self == .line || self == .arrow || self == .redact }
    var usesStroke: Bool { self == .ink || isShape }

    var proFeature: ProFeature? {
        switch self {
        case .ink: return .drawing
        case .rectangle, .oval, .line, .arrow: return .shapes
        case .text: return .textBox
        case .redact: return .redaction
        case .signature: return .signatures
        default: return nil
        }
    }

    var defaultColor: NSColor {
        switch self {
        case .highlight: return .systemYellow
        case .underline: return .systemBlue
        case .strikeOut: return .systemRed
        case .note: return .systemYellow
        case .text: return .black
        case .ink: return .systemRed
        case .rectangle, .oval, .line, .arrow: return .systemRed
        case .redact: return .black
        case .select, .signature: return .black
        }
    }

    /// Groups used to lay out the toolbar.
    static let groups: [[EditorTool]] = [
        [.select],
        [.highlight, .underline, .strikeOut, .note],
        [.text, .ink, .rectangle, .oval, .line, .arrow],
        [.signature, .redact],
    ]
}

enum SidebarMode: String, CaseIterable, Identifiable {
    case thumbnails, outline, annotations, search
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .thumbnails: return "square.grid.2x2"
        case .outline: return "list.bullet.indent"
        case .annotations: return "bubble.left.and.text.bubble.right"
        case .search: return "magnifyingglass"
        }
    }
    var title: String { rawValue.capitalized }
}
