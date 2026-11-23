import XCTest
@testable import AgentBar

final class ActivityTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)

    private func event(_ name: HookName, session: String = "thread-a", turn: String? = "turn-a",
                       fields: [String: Any] = [:]) throws -> HookEvent {
        var payload: [String: Any] = [
            "hook_event_name": name.rawValue, "session_id": session, "cwd": "/work/agentbar"
        ]
        payload["turn_id"] = turn
        payload.merge(fields) { _, new in new }
        return try JSONDecoder().decode(HookEvent.self, from: JSONSerialization.data(withJSONObject: payload))
    }

    func testApprovalAndInputFollowObservedToolLifecycle() throws {
        var state = ActivityState()
        _ = state.ingest(try event(.prompt), at: start)
        XCTAssertNil(state.selected(at: start)?.plan)
        let shell: [String: Any] = ["tool_name": "Bash", "tool_use_id": "test", "tool_input": ["command": "uv run pytest -q"]]
        _ = state.ingest(try event(.beforeTool, fields: shell), at: start)
        XCTAssertEqual(state.selected(at: start)?.activity, "Running tests")
        XCTAssertEqual(state.presentation(at: start).touchBarTitle(), "AgentBar · Running tests · agentbar")
        _ = state.ingest(try event(.permission, fields: ["tool_name": "Bash"]), at: start)
        XCTAssertEqual(state.selected(at: start)?.phase, .waiting)
        XCTAssertEqual(state.presentation(at: start).icon, .waiting)
        _ = state.ingest(try event(.afterTool, fields: shell), at: start)
        XCTAssertEqual(state.selected(at: start)?.activity, "Working")

        let input: [String: Any] = ["tool_name": "request_user_input", "tool_use_id": "input"]
        _ = state.ingest(try event(.beforeTool, fields: input), at: start)
        XCTAssertEqual(state.selected(at: start)?.activity, "Input requested")
        _ = state.ingest(try event(.afterTool, fields: input), at: start)
        XCTAssertEqual(state.selected(at: start)?.phase, .running)
    }

    func testPlanAndResultAreBoundToTheTurn() throws {
        var state = ActivityState()
        let plan: [String: Any] = [
            "tool_name": "update_plan",
            "tool_input": ["plan": [["step": "A", "status": "completed"], ["step": "B", "status": "pending"]]]
        ]
        _ = state.ingest(try event(.beforeTool, fields: plan), at: start)
        XCTAssertNil(state.selected(at: start)?.plan)
        _ = state.ingest(try event(.afterTool, fields: plan), at: start)
        XCTAssertEqual(state.selected(at: start)?.plan, PlanProgress(completed: 1, total: 2))
        _ = state.ingest(try event(.stop, fields: ["last_assistant_message": "Build succeeded.\nMore details."]), at: start)
        XCTAssertEqual(state.selected(at: start)?.activity, "Build succeeded.")
        let display = state.presentation(at: start)
        XCTAssertEqual(display.icon, .completed)
        XCTAssertEqual(display.touchBarTitle(textIcon: true),
                       "AgentBar · ✓ Completed · agentbar · 1/2 steps · Build succeeded.")

        _ = state.ingest(try event(.prompt, turn: "turn-b"), at: start)
        XCTAssertFalse(state.ingest(try event(.stop), at: start))
        XCTAssertNil(state.selected(at: start)?.plan)
        XCTAssertEqual(state.selected(at: start)?.phase, .running)
    }

    func testSelectionPrioritizesWaitingAndHonorsManualChoice() throws {
        var state = ActivityState()
        _ = state.ingest(try event(.permission, session: "first"), at: start)
        _ = state.ingest(try event(.prompt, session: "second"), at: start.addingTimeInterval(1))
        XCTAssertEqual(state.selected(at: start)?.id, "first")
        XCTAssertTrue(state.selectNext(at: start))
        XCTAssertEqual(state.selected(at: start)?.id, "second")
        state.selectedID = nil

        _ = state.ingest(try event(.stop, session: "third"), at: start.addingTimeInterval(2))
        let later = start.addingTimeInterval(TaskActivity.activityLifetime + 2)
        XCTAssertEqual(state.selected(at: later)?.id, "third")
        XCTAssertEqual(state.tasks.first(where: { $0.id == "first" })?.phaseLabel(at: later), "Last seen waiting")
    }

    func testInterruptionRejectsLateToolResultsAndAllowsNewTurn() throws {
        var state = ActivityState()
        _ = state.ingest(try event(.prompt), at: start)
        _ = state.ingest(try event(.interrupt), at: start)
        XCTAssertFalse(state.ingest(try event(.afterTool), at: start))
        XCTAssertFalse(state.ingest(try event(.stop), at: start))
        XCTAssertEqual(state.selected(at: start)?.phase, .interrupted)
        _ = state.ingest(try event(.model, turn: "turn-b"), at: start)
        _ = state.ingest(try event(.sessionEnd, turn: nil), at: start)
        XCTAssertEqual(state.selected(at: start)?.phase, .ended)
    }

    func testStoreNotifiesAcrossAtomicReplacement() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ActivityStore(directory: directory)
        let firstWrite = expectation(description: "Watcher sees initial snapshot")
        let secondWrite = expectation(description: "Watcher sees replacement snapshot")
        var observed: [Phase] = []
        let watch = try store.watch {
            guard let phase = (try? store.read())?.selected()?.phase, observed.last != phase else { return }
            observed.append(phase)
            if phase == .running { firstWrite.fulfill() }
            if phase == .completed { secondWrite.fulfill() }
        }
        defer { watch.cancel() }
        let prompt = try event(.prompt)
        let stop = try event(.stop)
        try store.update { $0.ingest(prompt) }
        wait(for: [firstWrite], timeout: 2)
        try store.update { $0.ingest(stop) }
        wait(for: [secondWrite], timeout: 2)
    }

    func testConfigurationMergeAndRemovalPreserveOtherHooks() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("hooks.json")
        let original = Data(#"{"description":"Existing","hooks":{"Stop":[{"hooks":[{"type":"command","command":"true"}]}]}}"#.utf8)
        try original.write(to: file)
        let config = HookConfiguration(executable: URL(fileURLWithPath: "/A User's Apps/AgentBar"), directory: directory)

        XCTAssertTrue(try config.update(installing: true))
        XCTAssertFalse(try config.update(installing: true))
        let installed = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? NSDictionary)
        let groups = try XCTUnwrap(installed["hooks"] as? [String: [[String: Any]]])
        XCTAssertEqual(groups["Stop"]?.count, 2)
        let handler = try XCTUnwrap((groups["Stop"]?.last?["hooks"] as? [[String: Any]])?.first)
        XCTAssertEqual(handler["command"] as? String, #"'/A User'"'"'s Apps/AgentBar' hook"#)
        XCTAssertTrue(try config.update(installing: false))
        XCTAssertFalse(try config.update(installing: false))
        let restored = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? NSDictionary)
        XCTAssertEqual(restored, try JSONSerialization.jsonObject(with: original) as? NSDictionary)
    }
}
