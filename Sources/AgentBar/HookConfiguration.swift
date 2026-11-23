import Foundation

struct HookConfiguration {
    let executable: URL
    let directory: URL

    static var local: HookConfiguration {
        let override = ProcessInfo.processInfo.environment["CODEX_HOME"]
        let directory = override.map { URL(fileURLWithPath: $0, isDirectory: true) } ??
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex", isDirectory: true)
        let executable = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
        return HookConfiguration(executable: executable.standardizedFileURL, directory: directory)
    }

    private var group: NSDictionary {
        let escapedPath = executable.path.replacingOccurrences(of: "'", with: "'\"'\"'")
        return ["hooks": [["type": "command", "command": "'\(escapedPath)' hook", "timeout": 3]]]
    }

    private var file: URL { directory.appendingPathComponent("hooks.json") }

    func standalone() throws -> Data {
        let events = Dictionary(uniqueKeysWithValues: HookName.allCases.map { ($0.rawValue, [group]) })
        return try serialize(["hooks": events])
    }

    func update(installing: Bool) throws -> Bool {
        let fm = FileManager.default
        if installing {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        } else if !fm.fileExists(atPath: directory.path) {
            return false
        }

        return try withFileLock(directory.appendingPathComponent(".agentbar-hooks.lock")) {
            let original: Data?
            do {
                original = try Data(contentsOf: file)
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                original = nil
            }
            var config: [String: Any] = [:]
            if let original {
                guard let object = try JSONSerialization.jsonObject(with: original) as? [String: Any] else {
                    throw ConfigurationError.invalidFile
                }
                config = object
            }
            var events: [String: Any] = [:]
            if let hooks = config["hooks"] {
                guard let object = hooks as? [String: Any] else { throw ConfigurationError.invalidFile }
                events = object
            }

            var changed = false
            for event in HookName.allCases {
                var groups: [NSDictionary] = []
                if let existing = events[event.rawValue] {
                    guard let array = existing as? [NSDictionary] else { throw ConfigurationError.invalidFile }
                    groups = array
                }
                if installing && !groups.contains(group) {
                    groups.append(group)
                } else if !installing && groups.contains(group) {
                    groups.removeAll { $0 == group }
                } else {
                    continue
                }
                events[event.rawValue] = groups.isEmpty ? nil : groups
                changed = true
            }
            guard changed else { return false }
            config["hooks"] = events
            try serialize(config).write(to: file, options: .atomic)
            return true
        }
    }

    private func serialize(_ config: [String: Any]) throws -> Data {
        var data = try JSONSerialization.data(
            withJSONObject: config, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        data.append(10)
        return data
    }
}

enum ConfigurationError: LocalizedError {
    case invalidFile

    var errorDescription: String? {
        "Expected a JSON object with hook groups in hooks.json."
    }
}
