import PDFKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    let initialURL: URL?

    @StateObject private var editor = EditorState()
    @EnvironmentObject private var license: LicenseManager
    @ObservedObject private var router = FileOpenRouter.shared
    @Environment(\.openWindow) private var openWindow
    @State private var columnVisibility = NavigationSplitViewVisibility.all
    @State private var isDropTargeted = false

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarView(editor: editor)
                .navigationSplitViewColumnWidth(min: 180, ideal: 210, max: 320)
        } detail: {
            ZStack {
                if editor.hasDocument {
                    PDFKitView(editor: editor)
                        .inspector(isPresented: $editor.showInspector) {
                            InspectorView(editor: editor)
                                .inspectorColumnWidth(min: 230, ideal: 260, max: 340)
                        }
                } else {
                    WelcomeView(editor: editor)
                }
                if let busy = editor.busy { BusyOverlay(state: busy) }
            }
            .overlay {
                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                        .padding(8)
                        .allowsHitTesting(false)
                }
            }
        }
        .navigationTitle(editor.title)
        .navigationSubtitle(subtitle)
        .toolbar { EditorToolbar(editor: editor) }
        .searchable(text: $editor.searchText, placement: .toolbar, prompt: "Search document")
        .onSubmit(of: .search) { editor.performSearch() }
        .onChange(of: editor.searchText) { _, newValue in if newValue.isEmpty { editor.performSearch() } }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
        .sheet(item: $editor.activeSheet) { sheet in
            SheetHost(sheet: sheet, editor: editor)
                .environmentObject(license)
        }
        .alert(item: $editor.alert) { item in
            Alert(title: Text(item.title), message: Text(item.message))
        }
        .focusedSceneObject(editor)
        .onAppear {
            editor.openInNewWindow = { url in openWindow(value: url) }
            if let initialURL, editor.document == nil { editor.open(url: initialURL) }
            consumePendingFiles()
        }
        .onReceive(router.$pending) { urls in if !urls.isEmpty { consumePendingFiles() } }
        // SwiftUI delivers Finder "Open With" / Dock drops here. Existing windows claim the
        // event so SwiftUI doesn't spawn an extra empty window.
        .onOpenURL { url in
            guard url.isFileURL else { return }
            if editor.document == nil { editor.open(url: url) } else { openWindow(value: url) }
        }
        .background(WindowCloseGuard(editor: editor))
    }

    private var subtitle: String {
        guard editor.hasDocument else { return "" }
        var parts = ["Page \(editor.currentPageIndex + 1) of \(editor.pageCount)"]
        if editor.isDirty { parts.append("Edited") }
        if editor.protection != nil { parts.append("🔒") }
        return parts.joined(separator: " — ")
    }

    private func consumePendingFiles() {
        let urls = router.take()
        for (i, url) in urls.enumerated() {
            if i == 0 && editor.document == nil { editor.open(url: url) } else { openWindow(value: url) }
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in
                    let ext = url.pathExtension.lowercased()
                    if ext == "pdf" {
                        if editor.document == nil { editor.open(url: url) } else { openWindow(value: url) }
                    } else if UTType(filenameExtension: ext)?.conforms(to: .image) == true, editor.requirePro(.imagesToPDF) {
                        let doc = PageOperations.imagesToPDF([url])
                        if editor.document == nil { editor.load(doc, url: nil) }
                    }
                }
            }
        }
        return true
    }
}

struct BusyOverlay: View {
    let state: BusyState
    var body: some View {
        ZStack {
            Color.black.opacity(0.2).ignoresSafeArea()
            VStack(spacing: 12) {
                if let progress = state.progress {
                    ProgressView(value: progress).frame(width: 220)
                } else {
                    ProgressView().controlSize(.large)
                }
                Text(state.message).font(.headline)
            }
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

/// Prompts to save unsaved changes when a window is closed.
struct WindowCloseGuard: NSViewRepresentable {
    let editor: EditorState

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            context.coordinator.attach(to: window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(editor: editor) }

    @MainActor
    final class Coordinator: NSObject, NSWindowDelegate {
        let editor: EditorState
        weak var original: NSWindowDelegate?
        init(editor: EditorState) { self.editor = editor }

        func attach(to window: NSWindow) {
            original = window.delegate
            window.delegate = self
        }

        func windowShouldClose(_ sender: NSWindow) -> Bool {
            guard editor.confirmDiscardOrSave() else { return false }
            return original?.windowShouldClose?(sender) ?? true
        }

        // Forward everything else SwiftUI relies on.
        override func responds(to aSelector: Selector!) -> Bool {
            super.responds(to: aSelector) || (original?.responds(to: aSelector) ?? false)
        }

        override func forwardingTarget(for aSelector: Selector!) -> Any? {
            if original?.responds(to: aSelector) == true { return original }
            return super.forwardingTarget(for: aSelector)
        }
    }
}

