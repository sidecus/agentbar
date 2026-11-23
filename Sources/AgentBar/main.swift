import AppKit
import Foundation
import OSLog

let logger = Logger(subsystem: "dev.agentbar.AgentBar", category: "activity")
let store = ActivityStore.local

func openCodexTask(_ task: TaskActivity?) -> Bool {
    if let task { return NSWorkspace.shared.open(task.threadURL) }
    for bundleID in CodexHarness.bundleIdentifiers {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return NSWorkspace.shared.open(url)
        }
    }
    return false
}

func receiveHook() {
    // Hooks always exit successfully with neutral JSON and never output their
    // input. A display failure must not affect the turn or approval flow.
    defer { print("{}") }
    do {
        let data = FileHandle.standardInput.readDataToEndOfFile()
        let event = try JSONDecoder().decode(HookEvent.self, from: data)
        try store.update { $0.ingest(event) }
    } catch {
        logger.error("Could not record hook activity: \(error.localizedDescription, privacy: .private)")
    }
}

func runCommand(_ args: [String]) throws -> Int32 {
    switch args {
    case ["hook"]:
        receiveHook()
    case ["status"]:
        print(try store.read().presentation().touchBarTitle(textIcon: true))
    case ["next-task"]:
        try store.update { $0.selectNext() }
    case ["automatic"]:
        try store.update {
            guard $0.selectedID != nil else { return false }
            $0.selectedID = nil
            return true
        }
    case ["open-task"]:
        if !openCodexTask(try store.read().selected()) {
            FileHandle.standardError.write(Data("Could not open Codex.\n".utf8))
            return 1
        }
    case ["hooks-config"]:
        FileHandle.standardOutput.write(try HookConfiguration.local.standalone())
    case ["install-hooks"]:
        let changed = try HookConfiguration.local.update(installing: true)
        if changed { print("Added AgentBar hooks. Review and trust them in Codex Settings → Hooks.") }
        else { print("AgentBar hooks are already configured.") }
    case ["uninstall-hooks"]:
        let changed = try HookConfiguration.local.update(installing: false)
        print(changed ? "Removed AgentBar hook entries." : "No matching AgentBar hook entries.")
    case ["--help"], ["-h"]:
        print("Usage: AgentBar [--preview | status | next-task | automatic | open-task | hooks-config | install-hooks | uninstall-hooks]")
    default:
        FileHandle.standardError.write(Data("Unknown command. Run AgentBar --help for usage.\n".utf8))
        return 2
    }
    return 0
}

let arguments = Array(CommandLine.arguments.dropFirst())
if arguments.isEmpty || arguments == ["--preview"] {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = AgentBarApp(store: store, showMenuOnLaunch: !arguments.isEmpty)
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
} else {
    do {
        exit(try runCommand(arguments))
    } catch {
        FileHandle.standardError.write(Data("AgentBar: \(error.localizedDescription)\n".utf8))
        exit(1)
    }
}
