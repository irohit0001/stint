import Foundation
import Observation
import Security

/// Sets a Slack status and snoozes its notifications during focus, using a token from the user's own Slack app.
@Observable final class SlackBridge {
    private(set) var status: String?
    private(set) var hasToken = Keychain.read() != nil
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let focus: FocusController
    /// The end of our status, while Slack shows one. Never clears one the user set by hand.
    @ObservationIgnored private var shownUntil: Date?
    @ObservationIgnored private var latest: Task<Void, Never>?
    @ObservationIgnored private var settling: Task<Void, Never>?

    init(focus: FocusController, settings: SettingsStore) {
        self.focus = focus
        self.settings = settings
        focus.observe { [weak self] event in
            guard let self else { return }
            settling?.cancel()
            guard event == .adjusted else { return update() }
            guard shownUntil != nil else { return }
            // Time may have been added. Dragging the dial says so many times a second, so wait for the last one.
            settling = Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                if !Task.isCancelled { self?.update() }
            }
        }
    }

    private func update() {
        let prefs = settings.prefs, engine = focus.engine
        let wanted = prefs.slackEnabled && hasToken && engine.phase == .focus && (engine.status == .running || engine.status == .overtime && !focus.isAway)
        guard wanted || shownUntil != nil else { return }
        // Past the end nobody knows how long it takes, and the next reminder sets it again. Without a time limit there are none.
        let end = engine.status == .overtime ? Date.now + 3600 : engine.endsAt ?? .now + 4 * 3600
        if wanted, let shownUntil, abs(end.timeIntervalSince(shownUntil)) < 60 { return }
        shownUntil = wanted ? end : nil
        let previous = latest
        latest = Task {
            await previous?.value      // keep the order, or a slow "clear" could undo the next "set"
            if wanted {
                await call(Self.setStatus(prefs.slackText, prefs.slackEmoji, until: end))
                if prefs.slackSnoozes { await call(Self.snooze(minutes: max(1, Int((end.timeIntervalSinceNow / 60).rounded(.up))))) }
            } else {
                await call(Self.setStatus("", "", until: nil))
                if prefs.slackSnoozes { await call(Self.endSnooze) }
            }
        }
    }

    func save(token: String) async {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.hasPrefix("xoxp-") else {
            status = "That is not a user token. It starts with “xoxp-”."
            return
        }
        guard Keychain.write(token) else {
            status = "Could not save the token in your keychain."
            return
        }
        hasToken = true
        await test()
    }

    func removeToken() {
        Keychain.delete()
        hasToken = false
        status = nil
    }

    func test() async {
        if await call(Self.request("auth.test", [:])) { status = "Connected." }
    }

    #if DEBUG
    /// For the checks: requests go here and nowhere else, and the keychain is left alone.
    @ObservationIgnored private var pretend: ((URLRequest) -> Void)?
    func pretend(_ receive: ((URLRequest) -> Void)?) {
        pretend = receive
        hasToken = receive != nil || Keychain.read() != nil
    }
    #endif

    @discardableResult
    private func call(_ request: URLRequest) async -> Bool {
        #if DEBUG
        if let pretend { pretend(request); return true }
        #endif
        guard let token = Keychain.read() else { return false }
        var request = request
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let reply = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            if reply?["ok"] as? Bool == true { return true }
            let reason = reply?["error"] as? String ?? "unknown error"
            if reason == "snooze_not_active" { return true }
            status = reason == "missing_scope" ? "Slack says the token is missing a permission. It needs users.profile:write and dnd:write." : "Slack answered: \(reason)."
        } catch {
            status = "Could not reach Slack: \(error.localizedDescription)"
        }
        return false
    }

    // MARK: Requests

    static func setStatus(_ text: String, _ emoji: String, until end: Date?) -> URLRequest {
        // Slack clears it by itself at the end, even if this Mac is off by then.
        let profile: [String: Any] = ["status_text": String(text.prefix(100)), "status_emoji": emoji, "status_expiration": end.map { Int($0.timeIntervalSince1970) } ?? 0]
        let json = (try? JSONSerialization.data(withJSONObject: profile, options: .sortedKeys)) ?? Data()
        return request("users.profile.set", ["profile": String(decoding: json, as: UTF8.self)])
    }

    static func snooze(minutes: Int) -> URLRequest { request("dnd.setSnooze", ["num_minutes": String(minutes)]) }
    static var endSnooze: URLRequest { request("dnd.endSnooze", [:]) }

    /// Form-encoded, the one format every Slack method accepts.
    static func request(_ method: String, _ fields: [String: String]) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://slack.com/api/\(method)")!, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        request.httpBody = Data(fields.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }.joined(separator: "&").utf8)
        return request
    }
}

private enum Keychain {
    private static var item: [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: "app.stint.mac", kSecAttrAccount: "slack-token"] }

    static func read() -> String? {
        var query = item
        query[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func write(_ token: String) -> Bool {
        delete()
        var query = item
        query[kSecValueData] = Data(token.utf8)
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    static func delete() { SecItemDelete(item as CFDictionary) }
}
