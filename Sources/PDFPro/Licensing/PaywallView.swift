import SwiftUI

struct PaywallView: View {
    let feature: ProFeature
    @EnvironmentObject private var license: LicenseManager
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var showKeyField = false

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 6) {
                Image(systemName: "crown.fill")
                    .font(.system(size: 38))
                    .foregroundStyle(.linearGradient(colors: [.orange, .yellow], startPoint: .bottom, endPoint: .top))
                Text("\(AppConfig.appName) Pro").font(.largeTitle.bold())
                Text("\(feature.title) is a Pro feature.").foregroundStyle(.secondary)
            }

            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 10) {
                ForEach(ProFeature.allCases) { f in
                    Label(f.title, systemImage: f.symbol)
                        .font(.callout)
                        .foregroundStyle(f == feature ? Color.accentColor : Color.primary)
                        .fontWeight(f == feature ? .semibold : .regular)
                }
            }
            .padding()
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))

            Text(AppConfig.pricingBlurb).font(.headline)

            VStack(spacing: 8) {
                Button {
                    NSWorkspace.shared.open(AppConfig.checkoutURL)
                } label: {
                    Text("Buy Pro").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                if !license.hasUsedTrial {
                    Button {
                        license.startTrial()
                        dismiss()
                    } label: {
                        Text("Start \(AppConfig.trialDays)-Day Free Trial").frame(maxWidth: .infinity)
                    }
                    .controlSize(.large)
                } else if license.status == .trialExpired {
                    Text("Your free trial has ended.").font(.caption).foregroundStyle(.secondary)
                }

                if showKeyField {
                    HStack {
                        TextField("License key", text: $key)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(activate)
                        Button("Activate", action: activate).disabled(key.isEmpty || license.isWorking)
                    }
                    if license.isWorking { ProgressView().controlSize(.small) }
                    if let error = license.lastError { Text(error).font(.caption).foregroundStyle(.red) }
                } else {
                    Button("I have a license key") { showKeyField = true }.buttonStyle(.link)
                }
            }

            Button("Not Now") { dismiss() }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .keyboardShortcut(.cancelAction)
        }
        .padding(28)
        .frame(width: 500)
        .onChange(of: license.isPro) { _, isPro in if isPro { dismiss() } }
    }

    private func activate() {
        Task { await license.activate(key: key) }
    }
}
