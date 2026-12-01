import AppKit
import PDFKit
import CoreText
import Vision

// MARK: - Security

struct ProtectionSettings: Equatable {
    var userPassword: String       // required to open (may be empty = no open password)
    var ownerPassword: String      // required to change permissions
    var allowPrinting = true
    var allowCopying = true
    var allowEditing = false

    var writeOptions: [PDFDocumentWriteOption: Any] {
        var options: [PDFDocumentWriteOption: Any] = [:]
        let owner = ownerPassword.isEmpty ? userPassword : ownerPassword
        options[.ownerPasswordOption] = owner
        if !userPassword.isEmpty { options[.userPasswordOption] = userPassword }
        var bits: UInt = 0
        if allowPrinting { bits |= PDFAccessPermissions.allowsHighQualityPrinting.rawValue | PDFAccessPermissions.allowsLowQualityPrinting.rawValue }
        if allowCopying { bits |= PDFAccessPermissions.allowsContentCopying.rawValue | PDFAccessPermissions.allowsContentAccessibility.rawValue }
        if allowEditing {
            bits |= PDFAccessPermissions.allowsDocumentChanges.rawValue
                | PDFAccessPermissions.allowsDocumentAssembly.rawValue
                | PDFAccessPermissions.allowsCommenting.rawValue
                | PDFAccessPermissions.allowsFormFieldEntry.rawValue
        }
        options[.accessPermissionsOption] = NSNumber(value: bits)
        return options
    }
}

// MARK: - Background document jobs

/// Long-running jobs operate on serialized Data so they can run off the main thread
/// without sharing a live PDFDocument with the UI.
enum DocumentJobs {
    enum JobError: LocalizedError {
        case failed(String)
        var errorDescription: String? {
            if case .failed(let s) = self { return s }
            return nil
        }
    }

    private static func writeTemp(_ doc: PDFDocument, options: [PDFDocumentWriteOption: Any]) throws -> Data {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: tmp) }
        guard doc.write(to: tmp, withOptions: options) else { throw JobError.failed("Writing the document failed.") }
        return try Data(contentsOf: tmp)
    }

    /// Adds an invisible, selectable text layer (Vision OCR) to every page that has no text yet.
    static func makeSearchable(_ data: Data, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            guard let doc = PDFDocument(data: data) else { throw JobError.failed("Could not read the document.") }
            let added = try OCRService.addTextLayer(to: doc, progress: progress)
            if added == 0 { throw JobError.failed("Every page already has selectable text — nothing to OCR.") }
            guard let out = doc.dataRepresentation() else { throw JobError.failed("Writing the document failed.") }
            return out
        }.value
    }

    struct CompressionResult: Identifiable {
        let id = UUID()
        let data: Data
        let originalSize: Int
        var newSize: Int { data.count }
        var savedPercent: Int {
            guard originalSize > 0 else { return 0 }
            return max(0, Int((1 - Double(newSize) / Double(originalSize)) * 100))
        }
    }

    enum CompressionLevel: String, CaseIterable, Identifiable {
        case balanced = "Balanced (keep text, optimize images)"
        case strong = "Strong (re-render pages at 110 DPI)"
        var id: String { rawValue }
    }

    static func compress(_ data: Data, level: CompressionLevel) async throws -> CompressionResult {
        try await Task.detached(priority: .userInitiated) {
            guard let doc = PDFDocument(data: data) else { throw JobError.failed("Could not read the document.") }
            let out: Data
            switch level {
            case .balanced:
                out = try writeTemp(doc, options: [.optimizeImagesForScreenOption: true, .saveImagesAsJPEGOption: true])
            case .strong:
                let rebuilt = PDFDocument()
                for i in 0..<doc.pageCount {
                    guard let page = doc.page(at: i) else { continue }
                    let size = page.bounds(for: .cropBox).size
                    let rotated = page.rotation % 180 != 0
                    let box = CGRect(origin: .zero, size: rotated ? CGSize(width: size.height, height: size.width) : size)
                    let image = PDFRenderer.image(of: page, dpi: 110)
                    if let newPage = PDFPage(image: image, options: [.mediaBox: NSValue(rect: box), .compressionQuality: 0.55]) {
                        rebuilt.insert(newPage, at: rebuilt.pageCount)
                    }
                }
                // Re-add a text layer so the compressed file stays searchable.
                _ = try OCRService.addTextLayer(to: rebuilt)
                out = try writeTemp(rebuilt, options: [.saveImagesAsJPEGOption: true])
            }
            return CompressionResult(data: out, originalSize: data.count)
        }.value
    }

    static func flatten(_ data: Data) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            guard let doc = PDFDocument(data: data) else { throw JobError.failed("Could not read the document.") }
            return try writeTemp(doc, options: [.burnInAnnotationsOption: true])
        }.value
    }
}

// MARK: - OCR text extraction (Vision)

enum OCRService {
    struct Line {
        let text: String
        /// Normalized (0...1), bottom-left origin — same orientation as PDF space.
        let box: CGRect
    }

    static func recognizeLines(in image: NSImage, languages: [String] = ["en-US"]) throws -> [Line] {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = languages
        try VNImageRequestHandler(cgImage: cg).perform([request])
        return (request.results ?? []).compactMap { obs in
            obs.topCandidates(1).first.map { Line(text: $0.string, box: obs.boundingBox) }
        }
    }

    static func pageNeedsOCR(_ page: PDFPage) -> Bool {
        (page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).count < 10
    }

    /// OCRs pages without a text layer and replaces them with a copy that has invisible,
    /// selectable text positioned over each recognized line. Returns the number of pages changed.
    @discardableResult
    static func addTextLayer(to doc: PDFDocument, dpi: CGFloat = 200,
                             progress: @escaping (Double) -> Void = { _ in }) throws -> Int {
        let targets = (0..<doc.pageCount).filter { doc.page(at: $0).map(pageNeedsOCR) ?? false }
        guard !targets.isEmpty else { return 0 }

        var linesByPage: [[Line]] = []
        for (n, i) in targets.enumerated() {
            linesByPage.append(try recognizeLines(in: PDFRenderer.image(of: doc.page(at: i)!, dpi: dpi)))
            progress(Double(n + 1) / Double(targets.count) * 0.95)
        }

        let subset = PageOperations.extract(doc, indices: targets)
        let stamped = try PDFRenderer.stamp(try PDFRenderer.flattenedData(subset)) { ctx, rect, index in
            ctx.setTextDrawingMode(.invisible)
            for line in linesByPage[index] {
                let r = CGRect(x: line.box.minX * rect.width, y: line.box.minY * rect.height,
                               width: line.box.width * rect.width, height: line.box.height * rect.height)
                guard r.width > 1, r.height > 1 else { continue }
                let font = NSFont.systemFont(ofSize: r.height * 0.85)
                let natural = PDFRenderer.textWidth(line.text, font: font)
                let attributed = NSAttributedString(string: line.text, attributes: [.font: font])
                let ctLine = CTLineCreateWithAttributedString(attributed)
                ctx.textMatrix = CGAffineTransform(scaleX: r.width / max(natural, 1), y: 1)
                ctx.textPosition = CGPoint(x: r.minX, y: r.minY + r.height * 0.18)
                CTLineDraw(ctLine, ctx)
            }
        }
        guard let ocrDoc = PDFDocument(data: stamped) else { throw PDFRenderer.RenderError.cannotRead }
        for (n, i) in targets.enumerated() {
            guard let page = ocrDoc.page(at: n)?.copy() as? PDFPage else { continue }
            doc.removePage(at: i)
            doc.insert(page, at: i)
        }
        progress(1)
        return targets.count
    }

    /// Recognizes text on a rendered page image. Used for "Extract Text" on scanned docs.
    static func recognizeText(in image: NSImage, languages: [String] = ["en-US"]) throws -> String {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return "" }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = languages
        try VNImageRequestHandler(cgImage: cg).perform([request])
        let observations = request.results ?? []
        // Sort top-to-bottom, then left-to-right.
        let sorted = observations.sorted {
            abs($0.boundingBox.midY - $1.boundingBox.midY) > 0.01
                ? $0.boundingBox.midY > $1.boundingBox.midY
                : $0.boundingBox.minX < $1.boundingBox.minX
        }
        return sorted.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    /// Extracts text from every page, falling back to OCR for pages without a text layer.
    static func extractAllText(_ data: Data, progress: @escaping @Sendable (Double) -> Void) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            guard let doc = PDFDocument(data: data) else { return "" }
            var parts: [String] = []
            for i in 0..<doc.pageCount {
                guard let page = doc.page(at: i) else { continue }
                var text = page.string ?? ""
                if text.trimmingCharacters(in: .whitespacesAndNewlines).count < 10 {
                    text = try recognizeText(in: PDFRenderer.image(of: page, dpi: 200))
                }
                parts.append("— Page \(i + 1) —\n\(text)")
                progress(Double(i + 1) / Double(doc.pageCount))
            }
            return parts.joined(separator: "\n\n")
        }.value
    }
}

// MARK: - Redaction

enum RedactionService {
    static let markerKey = PDFAnnotationKey(rawValue: "/PDFProRedaction")

    static func isRedaction(_ annotation: PDFAnnotation) -> Bool {
        annotation.value(forAnnotationKey: markerKey) != nil
    }

    static func pagesWithRedactions(_ doc: PDFDocument) -> [Int] {
        (0..<doc.pageCount).filter { i in
            doc.page(at: i)?.annotations.contains(where: isRedaction) ?? false
        }
    }

    /// Permanently applies redactions: each affected page is rasterized (with the black boxes
    /// drawn in), which guarantees the underlying text and vector content are destroyed.
    /// Returns the number of pages that were redacted.
    @discardableResult
    static func apply(to doc: PDFDocument, dpi: CGFloat = 220) -> Int {
        let pages = pagesWithRedactions(doc)
        for i in pages {
            guard let page = doc.page(at: i) else { continue }
            // Make sure redaction boxes render as solid black.
            for ann in page.annotations where isRedaction(ann) {
                ann.color = .black
                ann.interiorColor = .black
            }
            let size = page.bounds(for: .cropBox).size
            let rotated = page.rotation % 180 != 0
            let box = CGRect(origin: .zero, size: rotated ? CGSize(width: size.height, height: size.width) : size)
            let image = PDFRenderer.image(of: page, dpi: dpi)
            guard let newPage = PDFPage(image: image, options: [.mediaBox: NSValue(rect: box), .compressionQuality: 0.9]) else { continue }
            doc.removePage(at: i)
            doc.insert(newPage, at: i)
        }
        return pages.count
    }
}
