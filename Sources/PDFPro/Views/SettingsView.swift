import SwiftUI

struct SettingsView: View {
    var body: some View {
        TabView {
            LicenseSettingsView()
                .tabItem { Label("License", systemImage: "crown") }
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }
        }
        .frame(width: 480, height: 320)
    }
}

private struct GeneralSettingsView: View {
    @AppStorage("defaultAuthor") private var author = NSFullUserName()
    @ObservedObject private var recents = RecentFilesStore.shared

    var body: some View {
        Form {
            TextField("Annotation author", text: $author)
            LabeledContent("Recent files", value: "\(recents.urls.count)")
            Button("Clear Recent Files") { recents.clear() }
        }
        .formStyle(.grouped)
    }
}

private struct LicenseSettingsView: View {
    @EnvironmentObject private var license: LicenseManager
    @State private var key = ""

    var body: some View {
        Form {
            LabeledContent("Status", value: license.statusDescription)

            if case .pro = license.status, let stored = license.storedLicense {
                LabeledContent("License", value: masked(stored.key))
                LabeledContent("Last verified", value: stored.lastValidated.formatted(date: .abbreviated, time: .shortened))
                HStack {
                    Button("Manage Subscription") { NSWorkspace.shared.open(AppConfig.customerPortalURL) }
                    Button("Verify Now") { Task { await license.refresh(force: true) } }
                    Spacer()
                    Button("Deactivate This Mac", role: .destructive) { Task { await license.deactivate() } }
                }
            } else {
                HStack {
                    TextField("License key", text: $key)
                    Button("Activate") { Task { await license.activate(key: key) } }
                        .disabled(key.isEmpty || license.isWorking)
                }
                HStack {
                    Button("Buy Pro…") { NSWorkspace.shared.open(AppConfig.checkoutURL) }
                    if !license.hasUsedTrial {
                        Button("Start Free Trial") { license.startTrial() }
                    }
                }
            }

            if license.isWorking { ProgressView().controlSize(.small) }
            if let error = license.lastError { Text(error).foregroundStyle(.red).font(.caption) }

            #if DEBUG
            Section("Developer") {
                Toggle("Force Pro (debug builds only)", isOn: $license.debugForcePro)
            }
            #endif
        }
        .formStyle(.grouped)
    }

    private func masked(_ key: String) -> String {
        guard key.count > 8 else { return key }
        return String(key.prefix(4)) + "••••" + String(key.suffix(4))
    }
}
