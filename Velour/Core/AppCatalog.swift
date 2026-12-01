import Foundation

/// Popular TV apps: how to open them on Google TV / Android TV boxes, and where to find an icon
/// when the TV doesn't send one (Google TV and Samsung don't).
enum AppCatalog {
    struct Entry: Sendable {
        let name: String
        /// Other names TVs use for the same app (matched case-insensitively).
        let aliases: [String]
        /// Website used for the icon.
        let domain: String
        /// Package on Google TV / Android TV (for reference).
        let androidPackage: String?
        /// Deep link that opens the app directly on Google TV / Android TV.
        let androidLink: String?

        init(_ name: String, aliases: [String] = [], domain: String,
             package: String? = nil, link: String? = nil) {
            self.name = name; self.aliases = aliases; self.domain = domain
            self.androidPackage = package; self.androidLink = link
        }

        /// What we send to Google TV / Android TV to open the app.
        /// An `intent:` link that names the app's package opens that app directly — Android never
        /// asks "open with YouTube or Downloader?" because only one app can answer it.
        var androidLaunchID: String? { androidLauncherIntent ?? androidLink }

        /// Opens the app's home screen, like picking it from the TV's app row.
        var androidLauncherIntent: String? {
            androidPackage.map {
                "intent:#Intent;action=android.intent.action.MAIN;category=android.intent.category.LEANBACK_LAUNCHER;package=\($0);end"
            }
        }

        /// The app's own link, locked to its package.
        var androidLinkWithPackage: String? {
            guard let androidPackage, let androidLink,
                  let colon = androidLink.firstIndex(of: ":") else { return nil }
            let scheme = androidLink[..<colon]
            let rest = androidLink[androidLink.index(after: colon)...]
            return "intent:\(rest)#Intent;scheme=\(scheme);package=\(androidPackage);end"
        }

        var iconURL: URL? {
            URL(string: "https://www.google.com/s2/favicons?domain=\(domain)&sz=256")
        }
    }

    /// Shown on Google TV / Android TV, in this order.
    ///
    /// Each app opens through its own deep link, which Android hands straight to that app.
    /// We don't use `market://launch?id=…` because on many boxes (Xiaomi Mi Box and others) an
    /// alternative store such as Uptodown takes over `market://` links and opens instead of the app.
    static let entries: [Entry] = [
        Entry("YouTube", domain: "youtube.com", package: "com.google.android.youtube.tv",
              link: "https://www.youtube.com"),
        Entry("Netflix", domain: "netflix.com", package: "com.netflix.ninja",
              link: "https://www.netflix.com/title"),
        Entry("Prime Video", aliases: ["Amazon Prime Video", "Prime"], domain: "primevideo.com",
              package: "com.amazon.amazonvideo.livingroom", link: "https://app.primevideo.com"),
        Entry("Disney+", aliases: ["Disney Plus", "Disney"], domain: "disneyplus.com",
              package: "com.disney.disneyplus", link: "https://www.disneyplus.com"),
        Entry("Max", aliases: ["HBO Max", "HBO"], domain: "max.com",
              package: "com.wbd.stream", link: "https://play.max.com"),
        Entry("Apple TV", aliases: ["Apple TV+"], domain: "tv.apple.com",
              package: "com.apple.atve.androidtv.appletv", link: "https://tv.apple.com"),
        Entry("Spotify", domain: "spotify.com", package: "com.spotify.tv.android",
              link: "spotify://"),
        Entry("Twitch", domain: "twitch.tv", link: "twitch://home"),
        Entry("Plex", domain: "plex.tv", package: "com.plexapp.android", link: "plex://"),
        Entry("YouTube Music", domain: "music.youtube.com",
              package: "com.google.android.youtube.tvmusic", link: "https://music.youtube.com"),
    ]

    /// Extra names that only appear on other TVs (icon lookup only).
    private static let iconOnly: [Entry] = [
        Entry("Hulu", domain: "hulu.com"),
        Entry("Paramount+", aliases: ["Paramount Plus"], domain: "paramountplus.com"),
        Entry("Peacock", domain: "peacocktv.com"),
        Entry("Tubi", domain: "tubitv.com"),
        Entry("Pluto TV", domain: "pluto.tv"),
        Entry("Crunchyroll", domain: "crunchyroll.com"),
        Entry("DAZN", domain: "dazn.com"),
        Entry("Deezer", domain: "deezer.com"),
        Entry("Facebook Watch", domain: "facebook.com"),
        Entry("Rakuten TV", domain: "rakuten.tv"),
        Entry("Canal+", domain: "canalplus.com"),
        Entry("Shahid", domain: "shahid.mbc.net"),
        Entry("OSN+", domain: "osnplus.com"),
        Entry("Kodi", domain: "kodi.tv"),
        Entry("Play Store", aliases: ["Google Play Store", "Google Play"], domain: "play.google.com"),
        Entry("Internet", aliases: ["Web Browser", "Browser"], domain: "google.com"),
    ]

    /// Finds a known app by the name a TV gives it ("Netflix", "YouTube - TV", "Amazon Prime Video"…).
    static func entry(named raw: String) -> Entry? {
        let name = normalise(raw)
        let all = entries + iconOnly
        // Exact name or alias first, then the longest name the TV's title starts with.
        if let e = all.first(where: { ([$0.name] + $0.aliases).contains { normalise($0) == name } }) {
            return e
        }
        return all
            .flatMap { e in ([e.name] + e.aliases).map { (e, normalise($0)) } }
            .filter { name.hasPrefix($0.1) && $0.1.count >= 3 }
            .max { $0.1.count < $1.1.count }?.0
    }

    static func iconURL(for appName: String) -> URL? {
        entry(named: appName)?.iconURL
    }

    private static func normalise(_ s: String) -> String {
        s.lowercased()
            .folding(options: [.diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "plus", with: "+")
            .filter { $0.isLetter || $0.isNumber || $0 == "+" }
    }
}
