import AppKit
import Carbon.HIToolbox
import SwiftUI

final class NudgeModel: ObservableObject {
    @Published var reminder: Reminder = Reminder.builtInDefault("posture")!
    @Published var message = ""
    @Published var progress: Double = 1   // 1 → 0 over the visible duration
    /// Set once the reminder is marked done from the toast.
    @Published var doneNote: String?
}

/// "Nice. 3 of 8 today" after the done button is pressed.
func doneNote(for r: Reminder, count: Int) -> String {
    if let goal = r.dailyGoal { return "Nice. \(count) of \(goal) today" }
    return "Nice. \(count) today"
}

struct NudgeView: View {
    @ObservedObject var model: NudgeModel
    let onDone: () -> Void
    let onDismiss: () -> Void
    private static let radius: CGFloat = 22

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: model.reminder.colors, startPoint: .bottomLeading, endPoint: .topTrailing))
                Circle()
                    .fill(RadialGradient(colors: [.white.opacity(0.28), .clear], center: .topLeading,
                                         startRadius: 0, endRadius: 36))
                Image(systemName: model.doneNote == nil ? model.reminder.symbol : "checkmark")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 44, height: 44)
            .shadow(color: model.reminder.colors.last!.opacity(0.45), radius: 8, y: 2)

            VStack(alignment: .leading, spacing: 2) {
                Text(model.reminder.displayTitle)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .fixedSize()
                if let line = model.doneNote ?? (model.message.isEmpty ? nil : model.message) {
                    Text(line)
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.72))
                        .fixedSize()
                }
            }

            if model.reminder.doneButton, model.doneNote == nil {
                Button(action: onDone) {
                    HStack(spacing: 6) {
                        Text(model.reminder.doneLabel)
                        KeyCap("⌃⌥D")
                    }
                }
                .buttonStyle(PillButtonStyle(fontSize: 13))
                .padding(.leading, 6)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 18)
        .padding(.vertical, 14)
        // The panel keeps its size after "done"; fill it so the glass edge stays aligned.
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Palette.navyTop.opacity(0.2), Palette.navyBottom.opacity(0.3)],
                           startPoint: .top, endPoint: .bottom)
        )
        .overlay(alignment: .bottom) {
            // Thin bar showing how long the nudge stays.
            GeometryReader { geo in
                Capsule()
                    .fill(model.reminder.colors.first!.opacity(0.7))
                    .frame(width: geo.size.width * model.progress, height: 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 2)
            .padding(.horizontal, Self.radius)
            .padding(.bottom, 5)
        }
        .clipShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
        .onTapGesture(perform: onDismiss)   // the button above still gets its own clicks
        .environment(\.colorScheme, .dark)
    }
}

/// Shows toast reminders one at a time below the menu bar. No focus is taken;
/// each fades out on its own, or straight away when clicked. A toast that arrives while
/// another is visible waits its turn.
final class NudgeToastController {
    /// Marks the reminder done and returns today's count.
    var onDone: ((Reminder) -> Int)?

    private let model = NudgeModel()
    private var panel: NSPanel?
    private var dismissWork: DispatchWorkItem?
    private var queue: [Reminder] = []
    private let hotKeys = HotKeys()
    private var lastMessage: [UUID: String] = [:]

    private var visibleID: UUID? { panel == nil ? nil : model.reminder.id }

    func show(_ reminder: Reminder) {
        if panel != nil {
            if visibleID != reminder.id, !queue.contains(where: { $0.id == reminder.id }) { queue.append(reminder) }
            return
        }
        present(reminder)
    }

    /// Removes the visible toast and anything waiting (e.g. when an overlay starts).
    func hideAll() {
        queue.removeAll()
        hide(animated: true, next: false)
    }

    /// Drops a reminder that was deleted, disabled or switched to overlay.
    func hide(id: UUID) {
        queue.removeAll { $0.id == id }
        if visibleID == id { hide(animated: true, next: true) }
    }

    private func present(_ reminder: Reminder) {
        let message = pickMessage(for: reminder, last: &lastMessage)
        model.reminder = reminder
        model.message = message
        model.doneNote = nil
        model.progress = 1

        let hosting = NSHostingView(rootView: NudgeView(model: model,
                                                    onDone: { [weak self] in self?.markDone() },
                                                    onDismiss: { [weak self] in self?.hide(animated: true, next: true) }))
        let size = hosting.fittingSize

        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.appearance = NSAppearance(named: .darkAqua)
        effect.maskImage = .roundedMask(radius: 22)
        hosting.frame = effect.bounds
        hosting.autoresizingMask = [.width, .height]
        effect.addSubview(hosting)

        let visible = ReminderPanelController.activeScreen().visibleFrame
        let finalFrame = NSRect(x: visible.midX - size.width / 2, y: visible.maxY - size.height - 44,
                                width: size.width, height: size.height)

        let panel = NSPanel(contentRect: finalFrame.offsetBy(dx: 0, dy: 12),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = effect
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        self.panel = panel

        if reminder.doneButton {
            hotKeys.register(keyCode: kVK_ANSI_D) { [weak self] in self?.markDone() }
        }

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.35
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(finalFrame, display: true)
        }
        let duration = TimeInterval(reminder.toastSeconds)
        withAnimation(.linear(duration: duration)) { model.progress = 0 }
        scheduleDismiss(after: duration)
    }

    private func markDone() {
        let reminder = model.reminder
        guard panel != nil, reminder.doneButton, model.doneNote == nil, let count = onDone?(reminder) else { return }
        hotKeys.unregisterAll()
        TickFeedback.shared.tick()
        withAnimation(.easeOut(duration: 0.2)) {
            model.doneNote = doneNote(for: reminder, count: count)
        }
        scheduleDismiss(after: 1.8)
    }

    private func scheduleDismiss(after seconds: TimeInterval) {
        dismissWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.hide(animated: true, next: true) }
        dismissWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func hide(animated: Bool, next: Bool) {
        dismissWork?.cancel()
        dismissWork = nil
        hotKeys.unregisterAll()
        guard let panel else { return }
        self.panel = nil
        let showNext = { [weak self] in
            guard next, let self, self.panel == nil, !self.queue.isEmpty else { return }
            self.present(self.queue.removeFirst())
        }
        guard animated else { panel.orderOut(nil); showNext(); return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.3
            panel.animator().alphaValue = 0
        }, completionHandler: {
            panel.orderOut(nil)
            // Small gap so two toasts don't look like one flickering popup.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: showNext)
        })
    }
}

/// A random message for the reminder, never the one shown last time.
func pickMessage(for r: Reminder, last: inout [UUID: String]) -> String {
    let lines = r.messages.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    let message = lines.filter { $0 != last[r.id] }.randomElement() ?? lines.first ?? ""
    last[r.id] = message
    return message
}
