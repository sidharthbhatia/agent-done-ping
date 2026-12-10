# Agent Done Ping

A tiny Mac menu bar app that tells you when [Claude Code](https://claude.com/claude-code) has finished or needs you, so you can look away while it works. Click the notification and you land on the exact Terminal tab.

- **"Claude finished"** and **"Claude needs you"** notifications, with the project folder name.
- **Click to jump** to the right tab, even with several sessions in different tabs or windows.
- **No ping if you are already looking at that tab.**
- **A bell in the menu bar** with a count, and a list of the sessions waiting for you.

Nothing leaves your Mac: it makes no network calls. The hook only receives Claude Code's event (its type, the project folder and Claude's own status message), shows the folder and status message in the notification, and does not store them.

<p align="center"><img src="docs/1-notifications.png" width="420" alt="Notifications for several Claude Code sessions"> <img src="docs/2-how-it-behaves.png" width="420" alt="What it does and does not do"></p>

*The pictures are illustrations with sample project names, not screenshots.*

*Not affiliated with or endorsed by Anthropic. "Claude" and "Claude Code" are Anthropic's names.*

## Install

Open Terminal, paste this and press Return:

```sh
curl -fsSL https://raw.githubusercontent.com/sidharthbhatia/agent-done-ping/main/install.sh | bash
```

It puts the app in `~/Applications` and opens it. No password needed. Run the same line again to update.

Then click the bell and choose **Notify for Claude Code**. It asks first, because this adds four small entries (`Stop`, `Notification`, `UserPromptSubmit`, `SessionEnd`) to `~/.claude/settings.json`. A backup copy is saved next to it first, and turning the option off removes only those entries. If a Claude Code session started before this does not ping, start a new one.

Agent Done Ping starts at login. Untick **Start at Login** in its menu to stop that.

## Permissions, in plain words

- **Notifications:** to show the pings.
- **Control Terminal (Automation):** to see which tab you are on, so it stays quiet, and to select the right tab when you click. Nothing else is touched. No Accessibility permission is needed.

Updating the app can make macOS ask for these again.

## What it stores

A small folder, `~/.agent-done-ping/`, holds a hook script, short-lived event files (deleted as soon as they are read), and `events.log`: one line per event with the time, event type, tab and what it decided, with no prompt or message text, capped at about 100 KB. **Uninstall…** in the menu removes the hook entries, the login item, this folder and the app.

## Good to know

- Needs macOS 13 or newer. It has not been tried on an Intel Mac.
- Jumping to a tab works in the built-in **Terminal** app only. Sessions in iTerm, VS Code and others still ping, but a click cannot jump to them.
- It cannot tell two sessions apart if they share one tab.
- Built for Claude Code. Other agents can use it too: see "Using it with other agents" below.
- It is not notarized by Apple. Read [install.sh](install.sh) and the source before running if you like.

## Using it with other agents

The app reads small event files that the hook writes into `~/.agent-done-ping/events/`. Any agent that can run a script can send one. The first line is the Terminal tab it runs in (for example `/dev/ttys003`, or empty), the rest is JSON:

```json
{"hook_event_name": "Stop", "session_id": "my-agent", "agent": "Hermes"}
```

- `hook_event_name`: `Stop` (finished) or `Notification` (needs you, with an optional `message`). `UserPromptSubmit` and `SessionEnd` clear the entry.
- `agent` (new in 1.1.0, optional): the name shown in the notification, so it reads "Hermes finished" instead of "Claude finished". Leave it out and it says "Claude", as before.
- Give it the tab's `tty` on the first line if you want the ping to stay quiet while you watch that tab and clear when you come back to it. With no tab it still pings, but it will not clear by itself.

Pipe the JSON into `~/.agent-done-ping/hook.sh` to let it find the tab from the calling process.

## Build it yourself

```sh
./build.sh
```

Needs the Xcode Command Line Tools. The app is written to `dist/`.

## License

MIT
