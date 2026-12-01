import PDFKit
import SwiftUI
import UniformTypeIdentifiers

struct SheetHost: View {
    let sheet: ActiveSheet
    @ObservedObject var editor: EditorState

    var body: some View {
        switch sheet {
        case .paywall(let feature): PaywallView(feature: feature)
        case .signatures: SignatureSheet(editor: editor)
        case .unlock: UnlockSheet(editor: editor)
        case .protect: ProtectSheet(editor: editor)
        case .watermark: WatermarkSheet(editor: editor)
        case .pageNumbers: PageNumbersSheet(editor: editor)
        case .split: SplitSheet(editor: editor)
        case .merge: MergeSheet(editor: editor)
        case .compress: CompressSheet(editor: editor)
        case .exportImages: ExportImagesSheet(editor: editor)
        case .extractText(let text): ExtractTextSheet(text: text, title: editor.title)
        }
    }
}

/// Common chrome for sheets: title, content, Cancel + primary button.
struct SheetScaffold<Content: View>: View {
    let title: String
    var primary: String = "Apply"
    var primaryDisabled = false
    let onPrimary: () -> Void
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.title2.bold())
            content
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(primary) { onPrimary(); dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(primaryDisabled)
            }
        }
        .padding(24)
        .frame(width: 460)
    }
}

// MARK: - Unlock

struct UnlockSheet: View {
    @ObservedObject var editor: EditorState
    @State private var password = ""
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("This PDF is password protected", systemImage: "lock.fill").font(.headline)
            SecureField("Password", text: $password).onSubmit(tryUnlock)
            if failed { Text("Incorrect password.").foregroundStyle(.red).font(.caption) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Unlock", action: tryUnlock).keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 360)
    }

    private func tryUnlock() {
        if editor.unlock(password: password) { dismiss() } else { failed = true }
    }
}

// MARK: - Protect

struct ProtectSheet: View {
    @ObservedObject var editor: EditorState
    @State private var userPassword = ""
    @State private var ownerPassword = ""
    @State private var allowPrinting = true
    @State private var allowCopying = false
    @State private var allowEditing = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Protect PDF").font(.title2.bold())
            Form {
                SecureField("Password to open", text: $userPassword)
                SecureField("Permissions password (optional)", text: $ownerPassword)
                Toggle("Allow printing", isOn: $allowPrinting)
                Toggle("Allow copying text & images", isOn: $allowCopying)
                Toggle("Allow editing & annotations", isOn: $allowEditing)
            }
            .formStyle(.grouped)
            Text("Encrypted with AES. The file is saved immediately.").font(.caption).foregroundStyle(.secondary)
            HStack {
                if editor.protection != nil {
                    Button("Remove Protection", role: .destructive) {
                        editor.applyProtection(nil)
                        dismiss()
                    }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Protect & Save") {
                    editor.applyProtection(ProtectionSettings(
                        userPassword: userPassword, ownerPassword: ownerPassword,
                        allowPrinting: allowPrinting, allowCopying: allowCopying, allowEditing: allowEditing
                    ))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(userPassword.isEmpty && ownerPassword.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 460)
    }
}

// MARK: - Watermark

struct WatermarkSheet: View {
    @ObservedObject var editor: EditorState
    @State private var settings = WatermarkSettings()
    @State private var color = Color.red

    var body: some View {
        SheetScaffold(title: "Add Watermark", primary: "Add Watermark",
                      primaryDisabled: settings.text.isEmpty, onPrimary: {
            var s = settings
            s.color = NSColor(color)
            editor.applyWatermark(s)
        }) {
            Form {
                TextField("Text", text: $settings.text)
                ColorPicker("Color", selection: $color, supportsOpacity: false)
                LabeledContent("Size") { Slider(value: $settings.fontSize, in: 18...160) }
                LabeledContent("Opacity") { Slider(value: $settings.opacity, in: 0.05...1) }
                LabeledContent("Angle") { Slider(value: $settings.angle, in: -90...90) }
                TextField("Pages (e.g. 1-3, 5 — blank for all)", text: $settings.pageRange)
            }
            .formStyle(.grouped)
            preview
            Text("Annotations and form fields are flattened into the page.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var preview: some View {
        ZStack {
            Rectangle().fill(.white).frame(width: 120, height: 155).shadow(radius: 2)
            Text(settings.text)
                .font(.system(size: settings.fontSize / 5, weight: .bold))
                .foregroundStyle(color.opacity(settings.opacity))
                .rotationEffect(.degrees(-settings.angle))
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Page numbers

struct PageNumbersSheet: View {
    @ObservedObject var editor: EditorState
    @State private var settings = PageNumberSettings()

    var body: some View {
        SheetScaffold(title: "Page Numbers & Bates", primary: "Add", onPrimary: { editor.applyPageNumbers(settings) }) {
            Form {
                Picker("Style", selection: $settings.style) {
                    ForEach(PageNumberSettings.Style.allCases) { Text($0.rawValue).tag($0) }
                }
                if settings.style == .bates {
                    TextField("Prefix", text: $settings.batesPrefix)
                    Stepper("Digits: \(settings.batesDigits)", value: $settings.batesDigits, in: 3...10)
                }
                Picker("Position", selection: $settings.position) {
                    ForEach(PageNumberSettings.Position.allCases) { Text($0.rawValue).tag($0) }
                }
                Stepper("Start at: \(settings.startAt)", value: $settings.startAt, in: 0...100_000)
                Stepper("Font size: \(Int(settings.fontSize))", value: $settings.fontSize, in: 6...36)
                Toggle("Skip first page", isOn: $settings.skipFirstPage)
                LabeledContent("Preview", value: settings.label(forPageIndex: 0, total: editor.pageCount))
            }
            .formStyle(.grouped)
        }
    }
}

// MARK: - Split

struct SplitSheet: View {
    @ObservedObject var editor: EditorState
    @State private var useRanges = false
    @State private var everyN = 1
    @State private var ranges = ""

    private var parsed: [ClosedRange<Int>]? { PageOperations.parseRanges(ranges, pageCount: editor.pageCount) }

    var body: some View {
        SheetScaffold(title: "Split Document", primary: "Choose Folder…",
                      primaryDisabled: useRanges && parsed == nil, onPrimary: {
            if useRanges, let parsed { editor.split(mode: .ranges(parsed)) } else { editor.split(mode: .everyNPages(everyN)) }
        }) {
            Form {
                Picker("Split by", selection: $useRanges) {
                    Text("Every N pages").tag(false)
                    Text("Custom ranges").tag(true)
                }
                .pickerStyle(.radioGroup)
                if useRanges {
                    TextField("e.g. 1-3, 4-10, 11-", text: $ranges)
                    if !ranges.isEmpty && parsed == nil {
                        Text("Invalid range for a \(editor.pageCount)-page document.").foregroundStyle(.red).font(.caption)
                    }
                } else {
                    Stepper("Every \(everyN) page\(everyN == 1 ? "" : "s")", value: $everyN, in: 1...max(1, editor.pageCount))
                    Text("Creates \(Int(ceil(Double(editor.pageCount) / Double(everyN)))) files.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        }
    }
}

// MARK: - Merge

struct MergeSheet: View {
    @ObservedObject var editor: EditorState
    @State private var files: [URL] = []
    @State private var selection: Set<URL> = []

    var body: some View {
        SheetScaffold(title: "Merge PDFs", primary: "Merge…", primaryDisabled: files.count < 2,
                      onPrimary: { editor.merge(files) }) {
            List(selection: $selection) {
                ForEach(files, id: \.self) { url in
                    HStack {
                        Image(systemName: "doc.fill").foregroundStyle(.red)
                        Text(url.lastPathComponent)
                        Spacer()
                        Text("\(PDFDocument(url: url)?.pageCount ?? 0) pp").foregroundStyle(.secondary).font(.caption)
                    }
                }
                .onMove { files.move(fromOffsets: $0, toOffset: $1) }
            }
            .frame(height: 220)
            .overlay { if files.isEmpty { Text("Add two or more PDFs. Drag to reorder.").foregroundStyle(.secondary) } }
            HStack {
                Button("Add Files…", action: addFiles)
                if let current = editor.fileURL, !files.contains(current) {
                    Button("Add Current Document") { files.insert(current, at: 0) }
                }
                Spacer()
                Button("Remove") { files.removeAll { selection.contains($0) } }.disabled(selection.isEmpty)
            }
        }
    }

    private func addFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { files.append(contentsOf: panel.urls) }
    }
}

// MARK: - Compress

struct CompressSheet: View {
    @ObservedObject var editor: EditorState
    @State private var level = DocumentJobs.CompressionLevel.balanced
    @State private var result: DocumentJobs.CompressionResult?
    @State private var working = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Compress PDF").font(.title2.bold())
            Picker("Level", selection: $level) {
                ForEach(DocumentJobs.CompressionLevel.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.radioGroup)
            .disabled(working)
            .onChange(of: level) { _, _ in result = nil }

            if working { ProgressView("Compressing…") }
            if let result {
                GroupBox {
                    HStack {
                        VStack(alignment: .leading) {
                            Text("\(result.originalSize.fileSizeString) → \(result.newSize.fileSizeString)").font(.headline)
                            Text(result.savedPercent > 0 ? "\(result.savedPercent)% smaller" : "Already well optimized")
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
            }
            if let error { Text(error).foregroundStyle(.red).font(.caption) }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                if let result {
                    Button("Save Compressed Copy…") {
                        editor.exportPDF(data: result.data, suggestedName: "\(editor.title) (compressed).pdf")
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button("Compress", action: run).keyboardShortcut(.defaultAction).disabled(working)
                }
            }
        }
        .padding(24)
        .frame(width: 460)
    }

    private func run() {
        guard let data = editor.document?.dataRepresentation() else { return }
        working = true
        error = nil
        Task {
            do { result = try await DocumentJobs.compress(data, level: level) } catch { self.error = error.localizedDescription }
            working = false
        }
    }
}

// MARK: - Export images

struct ExportImagesSheet: View {
    @ObservedObject var editor: EditorState
    @State private var dpi: Double = 150
    @State private var png = true

    var body: some View {
        SheetScaffold(title: "Export Pages as Images", primary: "Choose Folder…", onPrimary: {
            editor.exportImages(dpi: dpi, format: png ? .png : .jpeg)
        }) {
            Form {
                Picker("Format", selection: $png) {
                    Text("PNG").tag(true)
                    Text("JPEG").tag(false)
                }
                .pickerStyle(.segmented)
                Picker("Resolution", selection: $dpi) {
                    Text("72 DPI (screen)").tag(72.0)
                    Text("150 DPI").tag(150.0)
                    Text("300 DPI (print)").tag(300.0)
                    Text("600 DPI").tag(600.0)
                }
                LabeledContent("Pages", value: "\(editor.pageCount)")
            }
            .formStyle(.grouped)
        }
    }
}

// MARK: - Extracted text

struct ExtractTextSheet: View {
    let text: String
    let title: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Extracted Text").font(.title2.bold())
            ScrollView {
                Text(text).textSelection(.enabled).font(.system(.body, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }
            .background(.background, in: RoundedRectangle(cornerRadius: 6))
            .frame(height: 380)
            HStack {
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save as .txt…") {
                    let panel = NSSavePanel()
                    panel.allowedContentTypes = [.plainText]
                    panel.nameFieldStringValue = "\(title).txt"
                    if panel.runModal() == .OK, let url = panel.url { try? text.write(to: url, atomically: true, encoding: .utf8) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 620)
    }
}
