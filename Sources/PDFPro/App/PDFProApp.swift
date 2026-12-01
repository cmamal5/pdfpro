import SwiftUI

@main
struct PDFProApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var license = LicenseManager.shared

    var body: some Scene {
        // Default window (welcome screen / blank editor).
        WindowGroup(id: "main") {
            ContentView(initialURL: nil)
                .environmentObject(license)
                .frame(minWidth: 960, minHeight: 620)
        }
        .commands { AppCommands() }

        // One window per opened file. Opening the same URL twice focuses the existing window.
        WindowGroup(for: URL.self) { $url in
            ContentView(initialURL: url)
                .environmentObject(license)
                .frame(minWidth: 960, minHeight: 620)
        }

        Settings {
            SettingsView().environmentObject(license)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // Needed when running the bare executable (swift run) instead of the .app bundle.
        NSApp.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
        Task { @MainActor in await LicenseManager.shared.refresh() }
    }

    @MainActor
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        for editor in EditorState.all.allObjects where !editor.confirmDiscardOrSave() {
            return .terminateCancel
        }
        return .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
