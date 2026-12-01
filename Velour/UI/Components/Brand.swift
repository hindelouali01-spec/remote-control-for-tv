import Foundation
import UIKit

/// User-facing naming in one place.
enum Brand {
    /// The app's name — App Store and everywhere inside the app.
    static let appName = "Remote Control for Smart TV"
    static let appStoreName = appName
    /// Home-screen label (CFBundleDisplayName). iOS shows ~12 characters under the icon,
    /// so the full name would appear as "Remote Contr…".
    static let shortName = "TV Remote for TV"
    /// Two-line wordmark used on the splash and onboarding.
    static let wordmark = "REMOTE CONTROL"
    static let wordmarkSubtitle = "FOR SMART TV"
    /// Small caption above every screen title.
    static let eyebrow = appName
    /// Name shown on the TV when it asks to allow this phone.
    static let tvClientName = appName

    // MARK: Website & support (Firebase Hosting — see website/README.md)
    /// If you deploy under a different Firebase project ID, change this one line.
    static let websiteBase = "https://unirem-tv-remote.web.app"
    static var websiteURL: URL { URL(string: websiteBase)! }
    static var privacyURL: URL { URL(string: websiteBase + "/privacy")! }
    static var termsURL: URL { URL(string: websiteBase + "/terms")! }
    static var supportURL: URL { URL(string: websiteBase + "/support")! }
    static let supportEmail = "hindelouali01@gmail.com"

    // MARK: App Store
    static let appStoreID = "6841235289"
    static var appStoreURL: URL { URL(string: "https://apps.apple.com/app/id\(appStoreID)")! }
    /// Opens the App Store straight on the "Write a Review" sheet.
    static var writeReviewURL: URL { URL(string: "https://apps.apple.com/app/id\(appStoreID)?action=write-review")! }

    /// Pre-filled support email including the details we always need.
    @MainActor
    static func contactURL(device: TVDevice?) -> URL {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        let tv = device.map { "\($0.brand.displayName) \($0.model ?? "")" } ?? "—"
        let body = """


        ———
        App: \(appName) \(version) (\(build))
        iOS: \(UIDevice.current.systemVersion) · \(UIDevice.current.model)
        TV: \(tv)
        """
        var c = URLComponents()
        c.scheme = "mailto"
        c.path = supportEmail
        c.queryItems = [URLQueryItem(name: "subject", value: "\(appName) — Support"),
                        URLQueryItem(name: "body", value: body)]
        return c.url ?? URL(string: "mailto:\(supportEmail)")!
    }
}
