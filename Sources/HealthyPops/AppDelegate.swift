import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let scheduler = ReminderScheduler()
    private let pill = ReminderPanelController()
    private let overlay = BreakOverlayController()
    private let toasts = NudgeToastController()
    private let settingsWindow = SettingsWindowController()
    private let updater = Updater()
    private let store = ReminderStore.shared

    private var statusItem: NSStatusItem!
    private var activity: NSObjectProtocol?
    private var updateTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Keep the 1s timer accurate; App Nap would otherwise throttle a background accessory app.
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep],
            reason: "Tracking screen time for reminders"
        )

        setUpStatusItem()
        wire()
        observeSystemEvents()
        scheduler.start()
        refreshStatusItem()

        if !AppSettings.shared.hasCompletedSetup { settingsWindow.show() }

        updater.onAvailableChange = { [weak self] in self?.refreshStatusItem() }
        updater.checkInBackgroundIfDue()
        let t = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in self?.updater.checkInBackgroundIfDue() }
        RunLoop.main.add(t, forMode: .common)
        updateTimer = t
    }

    /// Reopening the app (Finder, Spotlight, `open`) shows settings, since there's no other window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsWindow.show()
        return false
    }

    // MARK: - Wiring

    private func wire() {
        scheduler.reminders = { ReminderStore.shared.enabled }
        scheduler.callCheck = { CallDetector.isInCall() }
        scheduler.onToastDue = { [weak self] r in self?.toasts.show(r) }

        store.onChange = { [weak self] id in
            guard let self else { return }
            scheduler.reminderChanged(id)
            // Disabled, deleted or switched to overlay: drop its toast.
            if store.reminder(id: id).map({ !$0.enabled || $0.mode != .toast }) ?? true { toasts.hide(id: id) }
        }
        AppSettings.shared.onChange = { [weak self] in self?.refreshStatusItem() }

        pill.onStartNow = { [weak self] in self?.scheduler.startOverlayNow() }
        pill.onSnooze = { [weak self] s in self?.scheduler.snooze(s) }

        overlay.onAdjustingChange = { [weak self] held in self?.scheduler.holdOverlay(held) }
        overlay.onDurationApply = { [weak self] s in self?.scheduler.setOverlayLength(s) }
        overlay.onDone = { r in DoneLog.add(for: r.id) }
        routeOverlayToScheduler()
        toasts.onDone = { r in DoneLog.add(for: r.id) }

        settingsWindow.actions = SettingsActions(
            preview: { [weak self] r in self?.preview(r) },
            checkForUpdates: { [weak self] in self?.updater.checkInteractively() },
            finishSetup: { AppSettings.shared.hasCompletedSetup = true }
        )
        settingsWindow.onFocusChange = { [weak self] focused in self?.scheduler.uiHold = focused }

        scheduler.onPhaseChange = { [weak self] old, new in
            guard let self else { return }
            if case .warning = new {} else { pill.hide() }
            if new != .idle { toasts.hideAll() }   // the pill and overlay take the same spot
            if case .overlay = old {
                overlay.hide()
                NSSound(named: "Glass")?.play()
            }
        }

        scheduler.onTick = { [weak self] in
            guard let self else { return }
            switch scheduler.phase {
            case .warning:
                if let r = scheduler.activeReminder {
                    pill.show(r, remaining: scheduler.remaining(r),
                              total: TimeInterval(AppSettings.shared.earlyWarningSeconds))
                }
            case .overlay:
                if let r = scheduler.activeReminder {
                    overlay.show(r)
                    overlay.update(remaining: scheduler.overlayRemaining, total: scheduler.overlayTotal)
                }
            case .idle:
                if scheduler.inCall { toasts.hideAll() }
            }
            refreshStatusItem()
        }
    }

    private func routeOverlayToScheduler() {
        overlay.onSkip = { [weak self] in self?.scheduler.endOverlay() }
        overlay.onFinishAfterDone = { [weak self] in self?.scheduler.endOverlay() }
    }

    /// "Show now" from settings or the editor's Preview.
    private func preview(_ r: Reminder) {
        if r.mode == .toast {
            toasts.show(r)
        } else if !scheduler.isPaused, r.enabled, store.reminder(id: r.id) == r {
            scheduler.showNow(r)
        } else if !overlay.isVisible {
            // Unsaved draft, disabled or paused: not the scheduler's business, so show a short demo.
            overlay.show(r)
            overlay.update(remaining: TimeInterval(r.overlaySeconds), total: TimeInterval(r.overlaySeconds))
            let close: () -> Void = { [weak self] in
                guard let self, overlay.isVisible else { return }
                overlay.hide()
                routeOverlayToScheduler()
            }
            overlay.onSkip = close
            overlay.onFinishAfterDone = close
            DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: close)
        }
    }

    private func observeSystemEvents() {
        let ws = NSWorkspace.shared.notificationCenter
        let pairs: [(NSNotification.Name, NSNotification.Name, String)] = [
            (NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification, "sleep"),
            (NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification, "display"),
            (NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification, "session"),
        ]
        for (down, up, reason) in pairs {
            ws.addObserver(forName: down, object: nil, queue: .main) { [weak self] _ in self?.scheduler.suspend(reason) }
            ws.addObserver(forName: up, object: nil, queue: .main) { [weak self] _ in self?.scheduler.unsuspend(reason) }
        }

        let dnc = DistributedNotificationCenter.default()
        let distributed: [(String, String, String)] = [
            ("com.apple.screenIsLocked", "com.apple.screenIsUnlocked", "lock"),
            ("com.apple.screensaver.didstart", "com.apple.screensaver.didstop", "screensaver"),
        ]
        for (down, up, reason) in distributed {
            dnc.addObserver(forName: .init(down), object: nil, queue: .main) { [weak self] _ in self?.scheduler.suspend(reason) }
            dnc.addObserver(forName: .init(up), object: nil, queue: .main) { [weak self] _ in self?.scheduler.unsuspend(reason) }
        }
    }

    // MARK: - Status item

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    /// Text only: the time to the next reminder, or a word for the current state.
    private func refreshStatusItem() {
        guard let button = statusItem?.button else { return }
        let title: String
        if scheduler.isPaused {
            title = "Paused"
        } else {
            switch scheduler.phase {
            case .overlay:
                title = "\(Int(scheduler.overlayRemaining.rounded(.up)))s"
            case .warning:
                title = scheduler.activeReminder.map { formatClock(scheduler.remaining($0)) } ?? ""
            case .idle where scheduler.inCall:
                title = "In call"
            case .idle:
                title = scheduler.next().map { Self.short($0.1) } ?? "Off"
            }
        }
        button.title = updater.available == nil ? title : "\(title) •"
        button.setAccessibilityLabel("Healthy Pops: \(statusDescription())")
    }

    private static func short(_ r: TimeInterval) -> String {
        r >= 60 ? "\(Int((r / 60).rounded(.up)))m" : "\(Int(r.rounded(.up)))s"
    }

    private func statusDescription() -> String {
        if let until = scheduler.pausedUntil {
            return "Paused until \(until.formatted(date: .omitted, time: .shortened))"
        }
        if scheduler.isSuspended { return "Away – timers reset" }
        if let r = scheduler.activeReminder {
            if case .overlay = scheduler.phase { return "\(r.displayTitle) in progress" }
            return "\(r.displayTitle) starting…"
        }
        if scheduler.inCall { return "In a call. Reminders will wait." }
        guard let (r, left) = scheduler.next() else { return "All reminders are off" }
        let when = left >= 60 ? "\(Int((left / 60).rounded(.up))) min" : "\(Int(left.rounded(.up))) sec"
        return "Next: \(r.displayTitle) in \(when)"
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let status = NSMenuItem(title: statusDescription(), action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())

        if scheduler.isPaused {
            menu.addItem(item("Resume", #selector(resume)))
        } else {
            let pauseMenu = NSMenu()
            for (title, minutes) in [("30 Minutes", 30), ("1 Hour", 60), ("2 Hours", 120)] {
                let i = item(title, #selector(pauseFor(_:)))
                i.tag = minutes
                pauseMenu.addItem(i)
            }
            pauseMenu.addItem(item("Until Tomorrow", #selector(pauseUntilTomorrow)))
            let pause = NSMenuItem(title: "Pause", action: nil, keyEquivalent: "")
            pause.submenu = pauseMenu
            menu.addItem(pause)
        }
        menu.addItem(item("Settings…", #selector(openSettings), key: ","))
        if let release = updater.available {
            menu.addItem(item("Update to \(release.version)…", #selector(installUpdate)))
        } else {
            menu.addItem(item("Check for Updates…", #selector(checkForUpdates)))
        }
        menu.addItem(.separator())
        menu.addItem(item("Quit Healthy Pops", #selector(quit), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    @objc private func openSettings() { settingsWindow.show() }
    @objc private func checkForUpdates() { updater.checkInteractively() }
    @objc private func installUpdate() {
        if let release = updater.available { updater.offerInstall(release) }
    }
    @objc private func resume() { scheduler.resume() }

    @objc private func pauseFor(_ sender: NSMenuItem) {
        scheduler.pause(until: Date().addingTimeInterval(TimeInterval(sender.tag * 60)))
    }

    @objc private func pauseUntilTomorrow() {
        let cal = Calendar.current
        let tomorrow = cal.startOfDay(for: cal.date(byAdding: .day, value: 1, to: Date())!)
        scheduler.pause(until: tomorrow)
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
