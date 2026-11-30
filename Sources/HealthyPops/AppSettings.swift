import Foundation

/// App-wide settings that apply to every reminder.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    static let earlyWarningRange = 3...30
    static let idleResetRange = 1...30

    /// Heads-up pill before every overlay reminder.
    @Published var earlyWarning: Bool { didSet { save(earlyWarning, "earlyWarning") } }
    @Published var earlyWarningSeconds: Int { didSet { save(earlyWarningSeconds, "earlyWarningSeconds") } }
    @Published var holdDuringCalls: Bool { didSet { save(holdDuringCalls, "holdDuringCalls") } }
    /// Minutes without keyboard/mouse input that count as a rest and start every timer over.
    @Published var idleResetMinutes: Int { didSet { save(idleResetMinutes, "idleResetMinutes") } }
    @Published var autoCheckUpdates: Bool { didSet { save(autoCheckUpdates, "autoCheckUpdates") } }
    @Published var hasCompletedSetup: Bool { didSet { save(hasCompletedSetup, "hasCompletedSetup") } }

    var onChange: (() -> Void)?

    private init() {
        let d = UserDefaults.standard
        earlyWarning = d.object(forKey: "earlyWarning") as? Bool ?? true
        earlyWarningSeconds = Reminder.clamp(d.object(forKey: "earlyWarningSeconds") as? Int ?? 5, Self.earlyWarningRange)
        holdDuringCalls = d.object(forKey: "holdDuringCalls") as? Bool ?? true
        idleResetMinutes = Reminder.clamp(d.object(forKey: "idleResetMinutes") as? Int ?? 5, Self.idleResetRange)
        autoCheckUpdates = d.object(forKey: "autoCheckUpdates") as? Bool ?? true
        hasCompletedSetup = d.bool(forKey: "hasCompletedSetup")
    }

    private func save(_ value: Any, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
        onChange?()
    }
}
