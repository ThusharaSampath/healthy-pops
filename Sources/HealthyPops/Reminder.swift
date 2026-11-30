import Foundation
import SwiftUI

/// How a reminder appears: a small toast below the menu bar, or a full-screen overlay on every display.
enum ReminderMode: String, Codable, CaseIterable {
    case toast, overlay

    var label: String { self == .toast ? "Popup" : "Overlay" }
}

/// One reminder. Built-in and custom reminders share this type and every code path;
/// `builtIn` only says which defaults to restore and whether it can be deleted.
struct Reminder: Codable, Identifiable, Equatable {
    var id = UUID()
    var builtIn: String?
    var title: String
    /// One is picked at random each time (never the same one twice in a row).
    var messages: [String]
    var symbol: String
    var colorIndex: Int
    var intervalMinutes: Int
    var enabled = true
    var mode: ReminderMode = .toast
    var toastSeconds = 6
    var overlaySeconds = 20
    /// Shows a button that counts today's completions (e.g. glasses of water).
    var doneButton = false
    var doneLabel = "Done"
    /// Optional daily target shown next to the count ("3 of 8 today").
    var dailyGoal: Int?

    static let intervalRange = 5...240
    static let toastRange = 3...30
    static let overlayRange = 5...120

    var isBuiltIn: Bool { builtIn != nil }
    var colors: [Color] { Self.palettes[min(max(colorIndex, 0), Self.palettes.count - 1)].colors }
    var displayTitle: String {
        let t = title.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? "Your reminder" : t
    }
    var shownSeconds: Int { mode == .toast ? toastSeconds : overlaySeconds }

    var intervalLabel: String {
        intervalMinutes % 60 == 0 && intervalMinutes >= 60
            ? "every \(intervalMinutes / 60) h"
            : "every \(intervalMinutes) min"
    }

    /// Keeps every number inside its range (old data, hand-edited defaults).
    func clamped() -> Reminder {
        var r = self
        r.intervalMinutes = Self.clamp(r.intervalMinutes, Self.intervalRange)
        r.toastSeconds = Self.clamp(r.toastSeconds, Self.toastRange)
        r.overlaySeconds = Self.clamp(r.overlaySeconds, Self.overlayRange)
        r.colorIndex = Self.clamp(r.colorIndex, 0...(Self.palettes.count - 1))
        if let goal = r.dailyGoal, goal <= 0 { r.dailyGoal = nil }
        return r
    }

    static func clamp(_ v: Int, _ range: ClosedRange<Int>) -> Int { min(max(v, range.lowerBound), range.upperBound) }

    static func draft() -> Reminder {
        Reminder(title: "", messages: [""], symbol: symbols[0], colorIndex: 3, intervalMinutes: 30)
    }

    // Tolerant decoding: fields added later fall back to their defaults.
    init(id: UUID = UUID(), builtIn: String? = nil, title: String, messages: [String], symbol: String,
         colorIndex: Int, intervalMinutes: Int, enabled: Bool = true, mode: ReminderMode = .toast,
         toastSeconds: Int = 6, overlaySeconds: Int = 20, doneButton: Bool = false,
         doneLabel: String = "Done", dailyGoal: Int? = nil) {
        self.id = id; self.builtIn = builtIn; self.title = title; self.messages = messages
        self.symbol = symbol; self.colorIndex = colorIndex; self.intervalMinutes = intervalMinutes
        self.enabled = enabled; self.mode = mode; self.toastSeconds = toastSeconds
        self.overlaySeconds = overlaySeconds; self.doneButton = doneButton
        self.doneLabel = doneLabel; self.dailyGoal = dailyGoal
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Reminder.draft()
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        builtIn = try c.decodeIfPresent(String.self, forKey: .builtIn)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        messages = try c.decodeIfPresent([String].self, forKey: .messages) ?? [""]
        symbol = try c.decodeIfPresent(String.self, forKey: .symbol) ?? d.symbol
        colorIndex = try c.decodeIfPresent(Int.self, forKey: .colorIndex) ?? d.colorIndex
        intervalMinutes = try c.decodeIfPresent(Int.self, forKey: .intervalMinutes) ?? d.intervalMinutes
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        mode = try c.decodeIfPresent(ReminderMode.self, forKey: .mode) ?? .toast
        toastSeconds = try c.decodeIfPresent(Int.self, forKey: .toastSeconds) ?? d.toastSeconds
        overlaySeconds = try c.decodeIfPresent(Int.self, forKey: .overlaySeconds) ?? d.overlaySeconds
        doneButton = try c.decodeIfPresent(Bool.self, forKey: .doneButton) ?? false
        doneLabel = try c.decodeIfPresent(String.self, forKey: .doneLabel) ?? "Done"
        dailyGoal = try c.decodeIfPresent(Int.self, forKey: .dailyGoal)
    }

    // MARK: - Look

    static let symbols = [
        "eye.fill", "drop.fill", "figure.stand", "bell.fill", "heart.fill", "leaf.fill", "sun.max.fill",
        "moon.fill", "star.fill", "bolt.fill", "brain.head.profile", "lungs.fill", "figure.walk",
        "figure.mind.and.body", "hand.raised.fill", "cup.and.saucer.fill", "fork.knife", "pills.fill", "music.note",
    ]
    static let palettes: [(name: String, colors: [Color])] = [
        ("Pink", [Palette.pink, Palette.peach]),
        ("Mint", [Palette.mint, Palette.teal]),
        ("Blue", [Palette.water, Color(hex: 0x3D7BF5)]),
        ("Violet", [Color(hex: 0xB18CFF), Color(hex: 0x6A4CF0)]),
        ("Sun", [Color(hex: 0xFFD25A), Color(hex: 0xFF8A3D)]),
        ("Green", [Color(hex: 0x9BE15D), Color(hex: 0x2FB67C)]),
    ]

    // MARK: - Built-ins

    static func builtInDefault(_ key: String) -> Reminder? {
        switch key {
        case "eyes":
            return Reminder(builtIn: "eyes", title: "Eye break", messages: eyeMessages,
                            symbol: "eye.fill", colorIndex: 0, intervalMinutes: 20, mode: .overlay,
                            toastSeconds: 8, overlaySeconds: 20)
        case "water":
            return Reminder(builtIn: "water", title: "Time for some water", messages: [
                "You're about 60% water. Top up before you hit 59. 💧",
                "Coffee is not water. Nice try. ☕",
                "You're basically a fancy houseplant. Water yourself. 🪴",
                "Your brain is turning into a raisin. Plump it up. 🍇",
                "Your kidneys just opened a support ticket.",
                "Bugs are easier to spot when you're hydrated. 🐛",
                "Sip sip, hooray! 🎉",
                "Hydrate now, thank yourself at 4 pm.",
                "Even your code needs a flush sometimes. Go get water. 🚰",
                "Achievement unlocked: stand up, find water. 🏆",
            ], symbol: "drop.fill", colorIndex: 2, intervalMinutes: 60, mode: .toast,
               toastSeconds: 8, overlaySeconds: 20, doneButton: true, doneLabel: "Drank a glass", dailyGoal: 8)
        case "posture":
            return Reminder(builtIn: "posture", title: "Straighten your back", messages: [
                "Shrimp mode detected. Unfold yourself. 🦐",
                "Your spine called. It misses being straight.",
                "You're slowly turning into a question mark. ❓",
                "Uncurl. You're a human, not a croissant. 🥐",
                "Shoulders back, chin up, you magnificent coder.",
                "Sit like you're about to get your photo taken. 📸",
                "Gravity is winning. Fight back.",
                "Imagine a string pulling your head to the ceiling.",
                "Posture check! Your future self says thanks.",
                "Less goblin, more giraffe. 🦒",
            ], symbol: "figure.stand", colorIndex: 1, intervalMinutes: 30, mode: .toast,
               toastSeconds: 5, overlaySeconds: 15)
        default:
            return nil
        }
    }

    static let builtInKeys = ["eyes", "water", "posture"]

    static let eyeMessages = [
        "Give your eyes some break, Look 20 feet away",
        "Your eyeballs filed a complaint. Look 20 feet away. 👀",
        "Find something far away and stare at it like it owes you money.",
        "Pixels off, horizon on. 🌄",
        "Look at a wall, a tree, a cloud. Anything but this.",
        "Blink like nobody's watching.",
        "The bugs will still be here in 20 seconds. 🐛",
        "Window time. Go look out of one. 🪟",
        "20 seconds, 20 feet. Your eyes say thanks.",
    ]
    /// Eye break text before 1.4.2; replaced on load if the user never edited it.
    static let oldEyeMessages = ["Nothing here to look at."]
}
