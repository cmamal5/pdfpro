import Foundation

/// Central place for SaaS configuration. Replace these values with your own
/// store details before shipping.
enum AppConfig {
    static let appName = "PDFPro"

    /// Where the "Buy Pro" button sends people (Lemon Squeezy / Paddle / Stripe checkout).
    static let checkoutURL = URL(string: "https://your-store.lemonsqueezy.com/checkout/buy/YOUR-VARIANT-ID")!

    /// Customer portal for managing / cancelling a subscription.
    static let customerPortalURL = URL(string: "https://your-store.lemonsqueezy.com/billing")!

    /// Lemon Squeezy store + product IDs. Licenses that belong to another store or
    /// product are rejected. Leave as 0 to skip the check during development.
    static let lemonSqueezyStoreID = 0
    static let lemonSqueezyProductID = 0

    /// Length of the free trial.
    static let trialDays = 7

    /// How often an active license is re-validated online.
    static let revalidateInterval: TimeInterval = 60 * 60 * 24

    /// How long Pro keeps working without reaching the license server.
    static let offlineGraceDays = 14

    static let pricingBlurb = "$7.99 / month or $59.99 / year"
}
