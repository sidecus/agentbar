# AgentBar

AgentBar is a native macOS menu bar utility for local Codex chats. It uses Codex lifecycle hooks to show running, waiting, completed, and interrupted turns. The menu shows recent tasks, and opening a task takes you to that chat in the ChatGPT desktop app.

## Build and connect to Codex

Requires macOS 13 or later, Xcode or its command-line tools with Swift 5.9 or later, and a Codex version that supports the configured hooks.

```sh
./scripts/build-app.sh
open dist/AgentBar.app
```

Keep the app at its intended location before installing hooks. Codex calls the executable by absolute path.

```sh
./dist/AgentBar.app/Contents/MacOS/AgentBar install-hooks
```

Review and trust the AgentBar commands in ChatGPT desktop under **Settings → Hooks**, or use `/hooks` in the Codex CLI. Then send a new message in a local Codex chat. If the hooks don't appear, relaunch Codex and check Settings again. The installer adds only AgentBar entries to `$CODEX_HOME/hooks.json` or `~/.codex/hooks.json` and preserves existing entries. Use `hooks-config` to print the definitions, or `uninstall-hooks` to remove the entries from this install path. [Codex hooks](https://learn.chatgpt.com/docs/hooks)

Open the **AgentBar** menu to see the current task, connected agents, and Codex quota. Select a chat under **Show Task** or switch back to **Automatic**. Automatic selection favors the most recently updated waiting chat, then the most recently active running chat, then a finished chat.

The menu reads five-hour and weekly quota from the signed-in local Codex account. It fetches when opened and reuses recent results for one minute. Each available window shows the percentage left and the reset time when Codex provides one. Use the refresh button to request an update. Plans that omit a window show **Not reported**. [Codex App Server rate limits](https://learn.chatgpt.com/docs/app-server#6-rate-limits-chatgpt)

## Control Strip status

On a Mac with a Touch Bar and the Control Strip enabled, AgentBar adds a status button beside the system controls at launch. It pairs the icon with short labels such as **Busy**, **Wait**, and **Done**. Tap it to open the selected chat in Codex. The item also works when other apps are in front. Use **Show in Control Strip** in the AgentBar menu to toggle it.

This feature uses an undocumented macOS interface. If Apple changes it, the menu bar is available for checking activity. For the macOS setting, see [Change Touch Bar settings on Mac](https://support.apple.com/en-us/guide/mac-help/-mchlc050704e/mac).

## Optional BetterTouchTool widget

BetterTouchTool can show more activity detail across apps while its global Touch Bar is active. [BetterTouchTool Touch Bar basics](https://docs.folivora.ai/docs/touch-bar/basics/)

1. In BetterTouchTool, create a **Shell Script Widget** under the global **Touch Bar** configuration. Set the interpreter to `/bin/sh`, paste the command below with your app's absolute path, and enable running it on initialization. Leave periodic refresh off.

   ```sh
   "/absolute/path/to/AgentBar.app/Contents/MacOS/AgentBar" status
   ```

2. Give the widget a **Run Terminal Command (Background)** action for taps. Use the same command with `open-task` in place of `status`. Add a separate button with `next-task` if you want to switch chats from the Touch Bar.
3. Enable external scripting and the Unix socket in BetterTouchTool's scripting settings. AgentBar uses the bundled `bttcli` with the default socket settings. This prototype's bridge works with configurations that don't require a scripting shared secret. [BetterTouchTool command-line interface](https://docs.folivora.ai/docs/scripting/cli/)
4. Copy the widget UUID from BetterTouchTool and run the command below with it. Relaunch AgentBar, then show BetterTouchTool's Touch Bar. AgentBar pushes widget updates when the title changes.

   ```sh
   defaults write dev.agentbar.AgentBar bttWidgetID -string YOUR_WIDGET_UUID
   ```

   To disconnect the widget, delete that preference with `defaults delete dev.agentbar.AgentBar bttWidgetID` and relaunch AgentBar.

## What the status reflects

- Step counts come from `update_plan` tool events. A turn without a reported plan has no count.
- Waiting reflects a `PermissionRequest` or an observed blocking `request_user_input` tool call. The hook coverage depends on the Codex client and tool path. Hosted tools and requests that bypass these hooks may only show general running activity. A separate hook that handles an approval can cause a brief waiting indicator. [Codex tool coverage](https://learn.chatgpt.com/docs/hooks#tool-coverage)
- AgentBar marks running or waiting statuses as **Last seen** after 30 minutes without a signal. Opening a chat uses the documented local-thread link. Cloud or remote chats require activity hooks on the machine running AgentBar and a matching local chat for that link to work. [Codex deep links](https://learn.chatgpt.com/docs/app/commands#deep-links)
- The app keeps up to 30 recent chats in a local snapshot under `~/Library/Application Support/AgentBar`. It records project folder names, chat and turn IDs, activity labels, step counts, and a short first line from the completed reply. That line can appear on the Touch Bar. The snapshot omits raw prompts, commands, tool results, and transcripts.

Run `swift test` to check the state transitions, event-driven file watcher, and hook installer.
