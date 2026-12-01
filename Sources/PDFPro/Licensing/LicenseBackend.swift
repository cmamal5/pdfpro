import Foundation

struct LicenseActivation {
    let instanceID: String
    let customerEmail: String?
    let expiresAt: Date?
}

enum LicenseError: LocalizedError {
    case invalid(String)
    case network(String)
    case wrongProduct

    var errorDescription: String? {
        switch self {
        case .invalid(let msg): return msg
        case .network(let msg): return "Could not reach the license server: \(msg)"
        case .wrongProduct: return "This license key belongs to a different product."
        }
    }
}

/// Abstracts the license provider so you can swap Lemon Squeezy for Paddle,
/// Keygen, Stripe + your own API, etc.
protocol LicenseBackend: Sendable {
    func activate(key: String, instanceName: String) async throws -> LicenseActivation
    /// Returns true if the license is still active for this instance.
    func validate(key: String, instanceID: String) async throws -> Bool
    func deactivate(key: String, instanceID: String) async throws
}

/// Lemon Squeezy License API — https://docs.lemonsqueezy.com/api/license-api
struct LemonSqueezyBackend: LicenseBackend {
    private let base = URL(string: "https://api.lemonsqueezy.com/v1/licenses")!

    func activate(key: String, instanceName: String) async throws -> LicenseActivation {
        let json = try await post("activate", ["license_key": key, "instance_name": instanceName])
        guard json["activated"] as? Bool == true else {
            throw LicenseError.invalid(json["error"] as? String ?? "This license key could not be activated.")
        }
        try checkProduct(json)
        let instance = json["instance"] as? [String: Any]
        let licenseKey = json["license_key"] as? [String: Any]
        let meta = json["meta"] as? [String: Any]
        return LicenseActivation(
            instanceID: instance?["id"] as? String ?? "",
            customerEmail: meta?["customer_email"] as? String,
            expiresAt: (licenseKey?["expires_at"] as? String).flatMap(Self.parseDate)
        )
    }

    func validate(key: String, instanceID: String) async throws -> Bool {
        let json = try await post("validate", ["license_key": key, "instance_id": instanceID])
        try checkProduct(json)
        guard json["valid"] as? Bool == true else { return false }
        let status = (json["license_key"] as? [String: Any])?["status"] as? String
        return status == nil || status == "active"
    }

    func deactivate(key: String, instanceID: String) async throws {
        _ = try await post("deactivate", ["license_key": key, "instance_id": instanceID])
    }

    // MARK: - Helpers

    private func checkProduct(_ json: [String: Any]) throws {
        guard let meta = json["meta"] as? [String: Any] else { return }
        if AppConfig.lemonSqueezyStoreID != 0, meta["store_id"] as? Int != AppConfig.lemonSqueezyStoreID {
            throw LicenseError.wrongProduct
        }
        if AppConfig.lemonSqueezyProductID != 0, meta["product_id"] as? Int != AppConfig.lemonSqueezyProductID {
            throw LicenseError.wrongProduct
        }
    }

    private func post(_ path: String, _ fields: [String: String]) async throws -> [String: Any] {
        var request = URLRequest(url: base.appendingPathComponent(path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        request.httpBody = fields
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&")
            .data(using: .utf8)
        request.timeoutInterval = 20

        let data: Data
        do {
            (data, _) = try await URLSession.shared.data(for: request)
        } catch {
            throw LicenseError.network(error.localizedDescription)
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LicenseError.network("Unexpected response")
        }
        return json
    }

    private static func parseDate(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
    }
}
