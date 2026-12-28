import AppKit

/// Reads and changes the open tab in a browser, using the same Apple Events AppleScript sends
/// but without loading AppleScript. Safe to call off the main thread.
nonisolated struct Browser: Hashable, Sendable {
    enum Family: Sendable { case safari, chromium }

    let id: String
    let name: String
    let family: Family

    static let known: [Browser] = [
        .init(id: "com.apple.Safari", name: "Safari", family: .safari),
        .init(id: "com.apple.SafariTechnologyPreview", name: "Safari Technology Preview", family: .safari),
        .init(id: "com.google.Chrome", name: "Google Chrome", family: .chromium),
        .init(id: "com.microsoft.edgemac", name: "Microsoft Edge", family: .chromium),
        .init(id: "com.brave.Browser", name: "Brave", family: .chromium),
        .init(id: "company.thebrowser.Browser", name: "Arc", family: .chromium),
        .init(id: "com.vivaldi.Vivaldi", name: "Vivaldi", family: .chromium),
        .init(id: "com.operasoftware.Opera", name: "Opera", family: .chromium),
        .init(id: "org.chromium.Chromium", name: "Chromium", family: .chromium),
    ]

    static func with(_ id: String?) -> Browser? {
        #if DEBUG
        if let pretend, pretend.id == id { return pretend }
        #endif
        return known.first { $0.id == id }
    }

    #if DEBUG
    /// Lets the checks play the browser themselves.
    nonisolated(unsafe) static var pretend: Browser?
    #endif

    enum Permission: Sendable { case allowed, denied, notAsked, notRunning }

    struct Failure: Error { var code: Int }

    // MARK: Permission

    /// With `asking`, macOS shows its own question and this waits for the answer, so never call it on the main thread.
    func permission(asking: Bool) -> Permission {
        let target = NSAppleEventDescriptor(bundleIdentifier: id)
        switch AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, asking) {
        case noErr: return .allowed
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(errAEEventWouldRequireUserConsent): return .notAsked
        default: return .notRunning
        }
    }

    // MARK: Tabs

    /// The address of the tab in front, or nil if no window is open.
    func frontAddress() throws -> String? { try get(address(ofTab: frontTab)).stringValue }

    func openInFrontTab(_ address: String) throws { try set(self.address(ofTab: frontTab), to: address) }

    /// Every open tab as (window, tab, address), numbered from 1.
    func allTabs() throws -> [(window: Int, tab: Int, address: String)] {
        let everyTab = element(tabClass, at: every, of: element(code("cwin"), at: every, of: .null()))
        let windows = try get(address(ofTab: everyTab))
        guard windows.numberOfItems > 0 else { return [] }
        return (1...windows.numberOfItems).flatMap { window -> [(Int, Int, String)] in
            guard let tabs = windows.atIndex(window), tabs.numberOfItems > 0 else { return [] }
            return (1...tabs.numberOfItems).compactMap { tab in tabs.atIndex(tab)?.stringValue.map { (window, tab, $0) } }
        }
    }

    func address(window: Int, tab: Int) throws -> String? { try get(address(ofTab: place(window, tab))).stringValue }

    func open(_ address: String, window: Int, tab: Int) throws { try set(self.address(ofTab: place(window, tab)), to: address) }

    // MARK: Apple Events

    private var tabClass: OSType { code(family == .safari ? "bTab" : "CrTb") }

    private var frontTab: NSAppleEventDescriptor {
        property(family == .safari ? "cTab" : "acTa", of: element(code("cwin"), at: .init(int32: 1), of: .null()))
    }

    private func place(_ window: Int, _ tab: Int) -> NSAppleEventDescriptor {
        element(tabClass, at: .init(int32: Int32(tab)), of: element(code("cwin"), at: .init(int32: Int32(window)), of: .null()))
    }

    private func address(ofTab tab: NSAppleEventDescriptor) -> NSAppleEventDescriptor { property(family == .safari ? "pURL" : "URL ", of: tab) }

    private var every: NSAppleEventDescriptor {
        withUnsafeBytes(of: OSType(kAEAll)) { NSAppleEventDescriptor(descriptorType: DescType(typeAbsoluteOrdinal), data: Data($0))! }
    }

    private func property(_ name: String, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        specifier(OSType(cProperty), form: OSType(formPropertyID), key: .init(typeCode: code(name)), of: container)
    }

    private func element(_ type: OSType, at position: NSAppleEventDescriptor, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        specifier(type, form: OSType(formAbsolutePosition), key: position, of: container)
    }

    private func specifier(_ type: OSType, form: OSType, key: NSAppleEventDescriptor, of container: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(.init(typeCode: type), forKeyword: AEKeyword(keyAEDesiredClass))
        record.setDescriptor(container, forKeyword: AEKeyword(keyAEContainer))
        record.setDescriptor(.init(enumCode: form), forKeyword: AEKeyword(keyAEKeyForm))
        record.setDescriptor(key, forKeyword: AEKeyword(keyAEKeyData))
        return record.coerce(toDescriptorType: DescType(typeObjectSpecifier)) ?? record
    }

    private func get(_ object: NSAppleEventDescriptor) throws -> NSAppleEventDescriptor {
        let event = self.event(kAEGetData)
        event.setParam(object, forKeyword: AEKeyword(keyDirectObject))
        return try send(event)
    }

    private func set(_ object: NSAppleEventDescriptor, to text: String) throws {
        let event = self.event(kAESetData)
        event.setParam(object, forKeyword: AEKeyword(keyDirectObject))
        event.setParam(.init(string: text), forKeyword: AEKeyword(keyAEData))
        _ = try send(event)
    }

    private func event(_ id: OSType) -> NSAppleEventDescriptor {
        .appleEvent(withEventClass: AEEventClass(kAECoreSuite), eventID: AEEventID(id), targetDescriptor: .init(bundleIdentifier: self.id),
                    returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
    }

    /// Never shows a permission question from here: that only happens from Settings, when asked for.
    private func send(_ event: NSAppleEventDescriptor) throws -> NSAppleEventDescriptor {
        let quietly = NSAppleEventDescriptor.SendOptions(rawValue: UInt(kAEDoNotPromptForUserConsent))
        let reply = try event.sendEvent(options: [.waitForReply, .neverInteract, quietly], timeout: 2)
        if let error = reply.paramDescriptor(forKeyword: AEKeyword(keyErrorNumber))?.int32Value, error != 0 { throw Failure(code: Int(error)) }
        return reply.paramDescriptor(forKeyword: AEKeyword(keyDirectObject)) ?? .null()
    }

    private func code(_ text: String) -> OSType { text.utf8.reduce(0) { $0 << 8 | OSType($1) } }
}
