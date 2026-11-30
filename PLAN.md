# Plan: unified reminders, settings window, curl installer

## 0. Current state (what the code does today)

| Area | Today | Problem |
|---|---|---|
| Eye break | Hard-coded in `BreakScheduler` (`phase`, `worked`, `target`, `breakRemaining`). Only reminder that uses the warning pill (`ReminderPanel.swift`) + full-screen overlay (`BreakOverlay.swift`). | Overlay is tied to one reminder; can't be turned into a toast, nothing else can be an overlay. |
| Water | Special: own interval/away-reset (`waterAwayReset`), `WaterLog`, "Drank a glass" button, ⌃⌥W hotkey, longer toast (8 s), menu counter + "I Drank Water". | Special-cased in scheduler, nudge view, menu. |
| Posture | Own interval + toggle keys in `Config`. | Duplicate of the custom-popup concept. |
| Custom | `CustomPopup` + `CustomPopupStore`, toast only, edited in a full-screen editor (`CustomPopupEditor.swift`) opened from the menu. | Separate model from built-ins. |
| Menu | Status, water, break now, reset, 4 toggles, custom submenu, 4 steppers (`StepperMenuItem.swift`), pause, login, quit. | Too long. |
| Install | DMG only (`make-dmg.sh`, `release.yml`). No update check. | No curl install, no updater. |

> Note: the full-screen overlay is currently the **eye break**, not water. The plan makes "overlay" a mode any reminder can use, and makes eye break, water and posture ordinary reminders with no special code paths.

---

## 1. Unified reminder model

### 1.1 New `Reminder` type (replaces `CustomPopup` + `NudgeKind` + eye/water/posture fields in `Config`)

New file `Sources/HealthyPops/Reminder.swift`:

```swift
enum ReminderMode: String, Codable { case toast, overlay }

struct Reminder: Codable, Identifiable, Equatable {
    var id: UUID
    var builtIn: String?          // "eyes" | "water" | "posture" | nil (custom). Only used for defaults/reset, never for behaviour.
    var title: String
    var messages: [String]        // one random line per show; custom = 1 line
    var symbol: String
    var colorIndex: Int
    var intervalMinutes: Int
    var enabled: Bool
    var mode: ReminderMode
    var toastSeconds: Int         // how long a toast stays (3...30)
    var overlaySeconds: Int       // overlay length (5...300)
    var doneButton: Bool          // optional "Done" button + daily counter (water uses it by default)
}
```

Built-in defaults (`Reminder.builtIns`):

| builtIn | interval | mode | toast | overlay | doneButton |
|---|---|---|---|---|---|
| eyes | 20 min | **overlay** | 6 s | 20 s | no |
| water | 60 min | toast | 8 s | 20 s | yes |
| posture | 30 min | toast | 5 s | 15 s | no |

- Overlay is **not** a default except for eyes (keeps the 20-20-20 behaviour). User can flip any reminder (including water) between toast and overlay.
- Message lists for water/posture move from `NudgeToast.swift` into `Reminder.builtIns`.
- Built-ins can be disabled, edited, "Reset to default"; not deleted. Custom ones can be deleted.

### 1.2 `ReminderStore` (rename/extend `CustomPopups.swift`)

- JSON array under key `reminders.v2` in `UserDefaults`.
- **Migration** on first run of new version: build built-ins from old keys (`workInterval`, `breakDuration`, `waterInterval`, `postureInterval`, `waterEnabled`, `postureEnabled`) + decode old `customPopups` (mode = toast). Then delete old keys.
- `onChange` callback → scheduler resets that reminder's timer, UI refreshes.

### 1.3 Global settings (`AppSettings`, UserDefaults)

| Setting | Default | Replaces |
|---|---|---|
| `earlyWarning` (Bool) | on | eye-only warning pill |
| `earlyWarningSeconds` | 5 (3...30) | `warningLead` |
| `holdDuringCalls` | on | same |
| `idleResetMinutes` | 5 | `idleReset` |
| `launchAtLogin` | (SMAppService) | menu item |
| `hasCompletedSetup` | false | new – first-run window |

`earlyWarning` applies to **every overlay-mode reminder** (toasts don't need a heads-up).

---

## 2. Scheduler rewrite (`BreakScheduler.swift` → generic)

- Replace `worked/target/waterWorked/postureWorked/customWorked` with one `[UUID: TimeInterval] elapsed` over all enabled reminders.
- Phase stays, but is about the **active overlay reminder**: `.working`, `.warning(Reminder)`, `.onOverlay(Reminder)`.
- Per tick (active use only, same idle/lock/call rules as now):
  - overlay reminder due → if `earlyWarning` → `.warning` for `earlyWarningSeconds`, else straight to `.onOverlay`.
  - toast reminder due → `onToastDue(reminder)` (only while not warning/overlay; queued after).
  - two overlays due together → one at a time, the other waits until the first ends (+ small gap).
- **One away rule for all** (removes `waterAwayReset` special case): lock/sleep/idle ≥ `idleResetMinutes` resets every reminder's elapsed time. (Open question Q1.)
- Snooze (+1m/+5m/+15m) and "start now" on the warning pill act on that reminder only.
- Overlay dial (`T`) edits that reminder's `overlaySeconds` and saves via store.
- Debug mode (`HEALTHYPOPS_DEBUG`): keep, as a global "minute = 3 s" multiplier for every reminder (today only custom uses `customMinute`).
- Delete: `setWaterInterval`, `setPostureInterval`, `setWaterEnabled`, `setPostureEnabled`, `drankWater`, `resetWater`, `waterAwayReset`.

---

## 3. Presentation (make all popups consistent)

| File | Change |
|---|---|
| `NudgeToast.swift` | `NudgeKind` removed; controller shows a `Reminder`. Duration = `toastSeconds`. Water-only button → generic `Done` button shown when `doneButton == true`, hotkey ⌃⌥D (instead of ⌃⌥W) while the toast is visible. |
| `WaterLog.swift` → `DoneLog.swift` | Per-reminder daily counter (`[id: count]` + day stamp). Water shows "3 of 8 glasses" – keep a per-reminder optional `dailyGoal`? (Q2). Migrate old water count. |
| `ReminderPanel.swift` | Generic warning pill: icon/colours/title from the reminder, text "`<title>` in 0:05 — `<overlaySeconds>` s". Same B/1/2/3 hotkeys. |
| `BreakOverlay.swift` | Takes a `Reminder`: title line, accent gradient = reminder colours, timeline length = `overlaySeconds`. Eye keeps message "Nothing here to look at." as its first message; others show their message. Skip/Esc/T stay. Done button on overlay if `doneButton`. |
| `AppDelegate.swift` `onPhaseChange` | Remove eye-specific wiring; drive pill/overlay/toast from the reminder in the phase. |

Status-bar title: time to the **next due reminder** (any), icon of that reminder optional. "Paused" / "In call" unchanged.

---

## 4. Settings window (new, replaces menu steppers + custom submenu + full-screen editor)

New files `Settings/SettingsWindow.swift`, `Settings/ReminderListView.swift`, `Settings/ReminderDetailView.swift`, `Settings/GeneralSettingsView.swift`.

- Regular titled `NSWindow` hosting SwiftUI (`NSApp.activate`, temporarily `.regular` activation policy while open so it gets Cmd-Tab/focus; back to `.accessory` on close).
- While open, `scheduler.uiHold = true` (same as editor today).

Layout (sidebar or single list):

```
┌ Healthy Pops Settings ──────────────────────────────────────────┐
│ Reminders                                        [+ New]         │
│ ┌──────────────────────────────────────────────────────────────┐ │
│ │ 👀 Eye break   every 20 min  [Toast|Overlay]  20 s  [▶] [✎] (●)│ │
│ │ 💧 Water       every 60 min  [Toast|Overlay]   8 s  [▶] [✎] (●)│ │
│ │ 🧍 Posture     every 30 min  [Toast|Overlay]   5 s  [▶] [✎] (○)│ │
│ │ 🌿 Stretch     every 45 min  [Toast|Overlay]   6 s  [▶] [✎] [🗑](●)│
│ └──────────────────────────────────────────────────────────────┘ │
│ General                                                          │
│  (●) Early warning before overlays     [ 5 s ⌃⌄]                 │
│  (●) Hold reminders during calls                                 │
│  (○) Launch at login                                             │
│      Reset timers after away for       [ 5 min ⌃⌄]               │
│      Version 1.3.0       [Check for Updates]                     │
└──────────────────────────────────────────────────────────────────┘
```

- Row: toggle (enabled), segmented mode, duration shown for the current mode, ▶ = show now (preview), ✎ = detail.
- Detail sheet (reuse/port `PopupEditorView` content: title, message(s), icon grid, colour, interval stepper) + mode, toast seconds, overlay seconds, Done button toggle, "Reset to default" (built-ins) / Delete (custom).
- `CustomPopupEditor.swift` full-screen editor: delete after port (keyboard shortcuts move into the sheet where sensible).
- **First run:** if `hasCompletedSetup == false` → open Settings with a short header ("Pick your reminders") and a "Done" button that sets the flag. Upgrades from old versions: migrate silently, still show once (so users discover overlay modes).

---

## 5. Menu bar (slim)

```
Next: Water in 12 min        (disabled status line)
─────────
Pause                     ▸  30 min / 1 h / 2 h / Until tomorrow   (Resume when paused)
Settings…               ⌘,
Check for Updates…
─────────
Quit Healthy Pops        ⌘Q
```

- Remove: water counter, I Drank Water, Take a Break Now, Reset Timer, all toggles, Custom Popups submenu, all steppers, Launch at Login.
- Delete `StepperMenuItem.swift`.
- (Q3: keep "Take a Break Now"? – it becomes per-reminder ▶ in Settings.)

---

## 6. Updates

New `Updater.swift`:
- `GET https://api.github.com/repos/ThusharaSampath/healthy-pops/releases/latest` (no auth), compare `tag_name` with `CFBundleShortVersionString` (semantic compare).
- Up to date → alert "You're on the latest version".
- Newer → alert with notes link + **Install** → runs the same installer: `/bin/bash -c "curl -fsSL <install.sh URL> | bash"` via `Process`, detached; the script quits and relaunches the app.
- Optional silent check once a day on launch (setting, default on) — just shows a dot/"Update available" line in the menu. (Q4)

Only network call in the app; README "no network" line must change to "only checks GitHub for updates".

---

## 7. curl installer

### 7.1 `install.sh` (repo root, also uploaded as a release asset)

Usage:
```bash
curl -fsSL https://github.com/ThusharaSampath/healthy-pops/releases/latest/download/install.sh | bash
```

Steps:
1. `set -euo pipefail`; require macOS ≥ 13 (`sw_vers`), `curl`, `ditto`.
2. Version: `HEALTHYPOPS_VERSION` env or `latest`.
3. Download `HealthyPops.zip` from `releases/latest/download/` (or `releases/download/vX/`) into `mktemp -d`, verify with `HealthyPops.zip.sha256`.
4. `pkill -x HealthyPops` (and old `LookAway`), wait.
5. Install to `/Applications/Healthy Pops.app`; if not writable → `~/Applications`. Remove old `Look Away.app` (same as `build.sh`).
6. `xattr -dr com.apple.quarantine` on the app (no Gatekeeper prompt; curl usually doesn't set it, but the DMG path does).
7. `open` the app → first run shows Settings.
8. `--uninstall` flag: quit app, remove bundle, `defaults delete com.local.lookaway`, unregister login item note.

### 7.2 Release pipeline (`.github/workflows/release.yml`, `make-dmg.sh`)

- Also produce `build/HealthyPops.zip` (`ditto -c -k --keepParent "build/Healthy Pops.app"`) + `.sha256`.
- Upload `install.sh`, `HealthyPops.zip`, `HealthyPops.zip.sha256` alongside the DMGs.
- `build.sh` VERSION stamping already works; `Info.plist` `1.0` default stays.

### 7.3 Docs

- README: Install section → curl one-liner first, DMG second; update "What it does" (modes, settings window, no special water), "no network" line, remove menu-bar tuning text.
- `site/index.html`: add the curl command with a copy button.

---

## 8. File map

| Action | File |
|---|---|
| New | `Reminder.swift`, `AppSettings.swift`, `Updater.swift`, `Settings/*.swift`, `DoneLog.swift`, `install.sh` |
| Rewrite | `BreakScheduler.swift` (→ maybe `ReminderScheduler.swift`), `AppDelegate.swift` (menu + wiring) |
| Generalize | `NudgeToast.swift`, `ReminderPanel.swift`, `BreakOverlay.swift`, `CustomPopups.swift` → `ReminderStore.swift` |
| Delete | `StepperMenuItem.swift`, `CustomPopupEditor.swift` (after port), `WaterLog.swift` (→ `DoneLog`) |
| Unchanged | `CallDetector.swift`, `HotKeys.swift`, `Styling.swift`, `TickFeedback.swift`, `main.swift` |
| Update | `release.yml`, `make-dmg.sh`, `README.md`, `site/index.html` |

---

## 9. Order of work

1. `Reminder` + `ReminderStore` + migration + `AppSettings` (no UI change yet, app still builds).
2. Generic scheduler; wire toasts/pill/overlay from `Reminder`; remove water/eye special paths.
3. Settings window (list, detail sheet, general) + first-run flag; delete old editor.
4. Slim menu; delete steppers.
5. `Updater`.
6. `install.sh` + release workflow zip/sha + docs.

## 10. Test checklist (`HEALTHYPOPS_DEBUG=1`)

- Fresh install: Settings opens once; defaults match table 1.1.
- Upgrade from current version: old intervals/toggles/custom popups/water count carried over.
- Each reminder in toast and overlay mode; early warning on/off; snooze/start-now; Esc/T on overlay saves `overlaySeconds` to the right reminder.
- Two reminders due together (overlay + toast, overlay + overlay) → no overlap.
- Calls hold everything; lock/idle reset all timers.
- Disable/delete while a toast is visible or queued.
- Menu has only status/Pause/Settings/Check for Updates/Quit.
- `install.sh` on clean user, on existing install (replaces + relaunches), with `/Applications` not writable, `--uninstall`.
- Update check: older / equal / newer tag, offline.

## 11. Open questions (resolved: implemented with the defaults below)

- **Q1** Away rule: reset all reminders after `idleResetMinutes` (simple, consistent) vs. per-reminder "reset when away" toggle. Plan assumes the single global rule.
- **Q2** Keep water's "x of 8 glasses" counter as a generic per-reminder `dailyGoal`, or drop counters and keep only a plain Done button?
- **Q3** Keep "Take a Break Now" in the menu, or only ▶ in Settings?
- **Q4** Automatic daily update check (default on) or manual only?
- **Q5** Settings window: single scrolling list (above) or sidebar with Reminders / General / About tabs?

**Decisions taken in the implementation:** Q1 one global rule (lock/sleep resets all; idle ≥ N min resets all). Q2 generic `Done` button with optional daily goal (water: "Drank a glass", 8/day, hotkey ⌃⌥D). Q3 dropped from the menu (▶ in Settings). Q4 automatic daily check, default on, toggle in Settings. Q5 single grouped list.
