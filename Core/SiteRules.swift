import Foundation

/// Decides whether an address may be open during a focus session.
nonisolated struct SiteRules: Equatable, Sendable {
    var mode: Preferences.ListMode
    private var places: [Place]

    init(mode: Preferences.ListMode, rules: [String]) {
        self.mode = mode
        places = rules.compactMap(Self.normalise).compactMap { Place("https://" + $0) }
    }

    /// "https://www.YouTube.com/?app=desktop" becomes "youtube.com". Nil if there is no site in it.
    static func normalise(_ text: String) -> String? {
        var rule = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let scheme = rule.range(of: "://") { rule = String(rule[scheme.upperBound...]) }
        rule = String(rule.prefix { $0 != "?" && $0 != "#" })
        for prefix in ["www.", "*."] where rule.hasPrefix(prefix) { rule.removeFirst(prefix.count) }
        while rule.hasSuffix("/") { rule.removeLast() }
        let host = rule.prefix { $0 != "/" }
        let site = "\(host.prefix { $0 != ":" })\(rule.dropFirst(host.count))"      // a port doesn't make it another site
        return !host.hasPrefix(".") && !host.contains("@") && Place("https://" + site) != nil ? site : nil
    }

    func blocks(_ address: String) -> Bool {
        // New tabs, browser settings, local files and localhost are never touched.
        guard let page = Place(address) else { return false }
        return places.contains { $0.covers(page) } == (mode == .block)
    }

    /// A site, or part of one, spelled the way browsers do: "münchen.de" is "xn--mnchen-3ya.de".
    private struct Place: Equatable, Sendable {
        var host: String
        var path: String

        init?(_ address: String) {
            guard let url = URL(string: address), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
                  let host = url.host(percentEncoded: false)?.lowercased(), host.contains(".") else { return nil }
            self.host = host
            path = url.path().lowercased()
        }

        /// "reddit.com" covers old.reddit.com but not notreddit.com. "reddit.com/r/all" covers only that part of the site.
        func covers(_ page: Place) -> Bool {
            (page.host == host || page.host.hasSuffix("." + host)) && (path.isEmpty || page.path == path || page.path.hasPrefix(path + "/"))
        }
    }
}
