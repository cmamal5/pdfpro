import PDFKit
import SwiftUI

/// Bridges the AppKit PDFView into SwiftUI.
struct PDFKitView: NSViewRepresentable {
    @ObservedObject var editor: EditorState

    func makeCoordinator() -> Coordinator { Coordinator(editor: editor) }

    func makeNSView(context: Context) -> AnnotatingPDFView {
        let view = AnnotatingPDFView()
        view.editor = editor
        view.autoScales = true
        view.displayMode = editor.displayMode
        view.displaysPageBreaks = true
        view.pageShadowsEnabled = true
        view.backgroundColor = NSColor.underPageBackgroundColor
        view.document = editor.document
        editor.pdfView = view

        let nc = NotificationCenter.default
        nc.addObserver(context.coordinator, selector: #selector(Coordinator.pageChanged(_:)),
                       name: .PDFViewPageChanged, object: view)
        nc.addObserver(context.coordinator, selector: #selector(Coordinator.scaleChanged(_:)),
                       name: .PDFViewScaleChanged, object: view)
        nc.addObserver(context.coordinator, selector: #selector(Coordinator.annotationHit(_:)),
                       name: .PDFViewAnnotationHit, object: view)
        return view
    }

    func updateNSView(_ view: AnnotatingPDFView, context: Context) {
        if view.document !== editor.document {
            view.document = editor.document
        }
        if view.displayMode != editor.displayMode {
            view.displayMode = editor.displayMode
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        let editor: EditorState
        init(editor: EditorState) { self.editor = editor }

        @objc func pageChanged(_ note: Notification) {
            guard let view = note.object as? PDFView, let page = view.currentPage,
                  let index = view.document?.index(for: page) else { return }
            if editor.currentPageIndex != index { editor.currentPageIndex = index }
        }

        @objc func scaleChanged(_ note: Notification) {
            guard let view = note.object as? PDFView else { return }
            editor.zoomPercent = Int((view.scaleFactor * 100).rounded())
        }

        @objc func annotationHit(_ note: Notification) {
            guard let ann = note.userInfo?["PDFAnnotationHit"] as? PDFAnnotation,
                  AnnotationFactory.isUserEditable(ann) else { return }
            editor.selectedAnnotation = ann
        }
    }
}
