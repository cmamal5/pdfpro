import SwiftUI

struct AppCommands: Commands {
    @FocusedObject private var editor: EditorState?
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Window") { openWindow(id: "main") }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("New Blank Document") {
                if let editor, !editor.hasDocument { editor.newBlankDocument() } else { openWindow(id: "main") }
            }
            .keyboardShortcut("n")
            Button("Open…") {
                if let editor { editor.presentOpenPanel() } else { openStandalone() }
            }
            .keyboardShortcut("o")
            Menu("Open Recent") {
                ForEach(RecentFilesStore.shared.urls, id: \.self) { url in
                    Button(url.lastPathComponent) {
                        if let editor, !editor.hasDocument { editor.open(url: url) } else { openWindow(value: url) }
                    }
                }
            }
        }

        CommandGroup(replacing: .saveItem) {
            Button("Save") { editor?.save() }
                .keyboardShortcut("s")
                .disabled(editor?.hasDocument != true)
            Button("Save As…") { editor?.saveAs() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(editor?.hasDocument != true)
            Divider()
            Button("Merge PDFs…") { editor?.showSheet(.merge, requiring: .mergeSplit) }
            Button("Create PDF from Images…") { editor?.createFromImages() }
            Menu("Export") {
                Button("Pages as Images…") { editor?.showSheet(.exportImages, requiring: .export) }
                Button("Text…") { editor?.extractText() }
                Button("Compressed Copy…") { editor?.showSheet(.compress, requiring: .compression) }
            }
            .disabled(editor?.hasDocument != true)
            Button("Protect with Password…") { editor?.showSheet(.protect, requiring: .security) }
                .disabled(editor?.hasDocument != true)
        }

        CommandGroup(replacing: .printItem) {
            Button("Print…") { editor?.print() }
                .keyboardShortcut("p")
                .disabled(editor?.hasDocument != true)
        }

        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { undo() }.keyboardShortcut("z")
            Button("Redo") { redo() }.keyboardShortcut("z", modifiers: [.command, .shift])
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Delete Annotation") { editor?.deleteSelectedAnnotation() }
                .disabled(editor?.selectedAnnotation == nil)
        }

        CommandGroup(after: .sidebar) {
            Button("Zoom In") { editor?.zoomIn() }.keyboardShortcut("+")
            Button("Zoom Out") { editor?.zoomOut() }.keyboardShortcut("-")
            Button("Actual Size") { editor?.actualSize() }.keyboardShortcut("0")
            Button("Zoom to Fit") { editor?.zoomToFit() }.keyboardShortcut("9")
            Divider()
            Button("Show Inspector") { editor?.showInspector.toggle() }.keyboardShortcut("i", modifiers: [.command, .option])
            Button("Find") { editor?.sidebarMode = .search }.keyboardShortcut("f")
        }

        CommandMenu("Tools") {
            ForEach(EditorTool.allCases) { tool in
                Button(tool.title) { editor?.selectTool(tool) }
                    .keyboardShortcut(KeyEquivalent(tool.key), modifiers: [.control, .command])
            }
            Divider()
            Button("Make Searchable (OCR)") { editor?.makeSearchable() }
            Button("Apply Redactions") { editor?.applyRedactions() }
            Button("Flatten Annotations") { editor?.flatten() }
            Button("Add Watermark…") { editor?.showSheet(.watermark, requiring: .watermark) }
            Button("Add Page Numbers…") { editor?.showSheet(.pageNumbers, requiring: .pageNumbers) }
            Divider()
            Button("Manage Signatures…") { editor?.activeSheet = .signatures }
        }

        CommandMenu("Pages") {
            PagesMenuItems(editor: editor)
        }
    }

    /// Text fields keep native undo; otherwise undo is document-level.
    private func undo() {
        if NSApp.keyWindow?.firstResponder is NSTextView {
            NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
        } else {
            editor?.undo()
        }
    }

    private func redo() {
        if NSApp.keyWindow?.firstResponder is NSTextView {
            NSApp.sendAction(Selector(("redo:")), to: nil, from: nil)
        } else {
            editor?.redo()
        }
    }

    private func openStandalone() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { panel.urls.forEach { openWindow(value: $0) } }
    }
}

private struct PagesMenuItems: View {
    let editor: EditorState?

    var body: some View {
        Group {
            Button("Next Page") { if let e = editor { e.goToPage(e.currentPageIndex + 1) } }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            Button("Previous Page") { if let e = editor { e.goToPage(max(0, e.currentPageIndex - 1)) } }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            Divider()
            Button("Rotate Left") { editor?.rotate(by: -90) }.keyboardShortcut("l", modifiers: [.command, .option])
            Button("Rotate Right") { editor?.rotate(by: 90) }.keyboardShortcut("r", modifiers: [.command, .option])
            Divider()
            Button("Insert Blank Page") { editor?.insertBlankPage() }
            Button("Insert Pages from File…") { editor?.insertPagesFromFile() }
            Button("Duplicate Page") { editor?.duplicatePage() }
            Button("Extract Pages…") { editor?.extractPages() }
            Button("Split Document…") { editor?.showSheet(.split, requiring: .mergeSplit) }
            Divider()
            Button("Delete Pages") { editor?.deletePages() }.keyboardShortcut(.delete, modifiers: [.command, .option])
        }
        .disabled(editor?.hasDocument != true)
    }
}
