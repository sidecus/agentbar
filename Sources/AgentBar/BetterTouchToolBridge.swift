import AppKit

final class BetterTouchToolBridge {
    static let bundleID = "com.hegenberg.BetterTouchTool"
    private let widget = UserDefaults.standard.string(forKey: "bttWidgetID").flatMap(UUID.init(uuidString:))
    private var pendingTitle: String?
    private var lastTitle: String?
    private var process: Process?

    func refresh() {
        lastTitle = nil
    }

    func publish(_ title: String) {
        guard widget != nil else { return }
        pendingTitle = title
        sendPending()
    }

    private func sendPending() {
        guard process == nil, let widget, let title = pendingTitle, title != lastTitle,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first,
              let cli = app.bundleURL?.appendingPathComponent("Contents/SharedSupport/bin/bttcli")
        else { return }

        let update = Process()
        update.executableURL = cli
        update.arguments = ["update_touch_bar_widget", widget.uuidString, "text=\(title)"]
        update.standardOutput = FileHandle.nullDevice
        update.standardError = FileHandle.nullDevice
        update.terminationHandler = { [weak self] finished in
            let success = finished.terminationStatus == 0
            DispatchQueue.main.async {
                guard let self else { return }
                self.process = nil
                if success { self.lastTitle = title }
                // Only retry when a fresh publish arrives, or if a newer update
                // was queued while this command ran.
                if self.pendingTitle != title { self.sendPending() }
            }
        }
        do {
            try update.run()
            process = update
        } catch {
            logger.error("Could not run BetterTouchTool CLI: \(error.localizedDescription, privacy: .private)")
        }
    }
}
