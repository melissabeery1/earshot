# Setting up Earshot with Claude

This page is written for Claude. Someone opened Claude Code and said something like "Set up Earshot from github.com/melissabeery1/earshot". Here's how to do it for them. Keep your messages short and plain: most people asking are not engineers.

## 1. Before anything changes

Tell them, in a few lines, what's about to happen, and get their OK:

- Earshot goes in `~/earshot` unless they name another folder.
- It installs Whisper, ffmpeg, Python 3.13 and Hammerspoon with Homebrew, and downloads two speech models (about 575 MB, once).
- It adds five lines to `~/.hammerspoon/init.lua`, after saving their old one as `init.lua.before-earshot`.
- Their voice and calls stay on their Mac. Only call transcripts go to Claude, and only for the review and follow-ups.

## 2. Get the code and run the installer

```bash
git clone https://github.com/melissabeery1/earshot.git ~/earshot
cd ~/earshot
./install.sh --dry     # optional: shows every step without changing anything
./install.sh
```

If `~/earshot` already exists and is this repo, run `git pull` there instead of cloning.

The installer is safe to run again. Its exit code tells you what to do next:

| Exit | Meaning | What to do |
|---|---|---|
| 0 | Done | Go to step 3 |
| 10 | Apple's developer tools are missing | Run `xcode-select --install`, ask them to click Install in the window that opens, wait until they say it finished, then run `./install.sh` again |
| 11 | Homebrew is missing | Its installer asks for their Mac password, so they run it in Terminal themselves. Give them the command the installer printed, wait for them, then run `./install.sh` again |
| 12 | This Mac can't run Earshot | It needs Apple Silicon and macOS 15 or later. Say so plainly and stop |

Anything else: read the error, fix what you can, and tell them what happened.

## 3. Walk them through the permissions

macOS only lets the person at the Mac grant these. Open each page for them, then say exactly what to click:

```bash
open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
open "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
```

1. **Accessibility:** turn on Hammerspoon. This is what makes the Fn key work and pastes the text.
2. **Screen & System Audio Recording:** turn on Hammerspoon. This records the other side of calls.
3. **Microphone, Calendars and Reminders** are asked for the first time each is used. Tell them to click Allow.

After they've turned things on, Hammerspoon may need a restart: `killall Hammerspoon; open -a Hammerspoon`.

## 4. The call review's sign-in

The review and follow-ups run on their own Claude plan through a long-lived sign-in. Ask them to run this **in Terminal, not here**, so the token never passes through this chat:

```bash
cd ~/earshot && ./save-review-token.sh
```

Never ask for the token, read `~/.config/call-review/claude-token`, or print it. If they'd rather skip reviews, set `"call_reviews": false` and `"follow_ups": false` in `settings.json`. They still get dictation, transcripts and scorecards.

## 5. Make it theirs

- Ask for names and words Whisper might get wrong (their own name, their company, people they talk to, product names) and add them to `words.txt`, comma-separated.
- If they use Google Calendar for meetings, tell them to add the account under System Settings › Internet Accounts with Calendars switched on.
- `settings.json` turns each part on or off. Everything is on by default.

## 6. Try it together

Ask them to click into any text box, hold **Fn**, say a sentence, and let go. The words should appear in about a second and a half. If nothing happens, Accessibility is almost always the reason: check step 3.

Then point them to the face icon in the menu bar, where everything else lives, and to the README's [What it does](README.md#what-it-does) section.

## Ground rules

- Don't use their calls or transcripts for anything but what they ask.
- Don't change `~/.hammerspoon/init.lua` beyond the installer's lines without asking.
- Before recording anyone, they should read [Before you record anyone](README.md#before-you-record-anyone).
