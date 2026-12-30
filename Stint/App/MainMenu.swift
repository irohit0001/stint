import AppKit

enum MainMenu {
    static func make() -> NSMenu {
        let bar = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let menu = NSMenu(title: title)
            menu.items = items
            let holder = NSMenuItem()
            holder.submenu = menu
            bar.addItem(holder)
            return menu
        }

        _ = add("Stint", [
            item("About Stint", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            .separator(),
            item("Settings…", #selector(AppDelegate.showSettings), ","),
            .separator(),
            item("Hide Stint", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item("Quit Stint", #selector(NSApplication.terminate(_:)), "q"),
        ])
        _ = add("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
        ])
        _ = add("Timer", timerItems())
        _ = add("View", [
            item("Timer", #selector(AppDelegate.showTimer), "1"),
            item("Day", #selector(AppDelegate.showDay), "2"),
            item("History", #selector(AppDelegate.showHistory), "3"),
            item("Statistics", #selector(AppDelegate.showStatistics), "4"),
            item(Page.goals.name, #selector(AppDelegate.showGoals), "5"),
            .separator(),
            item("Show Sidebar", #selector(NSSplitViewController.toggleSidebar(_:)), "s", [.command, .control]),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])
        NSApp.windowsMenu = add("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:))),
            item("Close", #selector(NSWindow.performClose(_:)), "w"),
        ])
        return bar
    }

    /// Shared by the Timer menu and the menu bar item's right-click menu.
    static func timerItems() -> [NSMenuItem] {
        [
            item("Start Focus", #selector(AppDelegate.toggleTimer), "\r"),
            item("Add 5 Minutes", #selector(AppDelegate.extendTimer), "="),
            item("Remove Time Limit", #selector(AppDelegate.removeLimit)),
            item("Skip Break", #selector(AppDelegate.skipPhase), "k"),
            item("Stop", #selector(AppDelegate.stopTimer), "."),
            .separator(),
            item("Take a Break Now", #selector(AppDelegate.startBreak), "b"),
            .separator(),
            item("Focus with No Time Limit", #selector(AppDelegate.startOpenFocus), "\r", [.command, .shift]),
            item("Break with No Time Limit", #selector(AppDelegate.startOpenBreak), "b", [.command, .shift]),
        ]
    }

    static func item(_ title: String, _ action: Selector, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }
}
