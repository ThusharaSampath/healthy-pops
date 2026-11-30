import Foundation

/// Every reminder, built-in and custom, saved as JSON in UserDefaults.
final class ReminderStore: ObservableObject {
    static let shared = ReminderStore()
    private static let key = "reminders.v2"

    @Published private(set) var reminders: [Reminder] = []
    /// Called with the id of a reminder that was added, changed or removed.
    var onChange: ((UUID) -> Void)?

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([Reminder].self, from: data) {
            reminders = saved.map { $0.clamped() }
        } else {
            reminders = LegacyMigration.run()
            save()
        }
        // Untouched eye break text from 1.4.1 gets the new default lines.
        if let i = reminders.firstIndex(where: { $0.builtIn == "eyes" && $0.messages == Reminder.oldEyeMessages }) {
            reminders[i].messages = Reminder.eyeMessages
            save()
        }
        // A built-in that went missing (bad data) comes back with its defaults.
        for (i, key) in Reminder.builtInKeys.enumerated() where !reminders.contains(where: { $0.builtIn == key }) {
            if let r = Reminder.builtInDefault(key) {
                reminders.insert(r, at: min(i, reminders.count))
                save()
            }
        }
    }

    var enabled: [Reminder] { reminders.filter(\.enabled) }

    func reminder(id: UUID) -> Reminder? { reminders.first { $0.id == id } }

    func upsert(_ reminder: Reminder) {
        let r = reminder.clamped()
        if let i = reminders.firstIndex(where: { $0.id == r.id }) {
            guard reminders[i] != r else { return }
            reminders[i] = r
        } else {
            reminders.append(r)
        }
        save()
        onChange?(r.id)
    }

    /// Built-ins can't be deleted, only switched off or reset.
    func remove(id: UUID) {
        guard let r = reminder(id: id), !r.isBuiltIn else { return }
        reminders.removeAll { $0.id == id }
        DoneLog.forget(id)
        save()
        onChange?(id)
    }

    func resetToDefault(id: UUID) {
        guard let r = reminder(id: id), let key = r.builtIn, var fresh = Reminder.builtInDefault(key) else { return }
        fresh.id = r.id   // keep the id so today's done count stays attached
        upsert(fresh)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(reminders) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

/// One-time move from the 1.x settings (separate eye/water/posture keys + `customPopups`).
private enum LegacyMigration {
    private struct OldCustomPopup: Decodable {
        var title: String
        var message: String
        var symbol: String
        var colorIndex: Int
        var intervalMinutes: Int
        var enabled: Bool?
    }

    static func run() -> [Reminder] {
        let d = UserDefaults.standard
        var eyes = Reminder.builtInDefault("eyes")!
        var water = Reminder.builtInDefault("water")!
        var posture = Reminder.builtInDefault("posture")!

        func minutes(_ key: String) -> Int? {
            let v = d.double(forKey: key)
            return v > 0 ? Int((v / 60).rounded()) : nil
        }
        if let m = minutes("workInterval") { eyes.intervalMinutes = m }
        let breakSeconds = d.double(forKey: "breakDuration")
        if breakSeconds > 0 { eyes.overlaySeconds = Int(breakSeconds) }
        if let m = minutes("waterInterval") { water.intervalMinutes = m }
        if let m = minutes("postureInterval") { posture.intervalMinutes = m }
        if let on = d.object(forKey: "waterEnabled") as? Bool { water.enabled = on }
        if let on = d.object(forKey: "postureEnabled") as? Bool { posture.enabled = on }

        var result = [eyes, water, posture].map { $0.clamped() }

        if let data = d.data(forKey: "customPopups"),
           let old = try? JSONDecoder().decode([OldCustomPopup].self, from: data) {
            for p in old {
                result.append(Reminder(title: p.title, messages: [p.message], symbol: p.symbol,
                                       colorIndex: p.colorIndex, intervalMinutes: p.intervalMinutes,
                                       enabled: p.enabled ?? true).clamped())
            }
        }

        // Today's glasses of water carry over.
        if d.string(forKey: "waterDay") == DoneLog.dayStamp() {
            DoneLog.set(d.integer(forKey: "waterCount"), for: water.id)
        }

        for key in ["workInterval", "breakDuration", "waterInterval", "postureInterval", "waterEnabled",
                    "postureEnabled", "customPopups", "waterCount", "waterDay"] {
            d.removeObject(forKey: key)
        }
        return result
    }
}
