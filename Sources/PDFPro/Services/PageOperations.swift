import AppKit
import PDFKit

/// Pure page-level operations on a PDFDocument.
enum PageOperations {
    static func rotate(_ doc: PDFDocument, indices: [Int], by degrees: Int) {
        for i in indices {
            guard let page = doc.page(at: i) else { continue }
            page.rotation = ((page.rotation + degrees) % 360 + 360) % 360
        }
    }

    static func delete(_ doc: PDFDocument, indices: [Int]) {
        for i in indices.sorted(by: >) where i < doc.pageCount && doc.pageCount > 1 {
            doc.removePage(at: i)
        }
    }

    static func duplicate(_ doc: PDFDocument, index: Int) {
        guard let page = doc.page(at: index), let copy = page.copy() as? PDFPage else { return }
        doc.insert(copy, at: index + 1)
    }

    static func insertBlank(_ doc: PDFDocument, at index: Int) {
        let reference = doc.page(at: max(0, min(index - 1, doc.pageCount - 1)))
        let size = reference?.bounds(for: .mediaBox).size ?? CGSize(width: 612, height: 792)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        image.unlockFocus()
        if let page = PDFPage(image: image) {
            doc.insert(page, at: min(index, doc.pageCount))
        }
    }

    /// Moves pages in `source` so they land before `destination` (List.onMove semantics).
    static func move(_ doc: PDFDocument, from source: IndexSet, to destination: Int) {
        var pages = (0..<doc.pageCount).compactMap { doc.page(at: $0) }
        let moving = source.map { pages[$0] }
        let insertAt = destination - source.filter { $0 < destination }.count
        for i in source.sorted(by: >) { pages.remove(at: i) }
        pages.insert(contentsOf: moving, at: insertAt)
        for i in (0..<doc.pageCount).reversed() { doc.removePage(at: i) }
        for (i, page) in pages.enumerated() { doc.insert(page, at: i) }
    }

    static func insertDocument(_ source: PDFDocument, into doc: PDFDocument, at index: Int) {
        var at = min(index, doc.pageCount)
        for i in 0..<source.pageCount {
            guard let page = source.page(at: i)?.copy() as? PDFPage else { continue }
            doc.insert(page, at: at)
            at += 1
        }
    }

    static func extract(_ doc: PDFDocument, indices: [Int]) -> PDFDocument {
        let out = PDFDocument()
        for i in indices.sorted() {
            guard let page = doc.page(at: i)?.copy() as? PDFPage else { continue }
            out.insert(page, at: out.pageCount)
        }
        return out
    }

    static func merge(_ urls: [URL]) throws -> PDFDocument {
        let out = PDFDocument()
        for url in urls {
            guard let doc = PDFDocument(url: url) else {
                throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: url.path])
            }
            if doc.isLocked {
                throw CocoaError(.fileReadNoPermission, userInfo: [
                    NSLocalizedDescriptionKey: "\(url.lastPathComponent) is password protected. Unlock it first.",
                ])
            }
            insertDocument(doc, into: out, at: out.pageCount)
        }
        return out
    }

    static func imagesToPDF(_ urls: [URL]) -> PDFDocument {
        let out = PDFDocument()
        for url in urls {
            guard let image = NSImage(contentsOf: url), let page = PDFPage(image: image) else { continue }
            out.insert(page, at: out.pageCount)
        }
        return out
    }

    // MARK: - Ranges

    /// Parses "1-3, 5, 8-" (1-based, inclusive) into 0-based index ranges.
    static func parseRanges(_ text: String, pageCount: Int) -> [ClosedRange<Int>]? {
        var result: [ClosedRange<Int>] = []
        for part in text.split(separator: ",") {
            let token = part.trimmingCharacters(in: .whitespaces)
            if token.isEmpty { continue }
            let bounds = token.split(separator: "-", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            let lower: Int
            let upper: Int
            if bounds.count == 1, let n = Int(bounds[0]) {
                lower = n; upper = n
            } else if bounds.count == 2 {
                guard let l = bounds[0].isEmpty ? 1 : Int(bounds[0]),
                      let u = bounds[1].isEmpty ? pageCount : Int(bounds[1]) else { return nil }
                lower = l; upper = u
            } else {
                return nil
            }
            guard lower >= 1, upper <= pageCount, lower <= upper else { return nil }
            result.append((lower - 1)...(upper - 1))
        }
        return result.isEmpty ? nil : result
    }

    enum SplitMode {
        case everyNPages(Int)
        case ranges([ClosedRange<Int>])
    }

    static func split(_ doc: PDFDocument, mode: SplitMode) -> [PDFDocument] {
        let groups: [[Int]]
        switch mode {
        case .everyNPages(let n):
            let n = max(1, n)
            groups = stride(from: 0, to: doc.pageCount, by: n).map { Array($0..<min($0 + n, doc.pageCount)) }
        case .ranges(let ranges):
            groups = ranges.map { Array($0) }
        }
        return groups.map { extract(doc, indices: $0) }
    }
}
