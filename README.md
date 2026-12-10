# AgentBar

AgentBar shows local Codex activity in the macOS menu bar (and TouchBar on older models). See which chat is running, waiting for input, or finished, open it in the ChatGPT desktop app, and check your Codex usage limits.

Support for Claude Code and Grok Build is pending.

## Screenshots

Example activity and quota data.

| Status menu | Touch Bar Control Strip button |
| --- | --- |
| ![AgentBar status menu showing the orbit-demo project running tests and two Codex quota meters](docs/screenshots/status-menu.png) | ![AgentBar Control Strip button showing a lightning bolt and Busy](docs/screenshots/control-strip-button.png) |

## Install from source

You’ll need macOS 13 or later, Xcode or its command-line tools with Swift 5.9 or later, and Codex with support for local hooks. Run these commands from the repository root.

```sh
./scripts/build.sh
./scripts/install.sh
open /Applications/AgentBar.app
```

The build creates `dist/AgentBar.app`. The install script copies it to `/Applications/AgentBar.app` and registers the Codex hooks for your user account.

In ChatGPT desktop, open **Settings → Hooks** and review and trust the AgentBar entries. You can also use `/hooks` in the Codex CLI. Send a message in a local Codex chat to see activity in the menu bar. If the hooks don’t appear, relaunch Codex. [Codex hooks](https://learn.chatgpt.com/docs/hooks)

## Use AgentBar

- Use **Show Task** to follow a specific chat or switch back to **Automatic**.
- The menu shows remaining five-hour and weekly quota when Codex reports those windows.
- On a Mac with a Touch Bar, turn on **Show in Control Strip** and tap the status button to open the selected chat. This feature uses an undocumented macOS interface and depends on your macOS version.

## Update or uninstall

To update, quit AgentBar, rerun the build and install scripts, then reopen the app. The existing hooks use the same installed path.

To uninstall, quit AgentBar and run the command below before moving the app to the Trash.

```sh
/Applications/AgentBar.app/Contents/MacOS/AgentBar uninstall-hooks
```

## Local data

AgentBar keeps recent project folder names, chat and turn IDs, activity status, and short reply previews in `~/Library/Application Support/AgentBar/activity.json`. The snapshot stays on your Mac and omits raw prompts, commands, tool output, and full transcripts.

Run the project’s tests with `swift test`.

## License

[MIT](LICENSE)
