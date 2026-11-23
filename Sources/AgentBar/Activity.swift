import Foundation

enum HookName: String, Decodable, CaseIterable {
    case prompt = "UserPromptSubmit"
    case model = "PreModelRequest"
    case beforeTool = "PreToolUse"
    case permission = "PermissionRequest"
    case afterTool = "PostToolUse"
    case stop = "Stop"
    case interrupt = "Interrupt"
    case sessionEnd = "SessionEnd"
}

struct HookEvent: Decodable {
    struct ToolInput: Decodable {
        let command: String?
        let plan: [PlanStep]?
    }

    struct PlanStep: Decodable {
        let status: String
    }

    let hook_event_name: HookName
    let session_id: String
    let turn_id: String?
    let cwd: String
    let tool_name: String?
    let tool_use_id: String?
    let last_assistant_message: String?
    private let tool_input: Input?

    // Some MCP tools accept arbitrary JSON values as their input.
    private struct Input: Decodable {
        let value: ToolInput?

        init(from decoder: Decoder) throws {
            value = try? ToolInput(from: decoder)
        }
    }

    var input: ToolInput? { tool_input?.value }
    var project: String { compact(URL(fileURLWithPath: cwd).lastPathComponent, limit: 36) ?? CodexHarness.name }

    var activity: String {
        switch tool_name {
        case "apply_patch": return "Editing files"
        case "Bash":
            let command = String((input?.command ?? "").prefix(4000))
            let testCommand = #"(^|[;&|\n]\s*)(?:(?:uv run|uvx|poetry run|python3? -m|bundle exec|npx)\s+)?(?:pytest|vitest|jest|rspec|cargo test|go test|swift test|xcodebuild test|flutter test|(?:npm|pnpm|bun|yarn|deno)(?: run)? test)(?=\s|$|[;&|])"#
            return command.range(of: testCommand, options: .regularExpression) == nil
                ? "Running a command" : "Running tests"
        case "update_plan": return "Updating plan"
        case "spawn_agent": return "Starting a subagent"
        default: return "Using a tool"
        }
    }

    var planProgress: PlanProgress? {
        guard tool_name == "update_plan", let steps = input?.plan, !steps.isEmpty,
              steps.allSatisfy({ ["completed", "in_progress", "pending"].contains($0.status) })
        else { return nil }
        return PlanProgress(completed: steps.filter { $0.status == "completed" }.count, total: steps.count)
    }
}

struct PlanProgress: Codable, Equatable {
    let completed: Int
    let total: Int

    var label: String { "\(completed)/\(total) steps" }
}

enum Phase: String, Codable {
    case running = "Running"
    case waiting = "Waiting"
    case completed = "Completed"
    case interrupted = "Interrupted"
    case ended = "Ended"

    var isActive: Bool { self == .running || self == .waiting }

    var priority: Int {
        switch self {
        case .waiting: return 0
        case .running: return 1
        case .completed, .interrupted, .ended: return 2
        }
    }
}

struct TaskActivity: Codable, Identifiable {
    struct ToolCall: Codable {
        let id: String
        let label: String
        let waitsForInput: Bool
    }

    static let activityLifetime: TimeInterval = 30 * 60

    let id: String
    var project: String
    var turnID: String?
    var previousTurns: [String] = []
    var updatedAt: Date
    var terminalPhase: Phase?
    var tools: [ToolCall] = []
    var approvalTool: String?
    var plan: PlanProgress?
    var result: String?

    var phase: Phase {
        if let terminalPhase { return terminalPhase }
        return approvalTool != nil || tools.contains(where: \.waitsForInput) ? .waiting : .running
    }

    var activity: String {
        switch phase {
        case .running: return tools.last?.label ?? "Working"
        case .waiting: return approvalTool != nil ? "Approval requested" : "Input requested"
        case .completed: return result ?? "Turn finished"
        case .interrupted: return "Turn stopped"
        case .ended: return "Session closed"
        }
    }

    var expiry: Date? {
        phase.isActive ? updatedAt.addingTimeInterval(Self.activityLifetime) : nil
    }

    func isStale(at date: Date) -> Bool {
        expiry.map { $0 <= date } ?? false
    }

    func phaseLabel(at date: Date) -> String {
        isStale(at: date) ? "Last seen \(phase.rawValue.lowercased())" : phase.rawValue
    }

    var threadURL: URL {
        // The ID is validated before it enters the store.
        var url = URLComponents()
        url.scheme = "codex"
        url.host = "threads"
        url.path = "/\(id)"
        return url.url!
    }

    mutating func apply(_ event: HookEvent, at date: Date) -> Bool {
        if let incomingTurn = event.turn_id, incomingTurn != turnID {
            guard !previousTurns.contains(incomingTurn) else { return false }
            if let turnID {
                guard event.hook_event_name == .prompt || event.hook_event_name == .model else { return false }
                previousTurns = Array((previousTurns + [turnID]).suffix(8))
            }
            turnID = incomingTurn
            terminalPhase = nil
            tools = []
            approvalTool = nil
            plan = nil
            result = nil
        }

        switch event.hook_event_name {
        case .prompt, .model:
            if let terminalPhase {
                // Another Stop hook may have continued the same turn.
                guard terminalPhase == .completed else { return false }
                self.terminalPhase = nil
                result = nil
            }
            approvalTool = nil
        case .beforeTool:
            guard terminalPhase == nil else { return false }
            let id = event.tool_use_id ?? event.tool_name ?? "unknown"
            tools.removeAll { $0.id == id }
            tools.append(ToolCall(id: id, label: event.activity, waitsForInput: event.tool_name == "request_user_input"))
            tools = Array(tools.suffix(32))
        case .permission:
            guard terminalPhase == nil else { return false }
            approvalTool = event.tool_name ?? "unknown"
        case .afterTool:
            guard terminalPhase == nil else { return false }
            let id = event.tool_use_id ?? event.tool_name ?? "unknown"
            tools.removeAll { $0.id == id }
            if approvalTool == (event.tool_name ?? "unknown") { approvalTool = nil }
            if let plan = event.planProgress { self.plan = plan }
        case .stop:
            guard terminalPhase != .interrupted, terminalPhase != .ended else { return false }
            terminalPhase = .completed
            let firstLine = event.last_assistant_message?.split(whereSeparator: \.isNewline).first
            result = firstLine.flatMap { compact(String($0), limit: 100) }
        case .interrupt:
            terminalPhase = .interrupted
            result = nil
        case .sessionEnd:
            guard terminalPhase == nil else { return false }
            terminalPhase = .ended
        }
        if terminalPhase != nil {
            approvalTool = nil
            tools = []
        }
        project = event.project
        updatedAt = date
        return true
    }
}

struct ActivityState: Codable {
    var tasks: [TaskActivity] = []
    var selectedID: String?

    mutating func ingest(_ event: HookEvent, at date: Date = Date()) -> Bool {
        guard isIdentifier(event.session_id),
              event.turn_id.map(isIdentifier) ?? (event.hook_event_name == .sessionEnd)
        else { return false }

        if let index = tasks.firstIndex(where: { $0.id == event.session_id }) {
            guard tasks[index].apply(event, at: date) else { return false }
        } else {
            guard event.hook_event_name != .sessionEnd else { return false }
            var task = TaskActivity(id: event.session_id, project: event.project, updatedAt: date)
            guard task.apply(event, at: date) else { return false }
            tasks.append(task)
        }
        tasks = Array(ordered(at: date).prefix(30))
        if !tasks.contains(where: { $0.id == selectedID }) { selectedID = nil }
        return true
    }

    func ordered(at date: Date = Date()) -> [TaskActivity] {
        tasks.sorted { left, right in
            let leftPriority = left.isStale(at: date) ? 3 : left.phase.priority
            let rightPriority = right.isStale(at: date) ? 3 : right.phase.priority
            if leftPriority != rightPriority { return leftPriority < rightPriority }
            if left.updatedAt != right.updatedAt { return left.updatedAt > right.updatedAt }
            return left.id < right.id
        }
    }

    func selected(at date: Date = Date()) -> TaskActivity? {
        tasks.first { $0.id == selectedID } ?? ordered(at: date).first
    }

    mutating func selectNext(at date: Date = Date()) -> Bool {
        let sorted = ordered(at: date)
        guard sorted.count > 1, let current = selected(at: date),
              let index = sorted.firstIndex(where: { $0.id == current.id })
        else { return false }
        selectedID = sorted[(index + 1) % sorted.count].id
        return true
    }

    func presentation(at date: Date = Date(), unavailable: Bool = false) -> ActivityPresentation {
        ActivityPresentation(task: selected(at: date), date: date, unavailable: unavailable)
    }
}

func isIdentifier(_ value: String) -> Bool {
    value.range(of: #"\A[A-Za-z0-9_-]{1,128}\z"#, options: .regularExpression) != nil
}

func compact(_ raw: String, limit: Int) -> String? {
    let safe = raw.unicodeScalars.filter {
        !CharacterSet.controlCharacters.contains($0) || CharacterSet.whitespacesAndNewlines.contains($0)
    }
    let text = String(String.UnicodeScalarView(safe)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    guard !text.isEmpty else { return nil }
    return text.count <= limit ? text : String(text.prefix(limit - 1)) + "…"
}
