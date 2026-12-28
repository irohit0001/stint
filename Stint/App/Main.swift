import AppKit

@main enum Main {
    private static let delegate = AppDelegate()

    static func main() {
        // First of all, because the system may start Stint just to run a widget button.
        AppLink.perform = { AppModel.ready.perform($0) }
        NSApplication.shared.delegate = delegate
        NSApplication.shared.run()
    }
}
