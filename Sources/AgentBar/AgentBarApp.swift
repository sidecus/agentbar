import AppKit

final class AgentBarApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let controlStripPreference = "showControlStrip"
    private static let menuWidth: CGFloat = 212

    private let store: ActivityStore
    private let showMenuOnLaunch: Bool
    private let menu = NSMenu()
    private let bridge = BetterTouchToolBridge()
    private var statusItem: NSStatusItem?
    private var controlStrip: ControlStripItem?
    private var watcher: DispatchSourceFileSystemObject?
    private var expiryTimer: Timer?
    private var state = ActivityState()
    private var presentation = ActivityState().presentation()

    private let quotaView = CodexQuotaView(frame: NSRect(x: 0, y: 0, width: AgentBarApp.menuWidth, height: 142))
    private lazy var quotaItem: NSMenuItem = {
        let item = NSMenuItem(title: "Codex quota", action: nil, keyEquivalent: "")
        item.view = quotaView
        return item
    }()

    private var showsControlStrip: Bool {
        UserDefaults.standard.object(forKey: Self.controlStripPreference) as? Bool ?? true
    }

    init(store: ActivityStore, showMenuOnLaunch: Bool) {
        self.store = store
        self.showMenuOnLaunch = showMenuOnLaunch
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.menu = menu
        menu.delegate = self
        statusItem = item
        controlStrip = ControlStripItem(target: self, action: #selector(openSelected))
        do {
            watcher = try store.watch { [weak self] in self?.refresh() }
        } catch {
            logger.error("Could not observe activity: \(error.localizedDescription, privacy: .private)")
        }
        refresh()
        controlStrip?.setVisible(showsControlStrip)

        let notifications = NSWorkspace.shared.notificationCenter
        notifications.addObserver(self, selector: #selector(woke), name: NSWorkspace.didWakeNotification, object: nil)
        notifications.addObserver(
            self, selector: #selector(applicationLaunched(_:)), name: NSWorkspace.didLaunchApplicationNotification,
            object: nil
        )
        if showMenuOnLaunch {
            DispatchQueue.main.async { [weak self] in
                self?.statusItem?.button?.performClick(nil)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        controlStrip?.setVisible(false)
    }

    @objc private func woke() { refresh() }

    @objc private func applicationLaunched(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if app?.bundleIdentifier == BetterTouchToolBridge.bundleID {
            bridge.refresh()
            refresh()
        }
    }

    private func refresh() {
        let now = Date()
        do {
            state = try store.read()
            presentation = state.presentation(at: now)
        } catch {
            state = ActivityState()
            presentation = state.presentation(at: now, unavailable: true)
        }
        let image = statusImage(for: presentation)
        let button = statusItem?.button
        button?.image = image
        button?.imagePosition = .imageLeading
        button?.title = " \(AgentBarBrand.name)"
        button?.toolTip = presentation.touchBarTitle()
        button?.setAccessibilityLabel("\(AgentBarBrand.name), \(presentation.status)")
        controlStrip?.update(presentation)

        bridge.publish(presentation.touchBarTitle(textIcon: true))

        expiryTimer?.invalidate()
        if let next = state.tasks.compactMap(\.expiry).filter({ $0 > now }).min() {
            expiryTimer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in self?.refresh() }
            if let expiryTimer { RunLoop.main.add(expiryTimer, forMode: .common) }
        }
    }

    private func statusImage(for display: ActivityPresentation) -> NSImage? {
        NSImage(systemSymbolName: display.icon.artwork.symbol, accessibilityDescription: display.status)
    }

    func menuWillOpen(_ menu: NSMenu) {
        quotaView.refreshIfNeeded()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refresh()
        let now = presentation.date
        menu.removeAllItems()
        menu.addItem(summaryItem())

        menu.addItem(.separator())
        menu.addItem(quotaItem)
        menu.addItem(.separator())
        let harness = CodexHarness.name
        let openTitle = presentation.task == nil ? "Open \(harness)" : "Open Chat in \(harness)"
        menu.addItem(item(openTitle, #selector(openSelected), symbol: "arrow.up.right.square"))
        if !state.tasks.isEmpty {
            let picker = NSMenu()
            let automatic = item("Automatic", #selector(selectTask(_:)), symbol: "waveform.path")
            automatic.state = state.selectedID == nil ? .on : .off
            picker.addItem(automatic)
            picker.addItem(.separator())
            let tasks = state.ordered(at: now)
            let duplicateProjects = Dictionary(grouping: tasks, by: \.project).filter { $0.value.count > 1 }
            for task in tasks {
                let project = duplicateProjects[task.project] == nil ? task.project : "\(task.project) (\(task.id.suffix(6)))"
                let display = ActivityPresentation(task: task, date: now, unavailable: false)
                let choice = item("\(project) · \(display.status)", #selector(selectTask(_:)))
                choice.image = statusImage(for: display)
                choice.representedObject = task.id
                choice.state = state.selectedID == task.id ? .on : .off
                picker.addItem(choice)
            }
            let choose = NSMenuItem(title: "Show Task", action: nil, keyEquivalent: "")
            choose.image = NSImage(systemSymbolName: "list.bullet", accessibilityDescription: nil)
            choose.submenu = picker
            menu.addItem(choose)
        }
        if controlStrip != nil {
            let control = item("Show in Control Strip", #selector(toggleControlStrip), symbol: "rectangle.bottomthird.inset.filled")
            control.state = showsControlStrip ? .on : .off
            menu.addItem(control)
        }
        menu.addItem(.separator())
        menu.addItem(item("Quit \(AgentBarBrand.name)", #selector(NSApplication.terminate(_:)),
                          symbol: "power", key: "q", target: NSApp))
    }

    private func summaryItem() -> NSMenuItem {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: Self.menuWidth, height: 43))
        let icon = NSImageView()
        icon.image = statusImage(for: presentation)
        icon.contentTintColor = .secondaryLabelColor
        icon.translatesAutoresizingMaskIntoConstraints = false

        let heading = NSTextField(labelWithString: presentation.heading)
        heading.font = .systemFont(ofSize: 13, weight: .semibold)
        let detail = NSTextField(labelWithString: presentation.detail)
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor
        for label in [heading, detail] {
            label.lineBreakMode = .byTruncatingTail
            label.toolTip = label.stringValue
            label.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(label)
        }
        view.addSubview(icon)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            icon.centerYAnchor.constraint(equalTo: heading.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 15),
            icon.heightAnchor.constraint(equalTo: icon.widthAnchor),
            heading.topAnchor.constraint(equalTo: view.topAnchor, constant: 4),
            heading.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 7),
            heading.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            detail.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 3),
            detail.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
            detail.trailingAnchor.constraint(equalTo: heading.trailingAnchor)
        ])

        // AppKit measures the item title even when a custom view draws its content.
        let item = NSMenuItem(title: "Task status", action: nil, keyEquivalent: "")
        item.view = view
        return item
    }

    private func item(_ title: String, _ action: Selector, symbol: String? = nil,
                      key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target ?? self
        if let symbol { item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        return item
    }

    private func changeSelection(_ change: (inout ActivityState) -> Bool) {
        do {
            try store.update(change)
            refresh()
        } catch {
            logger.error("Could not update task selection: \(error.localizedDescription, privacy: .private)")
            NSSound.beep()
        }
    }

    @objc private func selectTask(_ sender: NSMenuItem) {
        let id = sender.representedObject as? String
        changeSelection { state in
            if let id, !state.tasks.contains(where: { $0.id == id }) { return false }
            guard state.selectedID != id else { return false }
            state.selectedID = id
            return true
        }
    }

    @objc private func openSelected() {
        if !openCodexTask(presentation.task) { NSSound.beep() }
    }

    @objc private func toggleControlStrip() {
        let visible = !showsControlStrip
        UserDefaults.standard.set(visible, forKey: Self.controlStripPreference)
        controlStrip?.setVisible(visible)
    }
}
