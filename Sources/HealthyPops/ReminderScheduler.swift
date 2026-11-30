import CoreGraphics
import Foundation

/// Counts real screen time for every enabled reminder and decides when each one shows.
///
/// All reminders follow the same rules:
///   - time only counts while the user is at the machine
///   - locking, sleeping, the screensaver, or `idleResetMinutes` without input start every timer over
///   - nothing shows during a call (if enabled) or while the settings window is focused; time keeps counting
///   - a toast-mode reminder shows a toast when due
///   - an overlay-mode reminder shows the early-warning pill first (if enabled), then the overlay.
///     Only one overlay at a time; toasts wait while an overlay is showing or about to.
final class ReminderScheduler {
    enum Phase: Equatable {
        case idle
        case warning(UUID)   // early-warning pill for an overlay reminder
        case overlay(UUID)   // full-screen overlay showing

        var reminderID: UUID? {
            switch self {
            case .idle: return nil
            case .warning(let id), .overlay(let id): return id
            }
        }
    }

    // MARK: Inputs

    var reminders: () -> [Reminder] = { [] }
    /// Returns true while the user is in a call / presenting (mic, camera or screen share).
    var callCheck: (() -> Bool)?
    /// Set while the app's own UI (settings) has focus: keep counting, show nothing.
    var uiHold = false

    // MARK: Outputs

    var onToastDue: ((Reminder) -> Void)?
    var onPhaseChange: ((Phase, Phase) -> Void)?
    var onTick: (() -> Void)?

    // MARK: State

    private(set) var phase: Phase = .idle {
        didSet {
            guard phase != oldValue else { return }
            Self.debugLog("phase \(oldValue) -> \(phase)")
            onPhaseChange?(oldValue, phase)
        }
    }
    private(set) var elapsed: [UUID: TimeInterval] = [:]
    private(set) var overlayRemaining: TimeInterval = 0
    private(set) var overlayTotal: TimeInterval = 0
    /// Overlay countdown frozen while the user adjusts its length.
    private(set) var overlayHeld = false
    private(set) var pausedUntil: Date?
    private(set) var inCall = false

    /// Started by the user (preview / start now): a call doesn't cancel it.
    private var manualOverlay = false
    /// Quiet seconds after an overlay ends, so the next popup doesn't land on top of it.
    private var cooldown: TimeInterval = 0
    private var suspendReasons = Set<String>()
    private var lastTick = Date()
    private var timer: Timer?

    private let afterCallGrace: TimeInterval = 15
    /// Toasts don't show this close to an overlay; they come after it instead.
    private let toastQuietBeforeOverlay: TimeInterval = 10

    static let debug = ProcessInfo.processInfo.environment["HEALTHYPOPS_DEBUG"] != nil
    /// Length of a reminder "minute" (shortened in debug runs so every flow can be checked quickly).
    let minute: TimeInterval = debug ? 3 : 60

    var isPaused: Bool { pausedUntil != nil }
    var isSuspended: Bool { !suspendReasons.isEmpty }

    private var settings: AppSettings { .shared }
    private var warningLead: TimeInterval { settings.earlyWarning ? TimeInterval(settings.earlyWarningSeconds) : 0 }
    private var idleReset: TimeInterval { Self.debug ? 45 : TimeInterval(settings.idleResetMinutes * 60) }

    func interval(_ r: Reminder) -> TimeInterval { TimeInterval(r.intervalMinutes) * minute }
    func remaining(_ r: Reminder) -> TimeInterval { max(0, interval(r) - elapsed[r.id, default: 0]) }

    /// The enabled reminder that shows next, with its time left.
    func next() -> (Reminder, TimeInterval)? {
        reminders().map { ($0, remaining($0)) }.min { $0.1 < $1.1 }
    }

    var activeReminder: Reminder? {
        phase.reminderID.flatMap { id in reminders().first { $0.id == id } }
    }

    func start() {
        Self.debugLog("started")
        lastTick = Date()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: - Actions

    /// Show a reminder right away (from settings, or "start now" on the pill).
    func showNow(_ r: Reminder) {
        guard !isPaused else { return }
        if r.mode == .overlay {
            startOverlay(r, manual: true)
        } else {
            elapsed[r.id] = 0
            onToastDue?(r)
        }
    }

    func startOverlayNow() {
        guard case .warning = phase, let r = activeReminder else { return }
        startOverlay(r, manual: true)
    }

    /// Ends the overlay early (Skip / Esc / Done).
    func endOverlay() {
        guard case .overlay(let id) = phase else { return }
        finishOverlay(id)
    }

    func holdOverlay(_ held: Bool) {
        overlayHeld = held
        onTick?()
    }

    /// New overlay length from the dial: restarts the running overlay with it.
    func setOverlayLength(_ seconds: Int) {
        overlayHeld = false
        guard case .overlay(let id) = phase, var r = ReminderStore.shared.reminder(id: id) else { return }
        r.overlaySeconds = seconds
        r = r.clamped()
        overlayRemaining = TimeInterval(r.overlaySeconds)
        overlayTotal = overlayRemaining
        ReminderStore.shared.upsert(r)
        onTick?()
    }

    /// Push the reminder in the warning pill back by `seconds`.
    func snooze(_ seconds: TimeInterval) {
        guard case .warning(let id) = phase, let r = activeReminder else { return }
        elapsed[id] = max(0, interval(r) - seconds)
        phase = .idle
        onTick?()
    }

    /// A reminder was added, edited, toggled or removed: its timer starts over.
    func reminderChanged(_ id: UUID) {
        elapsed[id] = 0
        if phase.reminderID == id {
            let r = ReminderStore.shared.reminder(id: id)
            // Keep a running overlay going if only its look/length changed.
            if case .overlay = phase, let r, r.enabled, r.mode == .overlay { return }
            phase = .idle
            overlayHeld = false
        }
        onTick?()
    }

    func resetAll() {
        elapsed.removeAll()
        overlayRemaining = 0
        overlayHeld = false
        manualOverlay = false
        phase = .idle
        onTick?()
    }

    func pause(until date: Date) {
        pausedUntil = date
        resetAll()
    }

    func resume() {
        pausedUntil = nil
        lastTick = Date()
        resetAll()
    }

    /// Stop counting (lock, sleep, ...) and start every timer over.
    func suspend(_ reason: String) {
        suspendReasons.insert(reason)
        resetAll()
    }

    func unsuspend(_ reason: String) {
        guard suspendReasons.remove(reason) != nil, !isSuspended else { return }
        lastTick = Date()
        resetAll()
    }

    // MARK: - Internals

    private func startOverlay(_ r: Reminder, manual: Bool) {
        manualOverlay = manual
        overlayHeld = false
        overlayTotal = TimeInterval(r.overlaySeconds)
        overlayRemaining = overlayTotal
        // Re-entering .overlay for a different reminder while one is showing: end it cleanly first.
        if case .overlay(let current) = phase, current != r.id { finishOverlay(current) }
        phase = .overlay(r.id)
        onTick?()
    }

    private func finishOverlay(_ id: UUID) {
        elapsed[id] = 0
        overlayRemaining = 0
        overlayHeld = false
        manualOverlay = false
        cooldown = 3
        phase = .idle
        onTick?()
    }

    // MARK: - Tick

    private func tick() {
        let now = Date()
        // Cap the delta so a missed wake/unlock notification can't count a long gap as usage.
        let dt = min(max(now.timeIntervalSince(lastTick), 0), 2)
        lastTick = now
        defer { onTick?() }

        if let until = pausedUntil {
            if now >= until { resume() }
            return
        }

        if isSuspended {
            // Safety net in case an "unlocked"/"woke" notification was missed.
            if Self.idleSeconds() < 2, !Self.isScreenLocked() {
                suspendReasons.removeAll()
                resetAll()
            }
            return
        }

        let all = reminders()
        // The active reminder was disabled or deleted elsewhere.
        if let id = phase.reminderID, !all.contains(where: { $0.id == id }) {
            phase = .idle
        }

        let callHeld = settings.holdDuringCalls && (callCheck?() ?? false)
        if callHeld != inCall {
            inCall = callHeld
            // Call ended: give a moment to hang up before an overdue overlay shows.
            if !callHeld {
                for r in all where r.mode == .overlay && remaining(r) < afterCallGrace {
                    elapsed[r.id] = interval(r) - afterCallGrace
                }
            }
        }
        let held = callHeld || uiHold

        if case .overlay(let id) = phase {
            for r in all where r.id != id { elapsed[r.id, default: 0] += dt }
            if held, !manualOverlay {
                // A call started (e.g. joining a meeting): get out of the way, offer it again later.
                overlayRemaining = 0
                overlayHeld = false
                phase = .idle
                return
            }
            guard !overlayHeld else { return }
            overlayRemaining -= dt
            if overlayRemaining <= 0 { finishOverlay(id) }
            return
        }

        let idle = Self.idleSeconds()
        // In a call the user is watching the screen even without typing, so no idle reset.
        if idle >= idleReset, !held {
            if !elapsed.isEmpty || phase != .idle {
                Self.debugLog("idle \(Int(idle))s: all timers reset")
                resetAll()
            }
            return
        }

        for r in all { elapsed[r.id, default: 0] += dt }

        if held {
            if case .warning = phase { phase = .idle }
            return
        }
        if cooldown > 0 { cooldown -= dt; return }

        let overlays = all.filter { $0.mode == .overlay }
        if case .warning(let id) = phase, let r = overlays.first(where: { $0.id == id }) {
            if remaining(r) <= 0 { startOverlay(r, manual: false) }
            return
        } else if case .warning = phase {
            phase = .idle   // switched to toast mode meanwhile
        }

        // Soonest overlay that is in its warning window (or overdue).
        if let (r, left) = overlays.map({ ($0, remaining($0)) }).min(by: { $0.1 < $1.1 }), left <= warningLead {
            if warningLead > 0 {
                // An overdue one (e.g. after another overlay) still gets the full heads-up.
                if left < warningLead { elapsed[r.id] = interval(r) - warningLead }
                phase = .warning(r.id)
            } else {
                startOverlay(r, manual: false)
            }
            return
        }

        let overlaySoon = overlays.contains { remaining($0) <= warningLead + toastQuietBeforeOverlay }
        guard !overlaySoon else { return }
        for r in all where r.mode == .toast && remaining(r) <= 0 {
            elapsed[r.id] = 0
            Self.debugLog("toast \(r.title)")
            onToastDue?(r)
        }
    }

    // MARK: - System state helpers

    private static let debugStart = Date()

    /// Timeline log for HEALTHYPOPS_DEBUG runs; silent otherwise.
    static func debugLog(_ message: @autoclosure () -> String) {
        guard debug else { return }
        print(String(format: "[%5.1fs] ", Date().timeIntervalSince(debugStart)) + message())
        fflush(stdout)
    }

    static func idleSeconds() -> TimeInterval {
        guard let anyInput = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    static func isScreenLocked() -> Bool {
        guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (dict["CGSSessionScreenIsLocked"] as? Bool) ?? false
    }
}
