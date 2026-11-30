import SwiftUI

/// Sheet for creating or editing any reminder, built-in or custom.
final class EditorState: ObservableObject {
    @Published var draft: Reminder
    @Published var confirmDelete = false
    init(_ draft: Reminder) { self.draft = draft }
}

struct ReminderEditor: View {
    @StateObject private var state: EditorState
    let isNew: Bool
    let onSave: (Reminder) -> Void
    let onCancel: () -> Void
    let onDelete: () -> Void
    let onReset: () -> Void
    let onPreview: (Reminder) -> Void

    init(draft: Reminder, isNew: Bool, onSave: @escaping (Reminder) -> Void, onCancel: @escaping () -> Void,
         onDelete: @escaping () -> Void, onReset: @escaping () -> Void, onPreview: @escaping (Reminder) -> Void) {
        _state = StateObject(wrappedValue: EditorState(draft))
        self.isNew = isNew
        self.onSave = onSave; self.onCancel = onCancel; self.onDelete = onDelete
        self.onReset = onReset; self.onPreview = onPreview
    }

    private var draft: Reminder { state.draft }

    private var canSave: Bool { !draft.title.trimmingCharacters(in: .whitespaces).isEmpty }

    /// One message per line; a random one shows each time.
    private var messagesText: Binding<String> {
        Binding(get: { draft.messages.joined(separator: "\n") },
                set: { state.draft.messages = $0.components(separatedBy: "\n") })
    }

    var body: some View {
        VStack(spacing: 0) {
            preview
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity)
                .background(LinearGradient(colors: [Palette.navyTop, Palette.navyBottom],
                                           startPoint: .top, endPoint: .bottom))

            Form {
                Section {
                    TextField("Title", text: $state.draft.title, prompt: Text("Stand up and stretch"))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Messages")
                        TextEditor(text: messagesText)
                            .font(.body)
                            .frame(height: 64)
                            .scrollContentBackground(.hidden)
                            .padding(4)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
                        Text("One per line. A different one shows each time.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    LabeledContent("Icon") { iconPicker }
                    LabeledContent("Colour") { colorPicker }
                }

                Section {
                    Stepper(value: $state.draft.intervalMinutes, in: Reminder.intervalRange, step: 5) {
                        LabeledContent("Every", value: "\(draft.intervalMinutes) min of screen time")
                    }
                    Picker("Show as", selection: $state.draft.mode) {
                        ForEach(ReminderMode.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Stepper(value: $state.draft.toastSeconds, in: Reminder.toastRange) {
                        LabeledContent("Popup stays", value: "\(draft.toastSeconds) s")
                    }
                    Stepper(value: $state.draft.overlaySeconds, in: Reminder.overlayRange, step: 5) {
                        LabeledContent("Overlay lasts", value: "\(draft.overlaySeconds) s")
                    }
                }

                Section {
                    Toggle(isOn: $state.draft.doneButton) {
                        Text("Done button")
                        Text("Count it each time you do it (⌃⌥D while the popup is up).")
                    }
                    if draft.doneButton {
                        TextField("Button label", text: $state.draft.doneLabel, prompt: Text("Done"))
                        Stepper(value: Binding(get: { draft.dailyGoal ?? 0 },
                                               set: { state.draft.dailyGoal = $0 > 0 ? $0 : nil }), in: 0...30) {
                            LabeledContent("Daily goal", value: draft.dailyGoal.map { "\($0)" } ?? "none")
                        }
                    }
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                if draft.isBuiltIn {
                    Button("Reset to Default", action: onReset)
                } else if !isNew {
                    Button("Delete…", role: .destructive) { state.confirmDelete = true }
                }
                Button("Preview") { onPreview(cleaned) }
                Spacer()
                Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction)
                Button(isNew ? "Add" : "Save") { onSave(cleaned) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
            .padding(14)
        }
        .frame(width: 560, height: 680)
        .confirmationDialog("Delete \(draft.displayTitle)?", isPresented: $state.confirmDelete) {
            Button("Delete", role: .destructive, action: onDelete)
        }
    }

    private var cleaned: Reminder {
        var r = draft
        r.title = r.title.trimmingCharacters(in: .whitespacesAndNewlines)
        r.messages = r.messages.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if r.messages.isEmpty { r.messages = [""] }
        r.doneLabel = r.doneLabel.trimmingCharacters(in: .whitespaces)
        if r.doneLabel.isEmpty { r.doneLabel = "Done" }
        return r.clamped()
    }

    private var preview: some View {
        let model = NudgeModel()
        model.reminder = draft
        model.message = draft.messages.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        model.progress = 0.65
        return NudgeView(model: model, onDone: {}, onDismiss: {})
            .fixedSize()
            .allowsHitTesting(false)
    }

    private var iconPicker: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(26), spacing: 4), count: 10), spacing: 4) {
            ForEach(Reminder.symbols, id: \.self) { symbol in
                let on = draft.symbol == symbol
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(on ? .white : .primary)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(on
                        ? AnyShapeStyle(LinearGradient(colors: draft.colors, startPoint: .bottomLeading, endPoint: .topTrailing))
                        : AnyShapeStyle(Color.primary.opacity(0.06))))
                    .contentShape(Circle())
                    .onTapGesture { state.draft.symbol = symbol }
            }
        }
    }

    private var colorPicker: some View {
        HStack(spacing: 8) {
            ForEach(Reminder.palettes.indices, id: \.self) { i in
                Circle()
                    .fill(LinearGradient(colors: Reminder.palettes[i].colors,
                                         startPoint: .bottomLeading, endPoint: .topTrailing))
                    .frame(width: 22, height: 22)
                    .padding(2)
                    .overlay(Circle().strokeBorder(Color.primary.opacity(draft.colorIndex == i ? 0.8 : 0), lineWidth: 2))
                    .contentShape(Circle())
                    .onTapGesture { state.draft.colorIndex = i }
                    .help(Reminder.palettes[i].name)
            }
        }
    }
}
