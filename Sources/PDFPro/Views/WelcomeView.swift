import SwiftUI

struct WelcomeView: View {
    @ObservedObject var editor: EditorState
    @ObservedObject private var recents = RecentFilesStore.shared
    @EnvironmentObject private var license: LicenseManager

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    Image(systemName: "doc.richtext.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(.linearGradient(colors: [.red, .orange], startPoint: .top, endPoint: .bottom))
                    VStack(alignment: .leading) {
                        Text(AppConfig.appName).font(.largeTitle.bold())
                        Text(license.statusDescription).foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    action("Open PDF…", "folder", "⌘O") { editor.presentOpenPanel() }
                    action("New Blank Document", "doc.badge.plus", "⌘N") { editor.newBlankDocument() }
                    action("Merge PDFs…", "arrow.triangle.merge", nil) { editor.showSheet(.merge, requiring: .mergeSplit) }
                    action("Create PDF from Images…", "photo.on.rectangle", nil) { editor.createFromImages() }
                }

                Text("Or drop a PDF anywhere in this window.")
                    .font(.callout).foregroundStyle(.secondary)

                if !license.isPro {
                    Button { editor.activeSheet = .paywall(.ocr) } label: {
                        Label("Unlock Pro — try free for \(AppConfig.trialDays) days", systemImage: "crown.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                }
                Spacer()
            }
            .padding(40)
            .frame(width: 380, alignment: .leading)

            Divider()

            VStack(alignment: .leading) {
                HStack {
                    Text("Recent").font(.headline)
                    Spacer()
                    if !recents.urls.isEmpty {
                        Button("Clear") { recents.clear() }.buttonStyle(.link)
                    }
                }
                if recents.urls.isEmpty {
                    EmptyState(symbol: "clock", text: "Recently opened PDFs appear here.")
                } else {
                    List(recents.urls, id: \.self) { url in
                        Button { editor.open(url: url) } label: {
                            HStack {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                    .resizable().frame(width: 28, height: 28)
                                VStack(alignment: .leading) {
                                    Text(url.deletingPathExtension().lastPathComponent).lineLimit(1)
                                    Text(url.deletingLastPathComponent().path)
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.inset)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func action(_ title: String, _ symbol: String, _ shortcut: String?, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack {
                Image(systemName: symbol).frame(width: 22)
                Text(title)
                Spacer()
                if let shortcut { Text(shortcut).foregroundStyle(.tertiary) }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 10)
            .frame(width: 290)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }
}
