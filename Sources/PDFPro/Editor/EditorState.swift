import AppKit
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

enum ActiveSheet: Identifiable {
    case paywall(ProFeature)
    case signatures
    case unlock
    case protect
    case watermark
    case pageNumbers
    case split
    case merge
    case compress
    case exportImages
    case extractText(String)

    var id: String {
        switch self {
        case .paywall(let f): return "paywall-\(f.rawValue)"
        case .signatures: return "signatures"
        case .unlock: return "unlock"
        case .protect: return "protect"
        case .watermark: return "watermark"
        case .pageNumbers: return "pageNumbers"
        case .split: return "split"
        case .merge: return "merge"
        case .compress: return "compress"
        case .exportImages: return "exportImages"
        case .extractText: return "extractText"
        }
    }
}

struct AlertItem: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

struct BusyState: Equatable {
    var message: String
    var progress: Double?
}

/// Per-window editor model. Owns the PDFDocument, current tool, undo history and
/// every document-level command.
@MainActor
final class EditorState: ObservableObject {
    // Document
    @Published private(set) var document: PDFDocument?
    @Published private(set) var fileURL: URL?
    @Published private(set) var isDirty = false
    /// Bumped whenever page content/order changes so thumbnails refresh.
    @Published private(set) var revision = 0
    @Published var protection: ProtectionSettings?

    // Tools
    @Published private(set) var tool: EditorTool = .select
    @Published var toolColors: [EditorTool: NSColor] = [:]
    @Published var lineWidth: Double = 2
    @Published var fontSize: Double = 16
    @Published var fillShapes = false
    @Published var pendingSignature: Signature?
    @Published var signatureHeight: Double = 44
    @Published var stickyTool = false

    // Selection & navigation
    @Published var selectedAnnotation: PDFAnnotation?
    @Published var inspectorFocusRequested = false
    @Published var currentPageIndex = 0
    @Published var selectedPages: Set<Int> = []

    // View
    @Published var sidebarMode: SidebarMode = .thumbnails
    @Published var showInspector = true
    @Published var displayMode: PDFDisplayMode = .singlePageContinuous
    @Published var zoomPercent: Int = 100

    // Search
    @Published var searchText = ""
    @Published private(set) var searchResults: [PDFSelection] = []

    // Presentation
    @Published var activeSheet: ActiveSheet?
    @Published var alert: AlertItem?
    @Published var busy: BusyState?

    weak var pdfView: AnnotatingPDFView?
    var openInNewWindow: ((URL) -> Void)?

    let license = LicenseManager.shared
    /// All live editors, so the app can check for unsaved work on quit.
    static let all = NSHashTable<EditorState>.weakObjects()
    private var lockedDocument: PDFDocument?
    private var lockedURL: URL?

    private struct Snapshot { let data: Data; let page: Int }
    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []
    private let maxUndo = 40

    init() { Self.all.add(self) }

    /// Asks to save if dirty. Returns false if the user cancelled.
    func confirmDiscardOrSave() -> Bool {
        guard isDirty, hasDocument else { return true }
        pdfView?.window?.makeKeyAndOrderFront(nil)
        let alert = NSAlert()
        alert.messageText = "Save changes to “\(title)”?"
        alert.informativeText = "Your changes will be lost if you don't save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Don't Save")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            save()
            return !isDirty
        case .alertThirdButtonReturn:
            isDirty = false
            return true
        default:
            return false
        }
    }

    var hasDocument: Bool { document != nil }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var pageCount: Int { document?.pageCount ?? 0 }

    var title: String {
        fileURL?.deletingPathExtension().lastPathComponent ?? (document == nil ? AppConfig.appName : "Untitled")
    }

    // MARK: - Entitlements

    /// Returns true if allowed; otherwise presents the paywall.
    @discardableResult
    func requirePro(_ feature: ProFeature) -> Bool {
        if license.isPro { return true }
        activeSheet = .paywall(feature)
        return false
    }

    // MARK: - Tools

    var currentColor: NSColor {
        get { toolColors[tool] ?? tool.defaultColor }
        set { toolColors[tool] = newValue; applyColorToSelection(newValue) }
    }

    var currentStyle: AnnotationFactory.Style {
        .init(color: currentColor, lineWidth: lineWidth, fontSize: fontSize, fill: fillShapes)
    }

    func selectTool(_ newTool: EditorTool) {
        if let feature = newTool.proFeature, !requirePro(feature) { return }
        if newTool == .signature && pendingSignature == nil {
            activeSheet = .signatures
        }
        if newTool != .select { selectedAnnotation = nil }
        tool = newTool
    }

    /// Single-placement tools return to Select unless "sticky" is on.
    func setToolAfterPlacement() {
        if !stickyTool { tool = .select }
    }

    // MARK: - Opening

    func presentOpenPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for (i, url) in panel.urls.enumerated() {
            if i == 0 && document == nil { open(url: url) } else { openInNewWindow?(url) }
        }
    }

    func open(url: URL) {
        guard let doc = PDFDocument(url: url) else {
            alert = AlertItem(title: "Can't Open File", message: "\(url.lastPathComponent) isn't a valid PDF.")
            return
        }
        if doc.isLocked {
            lockedDocument = doc
            lockedURL = url
            activeSheet = .unlock
            return
        }
        load(doc, url: url)
    }

    func unlock(password: String) -> Bool {
        guard let doc = lockedDocument, doc.unlock(withPassword: password) else { return false }
        // Re-apply the same protection when saving unless the user removes it.
        protection = ProtectionSettings(userPassword: password, ownerPassword: password)
        load(doc, url: lockedURL)
        lockedDocument = nil
        lockedURL = nil
        return true
    }

    func load(_ doc: PDFDocument, url: URL?) {
        document = doc
        fileURL = url
        isDirty = url == nil
        undoStack.removeAll()
        redoStack.removeAll()
        selectedAnnotation = nil
        selectedPages = []
        currentPageIndex = 0
        searchResults = []
        revision += 1
        if let url { RecentFilesStore.shared.add(url) }
    }

    func close() {
        document = nil
        fileURL = nil
        isDirty = false
        protection = nil
        revision += 1
    }

    // MARK: - Saving

    func save() {
        if let url = fileURL { _ = write(to: url) } else { saveAs() }
    }

    func saveAs() {
        guard document != nil else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = (fileURL?.deletingPathExtension().lastPathComponent ?? "Untitled") + ".pdf"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if write(to: url) {
            fileURL = url
            RecentFilesStore.shared.add(url)
        }
    }

    @discardableResult
    func write(to url: URL) -> Bool {
        guard let document else { return false }
        let options = protection?.writeOptions ?? [:]
        // Write to a temp file first: PDFKit may still be reading lazily from the original.
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        guard document.write(to: tmp, withOptions: options) else {
            alert = AlertItem(title: "Save Failed", message: "The document could not be written.")
            return false
        }
        do {
            if FileManager.default.fileExists(atPath: url.path) {
                _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
            } else {
                try FileManager.default.moveItem(at: tmp, to: url)
            }
            isDirty = false
            return true
        } catch {
            alert = AlertItem(title: "Save Failed", message: error.localizedDescription)
            return false
        }
    }

    /// Asks where to save a derived document (extract, split result, etc.).
    func exportPDF(data: Data, suggestedName: String, openAfter: Bool = true) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = suggestedName
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try data.write(to: url, options: .atomic)
            if openAfter { openInNewWindow?(url) }
        } catch {
            alert = AlertItem(title: "Export Failed", message: error.localizedDescription)
        }
    }

    func print() {
        guard let document, let window = pdfView?.window else { return }
        let info = NSPrintInfo.shared
        guard let op = document.printOperation(for: info, scalingMode: .pageScaleToFit, autoRotate: true) else { return }
        op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    // MARK: - Undo (document snapshots)

    func checkpoint() {
        guard let data = document?.dataRepresentation() else { return }
        undoStack.append(Snapshot(data: data, page: currentPageIndex))
        if undoStack.count > maxUndo { undoStack.removeFirst() }
        redoStack.removeAll()
        objectWillChange.send()
    }

    func discardLastCheckpoint() {
        _ = undoStack.popLast()
    }

    func undo() {
        guard let snapshot = undoStack.popLast(), let current = document?.dataRepresentation() else { return }
        redoStack.append(Snapshot(data: current, page: currentPageIndex))
        restore(snapshot)
    }

    func redo() {
        guard let snapshot = redoStack.popLast(), let current = document?.dataRepresentation() else { return }
        undoStack.append(Snapshot(data: current, page: currentPageIndex))
        restore(snapshot)
    }

    private func restore(_ snapshot: Snapshot) {
        replaceDocument(data: snapshot.data, keepPage: snapshot.page)
    }

    /// Swaps in new document data (after undo or a background job), keeping the window's file.
    private func replaceDocument(data: Data, keepPage: Int) {
        guard let doc = PDFDocument(data: data) else { return }
        if doc.isLocked, let pw = protection?.userPassword ?? protection?.ownerPassword { doc.unlock(withPassword: pw) }
        selectedAnnotation = nil
        document = doc
        isDirty = true
        revision += 1
        DispatchQueue.main.async { [weak self] in self?.goToPage(min(keepPage, doc.pageCount - 1)) }
    }

    /// Checkpoints, then swaps in the result of a document transform.
    private func applyTransformedData(_ data: Data) {
        checkpoint()
        replaceDocument(data: data, keepPage: currentPageIndex)
    }

    // MARK: - Change tracking

    func markDirty(thumbnails: Bool = true) {
        isDirty = true
        if thumbnails { revision += 1 }
    }

    func didAdd(_ annotation: PDFAnnotation) {
        if tool == .select || annotation.type == "FreeText" || annotation.type == "Text" {
            selectedAnnotation = annotation
        }
        markDirty()
    }

    // MARK: - Annotations

    func deleteSelectedAnnotation() {
        guard let ann = selectedAnnotation, let page = ann.page else { return }
        checkpoint()
        page.removeAnnotation(ann)
        selectedAnnotation = nil
        markDirty()
    }

    func delete(_ ann: PDFAnnotation) {
        guard let page = ann.page else { return }
        checkpoint()
        page.removeAnnotation(ann)
        if selectedAnnotation === ann { selectedAnnotation = nil }
        markDirty()
    }

    func applyColorToSelection(_ color: NSColor) {
        guard let ann = selectedAnnotation else { return }
        switch ann.type ?? "" {
        case "FreeText": ann.fontColor = color
        case "Highlight": ann.color = color.withAlphaComponent(0.45)
        default: ann.color = color
        }
        refresh(ann)
    }

    func refresh(_ ann: PDFAnnotation) {
        if let page = ann.page { pdfView?.annotationsChanged(on: page) }
        markDirty(thumbnails: false)
        objectWillChange.send()
    }

    func reveal(_ ann: PDFAnnotation) {
        guard let page = ann.page else { return }
        pdfView?.go(to: ann.bounds, on: page)
        selectedAnnotation = ann
    }

    var allAnnotations: [(page: Int, annotation: PDFAnnotation)] {
        guard let document else { return [] }
        return (0..<document.pageCount).flatMap { i in
            (document.page(at: i)?.annotations ?? [])
                .filter(AnnotationFactory.isUserEditable)
                .map { (page: i, annotation: $0) }
        }
    }

    // MARK: - Navigation & view

    func goToPage(_ index: Int) {
        guard let document, let page = document.page(at: index) else { return }
        pdfView?.go(to: page)
        currentPageIndex = index
    }

    func zoomIn() { pdfView?.zoomIn(nil) }
    func zoomOut() { pdfView?.zoomOut(nil) }
    func zoomToFit() { pdfView?.autoScales = true }
    func actualSize() { pdfView?.scaleFactor = 1 }

    // MARK: - Search

    func performSearch() {
        guard let document, !searchText.isEmpty else {
            searchResults = []
            pdfView?.highlightedSelections = nil
            return
        }
        let results = document.findString(searchText, withOptions: [.caseInsensitive, .diacriticInsensitive])
        results.forEach { $0.color = .systemYellow }
        searchResults = results
        pdfView?.highlightedSelections = results
        if !results.isEmpty { sidebarMode = .search }
    }

    func reveal(_ selection: PDFSelection) {
        pdfView?.setCurrentSelection(selection, animate: true)
        pdfView?.scrollSelectionToVisible(nil)
    }

    // MARK: - Pages

    /// Pages targeted by a page command: the sidebar selection, else the current page.
    var targetPages: [Int] {
        selectedPages.isEmpty ? [currentPageIndex] : selectedPages.sorted()
    }

    func rotate(by degrees: Int) {
        guard let document else { return }
        checkpoint()
        PageOperations.rotate(document, indices: targetPages, by: degrees)
        markDirty()
        pdfView?.layoutDocumentView()
    }

    private func editPages(_ body: (PDFDocument) -> Void) {
        guard let document, requirePro(.pageEditing) else { return }
        checkpoint()
        body(document)
        selectedPages = []
        markDirty()
        pdfView?.layoutDocumentView()
    }

    func deletePages() {
        guard pageCount > targetPages.count else {
            alert = AlertItem(title: "Can't Delete", message: "A document must keep at least one page.")
            return
        }
        let pages = targetPages
        editPages { PageOperations.delete($0, indices: pages) }
        currentPageIndex = min(currentPageIndex, pageCount - 1)
    }

    func duplicatePage() {
        let index = currentPageIndex
        editPages { PageOperations.duplicate($0, index: index) }
    }

    func insertBlankPage() {
        let index = currentPageIndex + 1
        editPages { PageOperations.insertBlank($0, at: index) }
        goToPage(index)
    }

    func movePages(from source: IndexSet, to destination: Int) {
        editPages { PageOperations.move($0, from: source, to: destination) }
    }

    func insertPagesFromFile() {
        guard requirePro(.pageEditing) else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf, .image]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        let index = currentPageIndex + 1
        editPages { doc in
            var at = index
            for url in panel.urls {
                let source: PDFDocument?
                if UTType(filenameExtension: url.pathExtension)?.conforms(to: .pdf) == true {
                    source = PDFDocument(url: url)
                } else {
                    source = PageOperations.imagesToPDF([url])
                }
                guard let source, !source.isLocked else { continue }
                PageOperations.insertDocument(source, into: doc, at: at)
                at += source.pageCount
            }
        }
    }

    func extractPages() {
        guard let document, requirePro(.pageEditing) else { return }
        let pages = targetPages
        let out = PageOperations.extract(document, indices: pages)
        guard let data = out.dataRepresentation() else { return }
        let range = pages.count == 1 ? "page \(pages[0] + 1)" : "pages \(pages.first! + 1)-\(pages.last! + 1)"
        exportPDF(data: data, suggestedName: "\(title) (\(range)).pdf")
    }

    // MARK: - Premium document tools

    func showSheet(_ sheet: ActiveSheet, requiring feature: ProFeature) {
        guard document != nil || feature == .mergeSplit || feature == .imagesToPDF else { return }
        if requirePro(feature) { activeSheet = sheet }
    }

    func runJob(_ message: String, _ job: @escaping () async throws -> Data) {
        busy = BusyState(message: message)
        Task {
            defer { busy = nil }
            do {
                let data = try await job()
                applyTransformedData(data)
            } catch {
                alert = AlertItem(title: "Operation Failed", message: error.localizedDescription)
            }
        }
    }

    func makeSearchable() {
        guard let data = document?.dataRepresentation(), requirePro(.ocr) else { return }
        busy = BusyState(message: "Recognizing text (OCR)…", progress: 0)
        Task {
            do {
                let out = try await DocumentJobs.makeSearchable(data) { p in
                    Task { @MainActor in self.busy?.progress = p }
                }
                busy = nil
                applyTransformedData(out)
            } catch {
                busy = nil
                alert = AlertItem(title: "OCR", message: error.localizedDescription)
            }
        }
    }

    func extractText() {
        guard let data = document?.dataRepresentation(), requirePro(.export) else { return }
        busy = BusyState(message: "Extracting text…", progress: 0)
        Task {
            do {
                let text = try await OCRService.extractAllText(data) { p in
                    Task { @MainActor in self.busy?.progress = p }
                }
                busy = nil
                activeSheet = .extractText(text)
            } catch {
                busy = nil
                alert = AlertItem(title: "Extraction Failed", message: error.localizedDescription)
            }
        }
    }

    func flatten() {
        guard let data = document?.dataRepresentation(), requirePro(.flatten) else { return }
        runJob("Flattening…") { try await DocumentJobs.flatten(data) }
    }

    func applyWatermark(_ settings: WatermarkSettings) {
        guard let document, requirePro(.watermark) else { return }
        do { applyTransformedData(try StampService.watermark(document, settings: settings)) } catch {
            alert = AlertItem(title: "Watermark Failed", message: error.localizedDescription)
        }
    }

    func applyPageNumbers(_ settings: PageNumberSettings) {
        guard let document, requirePro(.pageNumbers) else { return }
        do { applyTransformedData(try StampService.pageNumbers(document, settings: settings)) } catch {
            alert = AlertItem(title: "Page Numbers Failed", message: error.localizedDescription)
        }
    }

    func applyRedactions() {
        guard let document, requirePro(.redaction) else { return }
        let pages = RedactionService.pagesWithRedactions(document)
        guard !pages.isEmpty else {
            alert = AlertItem(title: "No Redactions", message: "Mark areas with the Redact tool (X) first.")
            return
        }
        let confirm = NSAlert()
        confirm.messageText = "Apply \(pages.count == 1 ? "redaction" : "redactions") permanently?"
        confirm.informativeText = "Content under the black boxes on \(pages.count) page\(pages.count == 1 ? "" : "s") will be destroyed. Affected pages are converted to images; run OCR afterwards to make them searchable again."
        confirm.addButton(withTitle: "Apply Redactions")
        confirm.addButton(withTitle: "Cancel")
        guard confirm.runModal() == .alertFirstButtonReturn else { return }
        checkpoint()
        RedactionService.apply(to: document)
        selectedAnnotation = nil
        markDirty()
        pdfView?.layoutDocumentView()
    }

    func applyProtection(_ settings: ProtectionSettings?) {
        protection = settings
        isDirty = true
        save()
    }

    func exportImages(dpi: Double, format: NSBitmapImageRep.FileType) {
        guard let document else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export Here"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let ext = format == .png ? "png" : "jpg"
        let base = title
        busy = BusyState(message: "Exporting pages…", progress: 0)
        Task {
            let count = document.pageCount
            for i in 0..<count {
                guard let page = document.page(at: i),
                      let data = PDFRenderer.bitmapData(of: page, dpi: dpi, type: format) else { continue }
                try? data.write(to: folder.appendingPathComponent("\(base)-\(i + 1).\(ext)"))
                busy?.progress = Double(i + 1) / Double(count)
                await Task.yield()
            }
            busy = nil
            NSWorkspace.shared.activateFileViewerSelecting([folder])
        }
    }

    func split(mode: PageOperations.SplitMode) {
        guard let document, requirePro(.mergeSplit) else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Save Parts Here"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let parts = PageOperations.split(document, mode: mode)
        for (i, part) in parts.enumerated() {
            part.write(to: folder.appendingPathComponent("\(title) - part \(i + 1).pdf"))
        }
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    func merge(_ urls: [URL]) {
        guard requirePro(.mergeSplit) else { return }
        do {
            let merged = try PageOperations.merge(urls)
            guard let data = merged.dataRepresentation() else { return }
            exportPDF(data: data, suggestedName: "Merged.pdf")
        } catch {
            alert = AlertItem(title: "Merge Failed", message: error.localizedDescription)
        }
    }

    func createFromImages() {
        guard requirePro(.imagesToPDF) else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        let doc = PageOperations.imagesToPDF(urls)
        guard doc.pageCount > 0, let data = doc.dataRepresentation() else { return }
        exportPDF(data: data, suggestedName: "Images.pdf")
    }

    func newBlankDocument() {
        let doc = PDFDocument()
        PageOperations.insertBlank(doc, at: 0)
        load(doc, url: nil)
    }
}
