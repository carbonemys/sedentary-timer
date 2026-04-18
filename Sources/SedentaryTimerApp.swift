import AppKit
import UserNotifications

@MainActor
@main
struct Main {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var timer: Timer?
    private let model = TimerModel()
    private var notificationsAuthorized = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(handleClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        model.onSedentaryElapsed = { [weak self] in
            self?.fireSedentaryNotification()
            self?.model.startBreak()
        }
        model.onBreakElapsed = { [weak self] in
            self?.fireBreakOverNotification()
            self?.model.startSedentary()
        }

        requestNotificationAuthorization()
        registerActivityObservers()
        updateTitle()

        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.model.tick()
                self?.updateTitle()
            }
        }
    }

    private func updateTitle() {
        if model.paused {
            statusItem.button?.title = "⏸"
            return
        }
        let minutes = max(1, Int(ceil(model.remaining / 60)))
        let prefix = model.phase == .breakTime ? "☕ " : ""
        statusItem.button?.title = "\(prefix)\(minutes)m"
    }

    // MARK: - Clicks

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else { return }
        if event.type == .rightMouseUp {
            model.startSedentary()
            updateTitle()
        } else {
            statusItem.menu = buildMenu()
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        }
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()

        menu.addItem(withTitle: "Sit for…", action: nil, keyEquivalent: "").isEnabled = false
        for minutes in TimerModel.sedentaryPresets {
            let item = NSMenuItem(
                title: "  \(minutes) min",
                action: #selector(selectSedentary(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.tag = minutes
            if Int(model.sedentarySeconds / 60) == minutes {
                item.state = .on
            }
            menu.addItem(item)
        }

        menu.addItem(NSMenuItem.separator())

        menu.addItem(withTitle: "Break for…", action: nil, keyEquivalent: "").isEnabled = false
        for minutes in TimerModel.breakPresets {
            let item = NSMenuItem(
                title: "  \(minutes) min",
                action: #selector(selectBreak(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.tag = minutes
            if Int(model.breakSeconds / 60) == minutes {
                item.state = .on
            }
            menu.addItem(item)
        }

        menu.addItem(NSMenuItem.separator())

        let pauseTitle = model.paused ? "Resume" : "Pause"
        let pause = NSMenuItem(title: pauseTitle, action: #selector(togglePause), keyEquivalent: "p")
        pause.target = self
        menu.addItem(pause)

        let reset = NSMenuItem(title: "Reset Timer", action: #selector(resetTimer), keyEquivalent: "r")
        reset.target = self
        menu.addItem(reset)

        menu.addItem(NSMenuItem.separator())
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    @objc private func selectSedentary(_ sender: NSMenuItem) {
        model.sedentarySeconds = TimeInterval(sender.tag * 60)
        updateTitle()
    }

    @objc private func selectBreak(_ sender: NSMenuItem) {
        model.breakSeconds = TimeInterval(sender.tag * 60)
        updateTitle()
    }

    @objc private func togglePause() {
        model.togglePause()
        updateTitle()
    }

    @objc private func resetTimer() {
        model.startSedentary()
        updateTitle()
    }

    // MARK: - Activity observers

    private func registerActivityObservers() {
        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(
            self,
            selector: #selector(activityReset),
            name: Notification.Name("com.apple.screenIsLocked"),
            object: nil
        )
        distributed.addObserver(
            self,
            selector: #selector(activityReset),
            name: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil
        )

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(
            self,
            selector: #selector(activityReset),
            name: NSWorkspace.screensDidSleepNotification,
            object: nil
        )
        workspace.addObserver(
            self,
            selector: #selector(activityReset),
            name: NSWorkspace.screensDidWakeNotification,
            object: nil
        )
        workspace.addObserver(
            self,
            selector: #selector(activityReset),
            name: NSWorkspace.willSleepNotification,
            object: nil
        )
        workspace.addObserver(
            self,
            selector: #selector(activityReset),
            name: NSWorkspace.didWakeNotification,
            object: nil
        )
    }

    @objc private func activityReset() {
        model.startSedentary()
        updateTitle()
    }

    // MARK: - Notifications

    private func requestNotificationAuthorization() {
        Task { @MainActor in
            do {
                let granted = try await UNUserNotificationCenter.current()
                    .requestAuthorization(options: [.alert, .sound])
                self.notificationsAuthorized = granted
            } catch {
                self.notificationsAuthorized = false
            }
        }
    }

    private func fireSedentaryNotification() {
        let sitMinutes = Int(model.sedentarySeconds / 60)
        let breakMinutes = Int(model.breakSeconds / 60)
        post(
            title: "Time to move!",
            body: "You've been sitting for \(sitMinutes) minutes. Take a \(breakMinutes)-minute break."
        )
    }

    private func fireBreakOverNotification() {
        post(
            title: "Break's over",
            body: "Back to it."
        )
    }

    private func post(title: String, body: String) {
        if notificationsAuthorized {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: UUID().uuidString,
                content: content,
                trigger: nil
            )
            UNUserNotificationCenter.current().add(request)
        } else {
            let escapedBody = body.replacingOccurrences(of: "\"", with: "\\\"")
            let escapedTitle = title.replacingOccurrences(of: "\"", with: "\\\"")
            let script = """
            display notification "\(escapedBody)" with title "\(escapedTitle)" sound name "Submarine"
            """
            if let appleScript = NSAppleScript(source: script) {
                var err: NSDictionary?
                appleScript.executeAndReturnError(&err)
            }
        }
    }
}
