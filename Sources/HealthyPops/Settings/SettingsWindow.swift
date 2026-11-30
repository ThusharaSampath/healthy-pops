import AppKit
import SwiftUI

/// A normal macOS window for all settings. While it's open the app shows in the Dock and
/// Cmd-Tab so it can be found again; reminders are held while it has focus.
final class SettingsWindowController: NSObject, NSWindowDelegate {
    var actions = SettingsActions(preview: { _ in }, checkForUpdates: {}, finishSetup: {})
    /// true while the window is key (focused).
    var onFocusChange: ((Bool) -> Void)?

    private var window: NSWindow?

    func show() {
        if let window {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        var actions = self.actions
        let finish = actions.finishSetup
        actions.finishSetup = { [weak self] in
            finish()
            self?.window?.close()
        }
        let view = SettingsView(store: .shared, settings: .shared, actions: actions)
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = "Healthy Pops Settings"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 680, height: 720))
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        self.window = window

        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) { onFocusChange?(true) }
    func windowDidResignKey(_ notification: Notification) { onFocusChange?(false) }

    func windowWillClose(_ notification: Notification) {
        // Closing the first-run window counts as finishing setup.
        if !AppSettings.shared.hasCompletedSetup { AppSettings.shared.hasCompletedSetup = true }
        onFocusChange?(false)
        window = nil
        NSApp.setActivationPolicy(.accessory)
    }
}
