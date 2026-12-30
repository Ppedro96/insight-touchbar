# Insight Touch Bar

**Your Claude, Codex and Antigravity limits on the MacBook Touch Bar, plus what the agent is doing right now.**

![Agent working, limits on the side](docs/trabalhando.png)

*Português: [README.md](README.md). The images are in Portuguese; the app follows your Mac's language (Portuguese or English).*

Weekly limits tend to show up once they are gone. Here they stay on the Touch Bar all the time: green up to 79%, orange from 80%, red from 95%.

## What you see

- **Idle:** how much of the week each one has used and when it resets.

  ![Weekly limits](docs/limites.png)

- **Agent working:** its mascot moves, with the current action and how long it has been running. The limits shrink to the side and stay there.
- **In apps with their own Touch Bar** (Finder, browsers, Adobe): the bar is theirs, and the limits live in a Control Strip button.

  ![Control Strip button](docs/mostrador.png)

- **Permission requests from Claude Code or Codex:** shown over any app, with Deny and Allow.

The limits use the icon of the app installed on your Mac. No third-party icon ships in this repository: without the app you get the mascot, as in the images here.

## Old numbers never look current

Every reading carries the time it was taken. After 15 minutes without a new one, the number turns gray and shows its age:

![Reading from 22 hours ago](docs/antigo.png)

This came from a mistake of ours. When Codex did not answer, the app fell back to the last local record and showed 26% in green. Real usage was 97%, spent on another machine.

## Install

You need a MacBook Pro with a Touch Bar, macOS 13 or later and Apple's command line tools (`xcode-select --install`).

```bash
git clone https://github.com/Ppedro96/insight-touchbar
cd insight-touchbar
./install.sh
```

It builds, installs to `/Applications` and starts at login. `./uninstall.sh` removes it from login and keeps the app zipped in `backups/`.

To let it see when Claude Desktop finishes or asks for permission, and to paste screenshots and prompts, allow it in System Settings > Privacy & Security > Accessibility. If the app is not on the list, click + and pick it from Applications. The limits work without it.

## Where each number comes from

| | Source |
|---|---|
| **Codex** | The `codex app-server` bundled with the app, every 5 minutes. If it does not answer, the record in `~/.codex`. |
| **Claude** | The file [Insight Notch](https://github.com/Ppedro96/insight-notch) writes to `~/.pedroops/claude_usage_cache.json`. Without it you see "no reading". |
| **Antigravity** | A command of yours. Only shown if you set it up. |

The app makes no network connection of its own and reads no passwords or cookies.

### Antigravity

`agy` does not report its quota outside its own screen yet. Create an executable at `~/.config/insight-touchbar/antigravity` that prints the weekly usage, with times in Unix seconds. It runs every 5 minutes.

```json
{"week": 42.5, "resetsAt": 1800000000, "readAt": 1799990000}
```

## Permission requests

These work with Insight Notch's [`PedroAgentBridgeHook.js`](https://github.com/Ppedro96/insight-notch/blob/main/Scripts/PedroAgentBridgeHook.js) hook. Answer in one place and it clears in the other.

- Buttons only work 0.7 seconds after they appear, so a stray touch approves nothing.
- Commands that delete, stop or overwrite (`rm -rf`, `git push --force`, `docker rm`, `DROP TABLE`, `sudo`) ask for a second tap. The check covers the whole text, not just the part that fits on the bar.
- It is a list of patterns, not a guarantee. A command it does not know goes through with one tap.

To see which tool Claude Code is using, `python3 hooks.py install` adds a hook to `~/.claude/settings.json`, with a backup first. `uninstall` removes it.

## Settings

```bash
defaults write marketing.insight360.touchbar appIcons "none"         # mascots in the limits too
defaults write marketing.insight360.touchbar show5h -bool YES        # show the 5-hour window
defaults write marketing.insight360.touchbar lang en                 # force the language
defaults write marketing.insight360.touchbar ownBar.com.app.x -bool NO  # use our bar in that app
launchctl kickstart -k gui/$(id -u)/marketing.insight360.touchbar    # restart to apply
```

Tapping the limits opens new chat, screenshot, saved prompts and sessions. Prompts live in `~/.config/insight-touchbar/prompts.json`.

## Limitations

- It uses the private Touch Bar API. A macOS update can break it.
- We run it on an M1 MacBook Pro with macOS 27.4. Intel Macs are untested.
- It depends on Codex's internal format and on Claude Desktop's button labels, in Portuguese and English.

## Test

```bash
./test.sh            # 69 cases, without touching the Touch Bar or the installed app
./test.sh --imagens  # redraws the images here, with made-up numbers
```

## License

[MIT](LICENSE). Claude, Codex and Antigravity are trademarks of their owners. This project is neither theirs nor affiliated with them.
