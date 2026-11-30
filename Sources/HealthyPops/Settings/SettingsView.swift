import ServiceManagement
import SwiftUI

/// Everything the settings window needs from the app.
struct SettingsActions {
    var preview: (Reminder) -> Void
    var checkForUpdates: () -> Void
    var finishSetup: () -> Void
}

struct SettingsView: View {
    @ObservedObject var store: ReminderStore
    @ObservedObject var settings: AppSettings
    let actions: SettingsActions

    @StateObject private var ui = SettingsUIState()


    var body: some View {
        Form {
            if !settings.hasCompletedSetup {
                Section {
                    HStack(alignment: .top, spacing: 14) {
                        ClockBadge(progress: 0.3).frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Welcome to Healthy Pops").font(.headline)
                            Text("Turn on the reminders you want and pick how each one shows: a small **popup** or a full-screen **overlay**. You can come back here any time from the menu bar.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Button("Done") { actions.finishSetup() }
                            .keyboardShortcut(.defaultAction)
                    }
                    .padding(.vertical, 4)
                }
            }

            Section {
                ForEach(store.reminders) { r in
                    ReminderRow(reminder: r,
                                onChange: { store.upsert($0) },
                                onPreview: { actions.preview(r) },
                                onEdit: { ui.editing = EditTarget(reminder: r, isNew: false) })
                }
            } header: {
                HStack {
                    Text("Reminders")
                    Spacer()
                    Button {
                        ui.editing = EditTarget(reminder: .draft(), isNew: true)
                    } label: {
                        Label("New Reminder", systemImage: "plus")
                    }
                    .buttonStyle(.borderless)
                }
            } footer: {
                Text("Timers count real screen time only. Locking, sleeping or stepping away starts them over.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("General") {
                Toggle(isOn: $settings.earlyWarning) {
                    Text("Early warning before overlays")
                    Text("A countdown pill with Start now and snooze buttons.")
                }
                if settings.earlyWarning {
                    Stepper(value: $settings.earlyWarningSeconds, in: AppSettings.earlyWarningRange) {
                        LabeledContent("Warning time", value: "\(settings.earlyWarningSeconds) s")
                    }
                }
                Toggle(isOn: $settings.holdDuringCalls) {
                    Text("Hold reminders during calls")
                    Text("Waits while your mic, camera or screen sharing is in use.")
                }
                Stepper(value: $settings.idleResetMinutes, in: AppSettings.idleResetRange) {
                    LabeledContent("Start timers over after", value: "\(settings.idleResetMinutes) min away")
                }
                Toggle("Launch at login", isOn: Binding(get: { ui.loginEnabled }, set: setLaunchAtLogin))
            }

            Section("Updates") {
                Toggle("Check for updates automatically", isOn: $settings.autoCheckUpdates)
                LabeledContent("Version \(Updater.currentVersion)") {
                    Button("Check Now") { actions.checkForUpdates() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 640, minHeight: 560)
        .sheet(item: $ui.editing) { target in
            ReminderEditor(
                draft: target.reminder,
                isNew: target.isNew,
                onSave: { store.upsert($0); ui.editing = nil },
                onCancel: { ui.editing = nil },
                onDelete: { store.remove(id: target.id); ui.editing = nil },
                onReset: { store.resetToDefault(id: target.id); ui.editing = nil },
                onPreview: actions.preview
            )
        }
        .alert("Couldn't change Launch at Login", isPresented: Binding(get: { ui.loginError != nil },
                                                                     set: { if !$0 { ui.loginError = nil } })) {
            Button("OK") { ui.loginError = nil }
        } message: {
            Text(ui.loginError ?? "")
        }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        let service = SMAppService.mainApp
        do {
            if on { try service.register() } else { try service.unregister() }
        } catch {
            ui.loginError = "\(error.localizedDescription)\n\nMove Healthy Pops.app to /Applications and try again."
        }
        ui.loginEnabled = service.status == .enabled
    }
}

struct EditTarget: Identifiable {
    var reminder: Reminder
    var isNew: Bool
    var id: UUID { reminder.id }
}

final class SettingsUIState: ObservableObject {
    @Published var editing: EditTarget?
    @Published var loginEnabled = SMAppService.mainApp.status == .enabled
    @Published var loginError: String?
}

/// One line in the reminders list: icon, name, mode, length, preview, edit, on/off.
private struct ReminderRow: View {
    let reminder: Reminder
    let onChange: (Reminder) -> Void
    let onPreview: () -> Void
    let onEdit: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ReminderIcon(reminder: reminder, size: 30)
                .opacity(reminder.enabled ? 1 : 0.45)

            VStack(alignment: .leading, spacing: 1) {
                Text(reminder.displayTitle).fontWeight(.medium)
                Text("\(reminder.intervalLabel) · shows \(reminder.shownSeconds) s")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Picker("Mode", selection: binding(\.mode)) {
                ForEach(ReminderMode.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            Button(action: onPreview) { Image(systemName: "play.fill") }
                .buttonStyle(.borderless)
                .help("Show now")
            Button(action: onEdit) { Image(systemName: "slider.horizontal.3") }
                .buttonStyle(.borderless)
                .help("Edit")

            Toggle("Enabled", isOn: binding(\.enabled))
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: onEdit)
    }

    private func binding<T>(_ key: WritableKeyPath<Reminder, T>) -> Binding<T> {
        Binding(get: { reminder[keyPath: key] },
                set: { var r = reminder; r[keyPath: key] = $0; onChange(r) })
    }
}

struct ReminderIcon: View {
    let reminder: Reminder
    var size: CGFloat = 30

    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: reminder.colors, startPoint: .bottomLeading, endPoint: .topTrailing))
            Image(systemName: reminder.symbol)
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }
}
