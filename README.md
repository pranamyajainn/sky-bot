# Skybot

> **Paused (20 December 2026).** Work on Skybot has stopped and this repository is read-only. The last working release is [Skybot 0.3.2](https://github.com/pranamyajainn/sky-bot/releases/tag/v0.3.2). The tag v0.3.3 exists, but its release was never published. To continue later, unarchive the repository in Settings.

Skybot is a Mac app that uses your computer for you. You ask in words, typed or spoken, and Skybot looks at the screen, clicks, types and checks its own work until the task is done. It asks you first before it sends, deletes, pays or types a password.

Skybot is built by Sahajta AI on [Freefall](https://github.com/walidboulanouar/freefall) v0.3.0, an open-source project under the MIT license. The original Freefall documentation is in [FREEFALL.md](FREEFALL.md). Everything it says about how the agent works also applies to Skybot.

## What you need

- A Mac with Apple silicon (M1 or later) and macOS 14 or later.
- An API key from the AI company you pick. With an Anthropic key, Skybot plans with Claude.

## Install

1. Download `Skybot.dmg` from the [latest release](https://github.com/pranamyajainn/sky-bot/releases/latest).
2. Open it and drag Skybot to Applications.
3. Open Skybot. If macOS says it cannot check the app, open System Settings > Privacy & Security and click **Open Anyway** under the message about Skybot.
4. Setup asks for three permissions: Accessibility (to click and type), Screen Recording (to see the screen) and Microphone (to hear you). Setup shows a green check for each one you allow.
5. Paste your API key when setup asks for it. Skybot keeps it in your Mac's Keychain.

Skybot shows in the Dock and in the menu bar. Click either one to open the command box.

## Use it

- **Type:** open the command box and write what you want, for example "Find the invoice from Kitehouse in Mail".
- **Talk:** hold the talk keys (Settings > Shortcuts) and say the request.
- **Hey Skybot:** turn it on in Settings > Voice. Then say "Hey Skybot" and your request in one go. "Hey Skybot, stop" stops the task. Apple's speech recognition does this on your Mac only: no sound leaves the Mac for it.
- **Stop:** press Esc twice, or say "Hey Skybot, stop".

## Your data

Skybot sends your screen and your request only to the AI company you pick, and only while a task runs. Setup and Settings > Privacy name each company that gets your data. Keys stay in your Keychain. Password fields are hidden before the screen is sent. Skybot has no account, no analytics and no tracking.

## Updates

Once a day, Skybot asks GitHub if a newer signed version exists. If one does, a popup asks if you want it. Nothing downloads without your OK. Before installing, Skybot checks the update's signature and the developer certificate, and it refuses anything else. You can turn the daily check off in Settings > General.

## Problems

- **Accessibility is on in System Settings, but setup still shows it as off.** That switch belongs to an older copy of the app. In System Settings > Privacy & Security > Accessibility, select Skybot, remove it with the minus (−) button, then click Open Settings in Skybot's setup again.
- **I cannot find Skybot in the menu bar.** A full menu bar or a menu-bar organizer can hide the icon. Click Skybot in the Dock instead.

## Build from source

```sh
git clone https://github.com/pranamyajainn/sky-bot && cd sky-bot && make app && open app/build/Freefall.app
```

To publish a release, see `scripts/skybot_release.sh`.

## License

MIT. See [LICENSE](LICENSE). Skybot keeps the original Freefall copyright notice.
