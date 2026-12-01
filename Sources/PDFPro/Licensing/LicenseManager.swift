import Foundation
import SwiftUI

/// Owns the user's entitlement: free, trial, or Pro (license key).
@MainActor
final class LicenseManager: ObservableObject {
    static let shared = LicenseManager()

    enum Status: Equatable {
        case free
        case trial(daysLeft: Int)
        case trialExpired
        case pro(email: String?)
    }

    struct StoredLicense: Codable {
        var key: String
        var instanceID: String
        var email: String?
        var lastValidated: Date
        var expiresAt: Date?
    }

    @Published private(set) var status: Status = .free
    @Published private(set) var isWorking = false
    @Published var lastError: String?

    #if DEBUG
    /// Developer override so you can exercise Pro features without a license.
    @Published var debugForcePro: Bool = UserDefaults.standard.bool(forKey: "debugForcePro") {
        didSet {
            UserDefaults.standard.set(debugForcePro, forKey: "debugForcePro")
            recomputeStatus()
        }
    }
    #endif

    private let backend: LicenseBackend
    private let licenseAccount = "license"
    private let trialAccount = "trialStart"

    init(backend: LicenseBackend = LemonSqueezyBackend()) {
        self.backend = backend
        recomputeStatus()
    }

    var isPro: Bool {
        switch status {
        case .pro, .trial: return true
        case .free, .trialExpired: return false
        }
    }

    var hasUsedTrial: Bool { Keychain.get(trialAccount) != nil }

    var storedLicense: StoredLicense? {
        Keychain.getCodable(StoredLicense.self, for: licenseAccount)
    }

    var statusDescription: String {
        switch status {
        case .free: return "Free"
        case .trial(let days): return "Pro Trial — \(days) day\(days == 1 ? "" : "s") left"
        case .trialExpired: return "Trial ended"
        case .pro(let email): return email.map { "Pro — \($0)" } ?? "Pro"
        }
    }

    // MARK: - Trial

    func startTrial() {
        guard !hasUsedTrial else { return }
        let data = withUnsafeBytes(of: Date().timeIntervalSince1970) { Data($0) }
        Keychain.set(data, for: trialAccount)
        recomputeStatus()
    }

    private var trialStart: Date? {
        guard let data = Keychain.get(trialAccount), data.count == MemoryLayout<Double>.size else { return nil }
        let t = data.withUnsafeBytes { $0.load(as: Double.self) }
        return Date(timeIntervalSince1970: t)
    }

    // MARK: - License

    func activate(key rawKey: String) async {
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        isWorking = true
        lastError = nil
        defer { isWorking = false }
        do {
            let instanceName = Host.current().localizedName ?? "Mac"
            let activation = try await backend.activate(key: key, instanceName: instanceName)
            let stored = StoredLicense(
                key: key,
                instanceID: activation.instanceID,
                email: activation.customerEmail,
                lastValidated: Date(),
                expiresAt: activation.expiresAt
            )
            Keychain.setCodable(stored, for: licenseAccount)
            recomputeStatus()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func deactivate() async {
        guard let stored = storedLicense else { return }
        isWorking = true
        defer { isWorking = false }
        try? await backend.deactivate(key: stored.key, instanceID: stored.instanceID)
        Keychain.delete(licenseAccount)
        recomputeStatus()
    }

    /// Re-validates the stored license when it is stale. Network failures are
    /// tolerated for `offlineGraceDays`.
    func refresh(force: Bool = false) async {
        guard var stored = storedLicense else { recomputeStatus(); return }
        if !force, Date().timeIntervalSince(stored.lastValidated) < AppConfig.revalidateInterval {
            recomputeStatus()
            return
        }
        do {
            let valid = try await backend.validate(key: stored.key, instanceID: stored.instanceID)
            if valid {
                stored.lastValidated = Date()
                Keychain.setCodable(stored, for: licenseAccount)
            } else {
                Keychain.delete(licenseAccount)
                lastError = "Your subscription is no longer active."
            }
        } catch {
            // Offline: keep the cached entitlement; recomputeStatus applies the grace period.
        }
        recomputeStatus()
    }

    private func recomputeStatus() {
        #if DEBUG
        if debugForcePro { status = .pro(email: "developer override"); return }
        #endif

        if let stored = storedLicense {
            let graceEnds = stored.lastValidated.addingTimeInterval(Double(AppConfig.offlineGraceDays) * 86_400)
            let notExpired = stored.expiresAt.map { $0 > Date() } ?? true
            if Date() < graceEnds && notExpired {
                status = .pro(email: stored.email)
                return
            }
        }

        if let start = trialStart {
            let elapsed = Date().timeIntervalSince(start) / 86_400
            let left = AppConfig.trialDays - Int(elapsed.rounded(.down))
            status = left > 0 ? .trial(daysLeft: left) : .trialExpired
        } else {
            status = .free
        }
    }
}
