import Foundation

/// How many times each reminder was marked done today. Counts start over each calendar day.
enum DoneLog {
    private static let countsKey = "doneCounts"
    private static let dayKey = "doneDay"

    static func count(for id: UUID) -> Int {
        counts()[id.uuidString] ?? 0
    }

    @discardableResult
    static func add(for id: UUID) -> Int {
        let n = count(for: id) + 1
        set(n, for: id)
        return n
    }

    static func set(_ value: Int, for id: UUID) {
        var all = counts()
        all[id.uuidString] = value
        store(all)
    }

    static func forget(_ id: UUID) {
        var all = counts()
        all.removeValue(forKey: id.uuidString)
        store(all)
    }

    private static func counts() -> [String: Int] {
        let d = UserDefaults.standard
        guard d.string(forKey: dayKey) == dayStamp() else { return [:] }
        return d.dictionary(forKey: countsKey) as? [String: Int] ?? [:]
    }

    private static func store(_ all: [String: Int]) {
        UserDefaults.standard.set(dayStamp(), forKey: dayKey)
        UserDefaults.standard.set(all, forKey: countsKey)
    }

    static func dayStamp(_ date: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
