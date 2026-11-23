import Foundation

enum AgentBarBrand {
    static let name = "AgentBar"
}

enum CodexHarness {
    static let name = "Codex"
    static let bundleIdentifiers = ["com.openai.codex", "com.openai.chat"]
}

enum ActivityIcon {
    case idle, running, waiting, completed, stopped, stale, unavailable

    var artwork: (symbol: String, text: String) {
        switch self {
        case .idle: return ("waveform.path", "○")
        case .running: return ("bolt.fill", "▶")
        case .waiting: return ("exclamationmark.circle.fill", "!")
        case .completed: return ("checkmark.circle.fill", "✓")
        case .stopped: return ("stop.circle.fill", "■")
        case .stale: return ("clock", "◷")
        case .unavailable: return ("exclamationmark.triangle.fill", "!")
        }
    }
}

struct ActivityPresentation {
    let task: TaskActivity?
    let date: Date
    let unavailable: Bool

    var status: String {
        task?.phaseLabel(at: date) ?? (unavailable ? "Unavailable" : "Idle")
    }

    var icon: ActivityIcon {
        guard let task else { return unavailable ? .unavailable : .idle }
        if task.isStale(at: date) { return .stale }
        switch task.phase {
        case .running: return .running
        case .waiting: return .waiting
        case .completed: return .completed
        case .interrupted, .ended: return .stopped
        }
    }

    var heading: String {
        task.map { "\($0.project) · \(status)" } ?? status
    }

    var detail: String {
        if unavailable { return "Could not read local activity" }
        guard let task else { return "Waiting for a \(CodexHarness.name) hook event" }
        if task.isStale(at: date) { return "No recent activity from \(CodexHarness.name)" }
        return [task.activity, task.plan?.label].compactMap { $0 }.joined(separator: " · ")
    }

    func touchBarTitle(textIcon: Bool = false) -> String {
        var statusText = status
        if let task, !task.isStale(at: date) {
            switch task.phase {
            case .running where task.activity != "Working":
                statusText = task.activity
            case .waiting:
                statusText = "\(status) · \(task.activity)"
            default:
                break
            }
        }
        if textIcon { statusText = "\(icon.artwork.text) \(statusText)" }
        var parts = [AgentBarBrand.name, statusText]
        if let task {
            parts.append(compact(task.project, limit: 18) ?? CodexHarness.name)
            if !task.isStale(at: date) {
                if let plan = task.plan { parts.append(plan.label) }
                if let result = task.result.flatMap({ compact($0, limit: 28) }) { parts.append(result) }
            }
        }
        return parts.joined(separator: " · ")
    }
}
