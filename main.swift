// Agent Done Ping: a menu bar app that tells you when Claude Code finishes or needs you,
// and jumps to the exact Terminal tab when you click the notification.
import Cocoa
import ServiceManagement
import UserNotifications

let appName = "Agent Done Ping"
// HOME can be overridden so the hook install can be tested without touching real settings.
let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
let baseDir = home + "/.agent-done-ping"
let eventsDir = baseDir + "/events"
let hookPath = baseDir + "/hook.sh"
let settingsPath = home + "/.claude/settings.json"
let hookMarker = "agent-done-ping/hook.sh"
let hookEvents = ["Stop", "Notification", "UserPromptSubmit", "SessionEnd"]

// MARK: Hook script (copied to ~/.agent-done-ping/hook.sh)

let hookScript = """
#!/bin/bash
# Agent Done Ping hook. Notes which Terminal tab an event came from and where Claude is working.
# Stores nothing else, makes no network calls, and never fails Claude Code.
d="$HOME/.agent-done-ping/events"
mkdir -p "$d" 2>/dev/null || exit 0
input="$(cat)"
pid=$$; tty=""; n=0
while [ "$pid" -gt 1 ] && [ "$n" -lt 12 ]; do
  t="$(ps -o tty= -p "$pid" 2>/dev/null | tr -d ' ')"
  if [ -n "$t" ] && [ "$t" != "??" ]; then tty="/dev/$t"; break; fi
  pid="$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')"
  [ -n "$pid" ] || break
  n=$((n+1))
done
f="$d/$(date +%s)-$$.tmp"
printf '%s\\n%s\\n' "$tty" "$input" > "$f" && mv "$f" "${f%.tmp}.evt"
# Leftovers from a stopped app are not worth keeping.
find "$d" -name '*.evt' -mmin +10 -delete 2>/dev/null
exit 0

"""

// MARK: Installing hooks into ~/.claude/settings.json

enum HookError: Error { case unreadable(String) }

func loadSettings() throws -> [String: Any] {
    guard FileManager.default.fileExists(atPath: settingsPath) else { return [:] }
    let data = try Data(contentsOf: URL(fileURLWithPath: settingsPath))
    if data.isEmpty { return [:] }
    guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        throw HookError.unreadable("\(settingsPath) is not valid JSON, so it was left alone.")
    }
    return object
}

func isOurs(_ entry: Any) -> Bool {
    guard let entry = entry as? [String: Any], let hooks = entry["hooks"] as? [[String: Any]], !hooks.isEmpty else { return false }
    return hooks.allSatisfy { ($0["command"] as? String)?.contains(hookMarker) == true }
}

func saveSettings(_ settings: [String: Any]) throws {
    let fm = FileManager.default
    try fm.createDirectory(atPath: (settingsPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    if fm.fileExists(atPath: settingsPath) {
        let stamp = Int(Date().timeIntervalSince1970)
        var backup = settingsPath + ".bak-agent-done-ping-\(stamp)"
        var n = 1
        while fm.fileExists(atPath: backup) { n += 1; backup = settingsPath + ".bak-agent-done-ping-\(stamp)-\(n)" }
        try fm.copyItem(atPath: settingsPath, toPath: backup)
    }
    let data = try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    let temp = settingsPath + ".agent-done-ping.tmp"
    try data.write(to: URL(fileURLWithPath: temp))
    if rename(temp, settingsPath) != 0 { throw HookError.unreadable("Could not write \(settingsPath).") }
}

var hooksInstalled: Bool {
    guard let settings = try? loadSettings(), let hooks = settings["hooks"] as? [String: Any] else { return false }
    return hookEvents.allSatisfy { (hooks[$0] as? [Any])?.contains(where: isOurs) == true }
}

func installHooks() throws {
    var settings = try loadSettings()
    let fm = FileManager.default
    try fm.createDirectory(atPath: eventsDir, withIntermediateDirectories: true)
    try hookScript.write(toFile: hookPath, atomically: true, encoding: .utf8)
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hookPath)
    var hooks = settings["hooks"] as? [String: Any] ?? [:]
    for event in hookEvents {
        var list = (hooks[event] as? [Any] ?? []).filter { !isOurs($0) }
        list.append(["hooks": [["type": "command", "command": "\"\(hookPath)\""]]])
        hooks[event] = list
    }
    settings["hooks"] = hooks
    if hooksInstalled { return }   // nothing to change, so no new backup either
    try saveSettings(settings)
}

func removeHooks() throws {
    var settings = try loadSettings()
    guard var hooks = settings["hooks"] as? [String: Any] else { return }
    var changed = false
    for (event, value) in hooks {
        guard let list = value as? [Any] else { continue }
        let kept = list.filter { !isOurs($0) }
        if kept.count != list.count { changed = true }
        if kept.isEmpty { hooks[event] = nil } else { hooks[event] = kept }
    }
    guard changed else { return }
    settings["hooks"] = hooks.isEmpty ? nil : hooks
    try saveSettings(settings)
}

// MARK: Sessions

struct Waiting {
    var key: String          // tty, or session id when there is no tty
    var tty: String
    var project: String
    var text: String         // "Finished" or the question Claude asked
    var since: Date
}

func ago(_ date: Date) -> String {
    let s = Int(Date().timeIntervalSince(date))
    if s < 60 { return "just now" }
    if s < 3600 { return "\(s / 60) min ago" }
    return "\(s / 3600) h ago"
}

// MARK: Terminal tabs

func runScript(_ source: String) -> String? {
    var error: NSDictionary?
    let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
    if let error = error {
        let number = error[NSAppleScript.errorNumber] ?? "?"
        let message = (error[NSAppleScript.errorMessage] as? String) ?? ""
        logLine("AppleScript error \(number): \(message)")
    }
    return result?.stringValue
}

func jumpToTab(_ tty: String) {
    guard !tty.isEmpty else { logLine("click tab=none -> nothing to jump to"); return }
    let result = runScript("""
    tell application "Terminal"
        repeat with i from 1 to (count of windows)
            try
                set w to window i
                repeat with j from 1 to (count of tabs of w)
                    if tty of (tab j of w) is "\(tty)" then
                        set selected of (tab j of w) to true
                        set index of w to 1
                        activate
                        return "ok"
                    end if
                end repeat
            end try
        end repeat
        return "no such tab"
    end tell
    """)
    logLine("click tab=\(tty) -> \(result ?? "script failed")")
}

/// Which tab you are looking at: its tty, or nil when Terminal is not in front or it cannot be read.
func selectedTabInFront() -> (front: String, tty: String?) {
    let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
    guard front == "com.apple.Terminal" else { return (front, nil) }
    return (front, runScript("tell application \"Terminal\" to return tty of selected tab of front window"))
}

/// One line per event, no prompt or message text, so a wrong ping can be explained.
func logLine(_ text: String) {
    let path = baseDir + "/events.log"
    let line = "\(ISO8601DateFormatter().string(from: Date())) \(text)\n"
    if let handle = FileHandle(forWritingAtPath: path) {
        handle.seekToEndOfFile(); handle.write(Data(line.utf8)); try? handle.close()
        if let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int, size > 100_000 {
            try? FileManager.default.removeItem(atPath: path)
        }
    } else {
        try? line.write(toFile: path, atomically: true, encoding: .utf8)
    }
}

// MARK: App

/// AppleScript is not safe to run from several threads at once, so every call goes through this one queue.
let scriptQueue = DispatchQueue(label: "agent-done-ping.applescript")

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    var statusItem: NSStatusItem!
    var waiting: [Waiting] = []
    var watcher: DispatchSourceFileSystemObject?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        refreshIcon()
        startWatching()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appActivated(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        if !UserDefaults.standard.bool(forKey: "didWelcome") {
            UserDefaults.standard.set(true, forKey: "didWelcome")
            try? SMAppService.mainApp.register()   // on by default; the menu turns it off
            welcome()
        }
    }

    // A notification click re-opens the app; that must not pop up a box. Just do nothing.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { false }

    func welcome() {
        let hooks = hooksInstalled ? "" : "\n\nClaude Code is not set up yet: open the menu and turn on “Notify for Claude Code”."
        confirm("\(appName) is in your menu bar",
                "Look for the bell at the top of the screen. When Claude Code finishes or needs you, you get a notification; click it to jump to that Terminal tab. It starts at login; you can turn that off in the same menu.\(hooks)",
                buttons: ["OK"])
    }

    @discardableResult
    func confirm(_ title: String, _ text: String, buttons: [String]) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        buttons.forEach { alert.addButton(withTitle: $0) }
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }

    // MARK: Events

    func startWatching() {
        try? FileManager.default.createDirectory(atPath: eventsDir, withIntermediateDirectories: true)
        let fd = open(eventsDir, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in self?.readEvents() }
        source.setCancelHandler { close(fd) }
        source.resume()
        watcher = source
        readEvents()
        // Safety net: a cheap folder check in case the system ever misses a change.
        let timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.readEvents() }
        timer.tolerance = 2
    }

    func readEvents() {
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(atPath: eventsDir)) ?? []).filter { $0.hasSuffix(".evt") }.sorted()
        for file in files {
            let path = eventsDir + "/" + file
            defer { try? fm.removeItem(atPath: path) }
            let age = Date().timeIntervalSince(((try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date) ?? Date())
            guard age < 30, let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
            let parts = text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, let json = try? JSONSerialization.jsonObject(with: Data(parts[1].utf8)) as? [String: Any] else { continue }
            handle(tty: String(parts[0]), json: json)
        }
    }

    func handle(tty: String, json: [String: Any]) {
        let event = json["hook_event_name"] as? String ?? ""
        let cwd = json["cwd"] as? String ?? ""
        let agent = (json["agent"] as? String) ?? "Claude"   // hooks from other agents (e.g. Hermes) can set "agent"
        let project = cwd.isEmpty ? (agent == "Claude" ? "Claude Code" : agent) : (cwd as NSString).lastPathComponent
        let key = tty.isEmpty ? (json["session_id"] as? String ?? cwd) : tty
        switch event {
        case "UserPromptSubmit", "SessionEnd":
            waiting.removeAll { $0.key == key }
            clearDelivered(key)
        case "Stop", "Notification":
            let finished = event == "Stop"
            let message = (json["message"] as? String) ?? "Needs your attention"
            let item = Waiting(key: key, tty: tty, project: project, text: finished ? "Finished" : message, since: Date())
            waiting.removeAll { $0.key == key }
            scriptQueue.async {
                let seen = selectedTabInFront()
                let watching = !tty.isEmpty && seen.tty == tty
                logLine("\(event) tab=\(tty.isEmpty ? "none" : tty) front=\(seen.front) selected=\(seen.tty ?? "unreadable") -> \(watching ? "silent" : "ping")")
                DispatchQueue.main.async {
                    if watching { return }
                    self.waiting.append(item)
                    self.refreshIcon()
                    self.notify(title: finished ? "\(agent) finished" : "\(agent) needs you",
                                body: finished ? project : "\(project): \(message)", key: key, tty: tty)
                }
            }
        default: break
        }
        refreshIcon()
    }

    /// Coming back to a tab means you have seen what it was waiting for.
    @objc func appActivated(_ note: Notification) {
        guard !waiting.isEmpty,
              (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == "com.apple.Terminal" else { return }
        scriptQueue.async {
            let tty = selectedTabInFront().tty
            DispatchQueue.main.async {
                guard let tty = tty, let seen = self.waiting.first(where: { $0.tty == tty }) else { return }
                self.waiting.removeAll { $0.key == seen.key }
                self.clearDelivered(seen.key)
                self.refreshIcon()
            }
        }
    }

    func notify(title: String, body: String, key: String, tty: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.threadIdentifier = key
        content.userInfo = ["key": key, "tty": tty]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    func clearDelivered(_ key: String) {
        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications { list in
            let ids = list.filter { $0.request.content.userInfo["key"] as? String == key }.map { $0.request.identifier }
            center.removeDeliveredNotifications(withIdentifiers: ids)
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        logLine("notification clicked")
        if let key = info["key"] as? String {
            waiting.removeAll { $0.key == key }
            refreshIcon()
        }
        if let tty = info["tty"] as? String { scriptQueue.async { jumpToTab(tty) } }
        completionHandler()
    }

    func refreshIcon() {
        guard let button = statusItem.button else { return }
        let name = waiting.isEmpty ? "bell" : "bell.badge.fill"
        button.image = NSImage(systemSymbolName: name, accessibilityDescription: appName)
        button.title = waiting.isEmpty ? "" : " \(waiting.count)"
        button.toolTip = waiting.isEmpty ? appName : "\(appName): \(waiting.count) waiting"
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector?, on: Bool = false, value: Any? = nil) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.state = on ? .on : .off
            item.representedObject = value
            menu.addItem(item)
        }
        if waiting.isEmpty {
            let none = NSMenuItem(title: "Nothing is waiting for you", action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        } else {
            let head = NSMenuItem(title: "Waiting for you", action: nil, keyEquivalent: "")
            head.isEnabled = false
            menu.addItem(head)
            for item in waiting.reversed() {
                let short = item.text.count > 50 ? String(item.text.prefix(50)) + "…" : item.text
                add("\(item.project): \(short), \(ago(item.since))", #selector(jump), value: item.key)
            }
        }
        menu.addItem(.separator())
        add("Notify for Claude Code", #selector(toggleHooks), on: hooksInstalled)
        add("Send Test Notification", #selector(sendTest))
        add("Start at Login", #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled)
        menu.addItem(.separator())
        add("Uninstall…", #selector(uninstall))
        add("Quit \(appName)", #selector(quit))
    }

    @objc func jump(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String, let item = waiting.first(where: { $0.key == key }) else { return }
        waiting.removeAll { $0.key == key }
        clearDelivered(key)
        refreshIcon()
        scriptQueue.async { jumpToTab(item.tty) }
    }

    @objc func toggleHooks() {
        do {
            if hooksInstalled {
                try removeHooks()
            } else {
                guard confirm("Turn on Claude Code notifications?",
                              "This adds four small entries (Stop, Notification, UserPromptSubmit, SessionEnd) to ~/.claude/settings.json after saving a backup copy next to it. Turning it off removes only those entries.",
                              buttons: ["Turn On", "Cancel"]) else { return }
                try installHooks()
            }
        } catch {
            confirm("Could not change Claude Code settings", "\(error)", buttons: ["OK"])
        }
    }

    @objc func sendTest() {
        notify(title: "Claude finished", body: "This is a test of \(appName)", key: "test", tty: "")
    }

    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
                if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            NSLog("Login item: %@", error.localizedDescription)
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    @objc func uninstall() {
        guard confirm("Uninstall \(appName)?",
                      "This removes its Claude Code entries, the login item, its settings and its small data folder, and moves the app to the Trash.",
                      buttons: ["Uninstall", "Cancel"]) else { return }
        try? removeHooks()
        try? SMAppService.mainApp.unregister()
        try? FileManager.default.removeItem(atPath: baseDir)
        if let id = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: id) }
        NSWorkspace.shared.recycle([Bundle.main.bundleURL]) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    @objc func quit() { NSApp.terminate(nil) }
}

// Command line, used by install.sh and for testing: --install-hooks, --remove-hooks, --status.
let args = CommandLine.arguments
if args.contains("--install-hooks") || args.contains("--remove-hooks") || args.contains("--status") {
    do {
        if args.contains("--install-hooks") { try installHooks() }
        if args.contains("--remove-hooks") { try removeHooks() }
        print("Claude Code hooks: \(hooksInstalled ? "on" : "off")")
        exit(0)
    } catch {
        print("Error: \(error)")
        exit(1)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
