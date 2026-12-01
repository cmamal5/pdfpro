import PDFKit
import SwiftUI

struct SidebarView: View {
    @ObservedObject var editor: EditorState

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $editor.sidebarMode) {
                ForEach(SidebarMode.allCases) { mode in
                    Image(systemName: mode.symbol).help(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(8)

            Divider()

            if editor.hasDocument {
                switch editor.sidebarMode {
                case .thumbnails: ThumbnailList(editor: editor)
                case .outline: OutlineList(editor: editor)
                case .annotations: AnnotationList(editor: editor)
                case .search: SearchResultsList(editor: editor)
                }
            } else {
                Spacer()
                Text("No document").foregroundStyle(.secondary)
                Spacer()
            }
        }
    }
}

// MARK: - Thumbnails

private struct ThumbnailList: View {
    @ObservedObject var editor: EditorState
    @EnvironmentObject private var license: LicenseManager

    var body: some View {
        ScrollViewReader { proxy in
            List(selection: $editor.selectedPages) {
                ForEach(0..<editor.pageCount, id: \.self) { index in
                    ThumbnailRow(editor: editor, index: index)
                        .tag(index)
                        .id(index)
                        .contextMenu { pageMenu(index) }
                }
                .onMove { source, destination in editor.movePages(from: source, to: destination) }
            }
            .listStyle(.sidebar)
            .onChange(of: editor.selectedPages) { _, selection in
                if selection.count == 1, let index = selection.first, index != editor.currentPageIndex {
                    editor.goToPage(index)
                }
            }
            .onChange(of: editor.currentPageIndex) { _, index in
                withAnimation { proxy.scrollTo(index) }
            }
        }
    }

    @ViewBuilder
    private func pageMenu(_ index: Int) -> some View {
        let select = { if !editor.selectedPages.contains(index) { editor.selectedPages = [index] } }
        Button("Rotate Left") { select(); editor.rotate(by: -90) }
        Button("Rotate Right") { select(); editor.rotate(by: 90) }
        Divider()
        Button("Insert Blank Page After") { editor.currentPageIndex = index; editor.insertBlankPage() }
        Button("Duplicate") { editor.currentPageIndex = index; editor.duplicatePage() }
        Button("Extract…") { select(); editor.extractPages() }
        Divider()
        Button("Delete", role: .destructive) { select(); editor.deletePages() }
    }
}

private struct ThumbnailRow: View {
    @ObservedObject var editor: EditorState
    let index: Int
    @State private var image: NSImage?

    var body: some View {
        VStack(spacing: 4) {
            Group {
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                } else {
                    Rectangle().fill(.white).aspectRatio(0.77, contentMode: .fit)
                }
            }
            .frame(maxWidth: 140, maxHeight: 180)
            .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
            .overlay {
                if editor.currentPageIndex == index {
                    RoundedRectangle(cornerRadius: 2).stroke(Color.accentColor, lineWidth: 2)
                }
            }
            Text("\(index + 1)").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .task(id: "\(editor.revision)-\(index)") {
            image = editor.document?.page(at: index)?.thumbnail(of: CGSize(width: 280, height: 360), for: .cropBox)
        }
    }
}

// MARK: - Outline

private struct OutlineNode: Identifiable {
    let id = UUID()
    let label: String
    let destination: PDFDestination?
    let children: [OutlineNode]?

    init(_ outline: PDFOutline) {
        label = outline.label ?? "Untitled"
        destination = outline.destination
        let kids = (0..<outline.numberOfChildren).compactMap { outline.child(at: $0) }.map(OutlineNode.init)
        children = kids.isEmpty ? nil : kids
    }
}

private struct OutlineList: View {
    @ObservedObject var editor: EditorState

    var body: some View {
        let roots = editor.document?.outlineRoot.map { root in
            (0..<root.numberOfChildren).compactMap { root.child(at: $0) }.map(OutlineNode.init)
        } ?? []
        if roots.isEmpty {
            EmptyState(symbol: "list.bullet.indent", text: "This document has no table of contents.")
        } else {
            List(roots, children: \.children) { node in
                Button(node.label) {
                    if let dest = node.destination { editor.pdfView?.go(to: dest) }
                }
                .buttonStyle(.plain)
            }
            .listStyle(.sidebar)
        }
    }
}

// MARK: - Annotations

private struct AnnotationList: View {
    @ObservedObject var editor: EditorState

    var body: some View {
        let items = editor.allAnnotations
        if items.isEmpty {
            EmptyState(symbol: "bubble.left", text: "No annotations yet.\nUse the toolbar to mark up this PDF.")
        } else {
            List {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    Button { editor.reveal(item.annotation) } label: {
                        HStack {
                            Circle().fill(Color(nsColor: item.annotation.color)).frame(width: 8, height: 8)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(AnnotationFactory.displayName(item.annotation)).font(.callout)
                                if let text = item.annotation.contents, !text.isEmpty {
                                    Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                            Spacer()
                            Text("p. \(item.page + 1)").font(.caption2).foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Delete", role: .destructive) { editor.delete(item.annotation) }
                    }
                }
            }
            .listStyle(.sidebar)
        }
    }
}

// MARK: - Search

private struct SearchResultsList: View {
    @ObservedObject var editor: EditorState

    var body: some View {
        if editor.searchResults.isEmpty {
            EmptyState(symbol: "magnifyingglass",
                       text: editor.searchText.isEmpty ? "Type in the search field and press Return." : "No matches.")
        } else {
            List {
                Section("\(editor.searchResults.count) matches") {
                    ForEach(Array(editor.searchResults.enumerated()), id: \.offset) { _, selection in
                        Button { editor.reveal(selection) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(context(for: selection)).font(.caption).lineLimit(2)
                                if let page = selection.pages.first, let i = editor.document?.index(for: page) {
                                    Text("Page \(i + 1)").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .listStyle(.sidebar)
        }
    }

    private func context(for selection: PDFSelection) -> String {
        guard let copy = selection.copy() as? PDFSelection else { return selection.string ?? "" }
        copy.extend(atStart: 30)
        copy.extend(atEnd: 30)
        return (copy.string ?? "").replacingOccurrences(of: "\n", with: " ")
    }
}

struct EmptyState: View {
    let symbol: String
    let text: String
    var body: some View {
        VStack(spacing: 8) {
            Spacer()
            Image(systemName: symbol).font(.largeTitle).foregroundStyle(.tertiary)
            Text(text).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Spacer()
        }
        .padding()
        .frame(maxWidth: .infinity)
    }
}
