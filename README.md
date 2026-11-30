<p align="center">
  <img src="site/favicon.svg" width="84" alt="Healthy Pops icon">
</p>

<h1 align="center">Healthy Pops</h1>

<p align="center">
  <b>Tiny popups that keep you healthy at your Mac.</b><br>
  Eye breaks, water, posture and your own reminders. Free forever, open source.
</p>

<p align="center">
  <a href="https://github.com/ThusharaSampath/healthy-pops/releases/latest"><img src="https://img.shields.io/github/v/release/ThusharaSampath/healthy-pops?color=ff4fa3&label=release" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-1fa2c4" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Apple%20Silicon%20%26%20Intel-universal-6a4cf0" alt="Universal">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2fb67c" alt="MIT license"></a>
</p>

<p align="center">
  <a href="https://github.com/ThusharaSampath/healthy-pops/releases/latest/download/HealthyPops.dmg"><b>⬇&nbsp; Download for Mac</b></a>
  &nbsp;·&nbsp;
  <a href="https://healthy-pops.pages.dev">Website</a>
</p>

<p align="center">
  <img src="docs/popups.jpg" alt="Healthy Pops popups: eye break reminder, water, posture and a custom stretch reminder">
</p>

## What it does

|  |  |
|---|---|
| 👀 **Eye breaks** | The 20-20-20 rule on autopilot. A heads-up, then a calm 20-second full-screen break with nothing to read. |
| 💧 **Water** | A silly nudge every hour. Log a glass with <kbd>⌃⌥D</kbd> and keep a daily count. |
| 🧍 **Posture** | Five seconds, one cheeky line, gone. |
| ✨ **Your own popups** | Pick a title, messages, icon, colour and interval. |

Every reminder, built-in or your own, works the same way:

- Show it as a small **popup** under the menu bar or a full-screen **overlay** on every display.
- Overlays can get an **early warning** pill a few seconds before (start now or snooze), on or off for all.
- Timers count **real screen time**: lock, sleep or walk away and they start over.
- Reminders **wait while you're in a call**.
- Everything is set in one **Settings** window (it opens on first launch, then from the menu bar). The menu itself is just Pause, Settings, Check for Updates and Quit.

No account, no analytics, no permissions. The only network call is an optional update check on GitHub. Native Swift, under 1 MB.

## Install

```bash
curl -fsSL https://github.com/ThusharaSampath/healthy-pops/releases/latest/download/install.sh | bash
```

This installs the latest release to `/Applications` (or `~/Applications`), and opens the app with Settings showing. Turn on **Launch at Login** there. Running the same command again updates the app, and so does **Check for Updates** in the menu.

- Specific version: `curl -fsSL …/install.sh | HEALTHYPOPS_VERSION=1.3.0 bash`
- Uninstall: `curl -fsSL …/install.sh | bash -s -- --uninstall`

Or download [`HealthyPops.dmg`](https://github.com/ThusharaSampath/healthy-pops/releases/latest/download/HealthyPops.dmg) and drag the app to Applications. On first launch, right-click it → **Open** (it isn't notarized yet).

## Build from source

```bash
git clone https://github.com/ThusharaSampath/healthy-pops
cd healthy-pops
./build.sh --install
```

Needs Swift 5.9+ (Xcode or Command Line Tools). Run with `HEALTHYPOPS_DEBUG=1` to make every reminder "minute" 3 seconds while testing.

## Contributing

PRs are very welcome: funnier messages and new built-in popups (`Sources/HealthyPops/Reminder.swift`), fixes and ideas. Pushing a `v*` tag builds a universal DMG and zip, publishes them with `install.sh` as a release, and deploys the website.

## License

[MIT](LICENSE) © Thushara Sampath
