# AgentBar

AgentBar is a native Swift/AppKit utility for macOS 13 and later. It shows local agent activity in the menu bar and on the Touch Bar. Codex is the current harness and appears under connected agents in the menu. See `README.md` for setup.

## Engineering principles

- **First principles.** Understand the underlying problem before proposing a solution. Challenge assumptions and fix root causes.
- **Keep it simple.** Prefer the smallest solution that fully satisfies the requirements. Reuse existing code where it fits.
- State assumptions when requirements are ambiguous. Document recurring failure modes and add a focused regression check or guardrail when warranted.

## Where to work

| Area | Files |
| --- | --- |
| Codex hooks and CLI | `Sources/AgentBar/main.swift`, `Sources/AgentBar/HookConfiguration.swift` |
| Activity state and persistence | `Sources/AgentBar/Activity.swift`, `Sources/AgentBar/ActivityStore.swift` |
| Status labels and icons | `Sources/AgentBar/ActivityPresentation.swift` |
| App lifecycle and menu bar | `Sources/AgentBar/AgentBarApp.swift` |
| Background Control Strip status | `Sources/AgentBar/ControlStripItem.swift` |
| Codex quota and menu quota section | `Sources/AgentBar/CodexQuota.swift`, `Sources/AgentBar/CodexQuotaView.swift` |
| Optional cross-app Touch Bar widget | `Sources/AgentBar/BetterTouchToolBridge.swift` |
| App bundle and tests | `Resources/`, `scripts/build.sh`, `Tests/AgentBarTests/` |

## Behavior to preserve

- Keep AgentBar as the product name. Identify the harness in the connected agents list and harness-specific controls. Keep hook payloads and thread-link routing specific to each harness. Introduce shared abstractions when another harness needs them.
- Keep status tied to observed events. Show step counts only for an explicit plan, label stale activity as last seen, and preserve the user's manual task selection when another task updates.
- Keep hooks observational. Return a neutral success response even when recording fails. Hook installation and removal should preserve other hooks and leave trust decisions to the user in Codex. Installed commands reference the app executable by absolute path, so treat changes to the bundle or executable path as integration changes.
- Keep updates event-driven. Serialize snapshot writes, replace the snapshot atomically, and watch its parent directory so updates continue after replacement. Check that older snapshots still load when changing stored data.
- Store only the information the UI needs. Keep raw prompts, shell commands, tool output, and transcripts out of the snapshot and logs. Keep the optional BetterTouchTool bridge independent of the menu bar.
- Isolate the undocumented Control Strip API behind runtime checks. Register only AgentBar's own item and remove it when AgentBar quits. For changes to this integration, verify status updates with a different app in front and removal on quit.
- Read Codex quota through the local App Server when the menu opens with stale data or the user refreshes. Compare windows by duration and distinguish missing data from exhausted quota. Keep quota requests separate from the hook path. Deliver UI updates while the menu is tracking so quota appears during the same open session.
- Keep the dropdown width stable between idle and long task summaries. Give the custom summary item a short, constant menu title because AppKit measures it even when the view draws the visible text.

## Unit test, build and publish

```sh
swift test
./scripts/build.sh
```

The build script creates `dist/AgentBar.app`. Use a temporary `AGENTBAR_STATE_DIR` for activity fixtures and a temporary `CODEX_HOME` for hook tests. Test lifecycle, selection, and persistence changes through the existing Swift tests. For UI or packaging changes, build and launch the app bundle. Check the menu and verify Control Strip layout and tap behavior on physical hardware when available. Report any hardware or BetterTouchTool checks that remain unverified.

Once testing is done, you can publish the app with this script. Always confirm with user first before publishing:
```sh
./scripts/publish.sh
```