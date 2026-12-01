import PDFKit
import SwiftUI

struct EditorToolbar: ToolbarContent {
    @ObservedObject var editor: EditorState
    @EnvironmentObject private var license: LicenseManager

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { editor.zoomOut() } label: { Label("Zoom Out", systemImage: "minus.magnifyingglass") }
                .disabled(!editor.hasDocument)
            Button { editor.zoomIn() } label: { Label("Zoom In", systemImage: "plus.magnifyingglass") }
                .disabled(!editor.hasDocument)
        }

        ToolbarItem(placement: .principal) {
            HStack(spacing: 10) {
                ForEach(Array(EditorTool.groups.enumerated()), id: \.offset) { _, group in
                    HStack(spacing: 2) {
                        ForEach(group) { tool in ToolButton(tool: tool, editor: editor) }
                    }
                    .padding(2)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 7))
                }
            }
            .disabled(!editor.hasDocument)
        }

        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                Button("Rotate Left") { editor.rotate(by: -90) }
                Button("Rotate Right") { editor.rotate(by: 90) }
                Divider()
                Button("Insert Blank Page") { editor.insertBlankPage() }
                Button("Insert Pages from File…") { editor.insertPagesFromFile() }
                Button("Duplicate Page") { editor.duplicatePage() }
                Button("Extract Pages…") { editor.extractPages() }
                Button("Delete Pages", role: .destructive) { editor.deletePages() }
            } label: {
                Label("Pages", systemImage: "doc.on.doc")
            }
            .disabled(!editor.hasDocument)

            Menu {
                Button("Make Searchable (OCR)") { editor.makeSearchable() }
                Button("Compress…") { editor.showSheet(.compress, requiring: .compression) }
                Button("Protect with Password…") { editor.showSheet(.protect, requiring: .security) }
                Divider()
                Button("Add Watermark…") { editor.showSheet(.watermark, requiring: .watermark) }
                Button("Add Page Numbers…") { editor.showSheet(.pageNumbers, requiring: .pageNumbers) }
                Button("Apply Redactions") { editor.applyRedactions() }
                Button("Flatten Annotations") { editor.flatten() }
                Divider()
                Button("Merge PDFs…") { editor.showSheet(.merge, requiring: .mergeSplit) }
                Button("Split Document…") { editor.showSheet(.split, requiring: .mergeSplit) }
                Divider()
                Button("Export as Images…") { editor.showSheet(.exportImages, requiring: .export) }
                Button("Extract Text…") { editor.extractText() }
            } label: {
                Label("Tools", systemImage: "wand.and.stars")
            }
            .disabled(!editor.hasDocument)

            if !license.isPro {
                Button { editor.activeSheet = .paywall(.ocr) } label: {
                    Label("Upgrade", systemImage: "crown.fill")
                }
                .help("Upgrade to \(AppConfig.appName) Pro")
            }

            Button { editor.showInspector.toggle() } label: {
                Label("Inspector", systemImage: "sidebar.right")
            }
            .disabled(!editor.hasDocument)
        }
    }
}

private struct ToolButton: View {
    let tool: EditorTool
    @ObservedObject var editor: EditorState
    @EnvironmentObject private var license: LicenseManager

    var body: some View {
        Button { editor.selectTool(tool) } label: {
            Image(systemName: tool.symbol)
                .frame(width: 26, height: 22)
                .overlay(alignment: .topTrailing) {
                    if tool.proFeature != nil && !license.isPro {
                        Image(systemName: "crown.fill")
                            .font(.system(size: 6))
                            .foregroundStyle(.orange)
                            .offset(x: 2, y: -1)
                    }
                }
        }
        .buttonStyle(.plain)
        .foregroundStyle(editor.tool == tool ? Color.white : Color.primary)
        .background(editor.tool == tool ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 5))
        .help("\(tool.title) (\(String(tool.key).uppercased()))")
    }
}
