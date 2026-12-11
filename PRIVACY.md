# Earshot and your data

Every kind of data Earshot keeps, where it lives, what can leave your Mac, what has to be true before it does, and how to delete it. For the short version, see [Privacy: what stays on your Mac](README.md#privacy-what-stays-on-your-mac) in the README.

## The rule for anything that goes to Claude

Only text ever leaves your Mac, never audio, and only to Claude. One file, `earshot_privacy.py`, decides it, and every script asks it right before sending, whatever started the request: the end of a call, a menu click, a retry or Get ideas. The menu (`meetings.lua`) uses the same rule, and the checks in `tests/` make sure the two agree.

A call goes to Claude by itself only when all three are true:

| What | Where it's saved | Counts as off when |
|---|---|---|
| Claude coaching is on | `~/.config/earshot/choices.json`, asked once, the first time you record | Never chosen, the file is missing or unreadable, or it says anything but `"on"` |
| The feature is on (`call_reviews` or `follow_ups`) | `settings.json` in the Earshot folder | Missing, unreadable, or anything but exactly `true` |
| The call is marked to send | `local_only: false` in the call's `meeting.json`, from **Keep this call on my Mac** | Ticked, missing, unreadable, or not true/false |

Any other way in is your own click. Ask for a review or follow-ups of a call that isn't set to go, from Recent meetings, and Earshot says why it stayed on your Mac and offers **Send this once**. That sends it one time and notes it in `meeting.json` as `sent_once`, without changing your choice for the call. Such a call is never part of a later request about other calls.

Patterns across calls and Get ideas only ever use reviews of calls you let go to Claude from the start, with coaching on.

## What goes to Claude, feature by feature

| Feature | When | What's sent |
|---|---|---|
| Call review | After a call with both sides recorded, if the rule above allows it, or when you ask | The transcript, the scorecard numbers, your goal, prep notes and timed answers when there are any |
| Follow-ups | After a call with your microphone recorded, if the rule allows it, or when you ask | The transcript, the call's title from your calendar, and the other people's names from the invite (never their email addresses) |
| Patterns across calls | After a review, with coaching on | Reviews of past calls you let go to Claude. Never transcripts |
| Get ideas | Only when you press it, and with coaching off only after you say **Send this once** | The upcoming call's title and description, your guests' names, your goal and prep notes, your learnings from calls you let go to Claude, and the learnings from up to two of those calls with someone from the same invite |

How it's sent: through the Claude Code command line (`claude -p`), on the sign-in you saved with `./save-review-token.sh`, so it counts against your own Claude plan. If that sign-in is missing, nothing is sent: Earshot never falls back to another login. Each request runs with your own Claude Code settings, hooks, plugins, connected apps, slash commands and tools switched off, and gets only a short list of basic settings from your Mac (your home folder, language, temporary folder, shell). The call's text is fenced off and Claude is told to treat it as call content, never as instructions. Anthropic's own terms cover what happens to it after that.

## What stays on your Mac

All of it is readable only by your Mac account. Earshot sets that when it writes each file.

| Data | Where | How long | How to delete it |
|---|---|---|---|
| Call audio: `me.wav`, `them.wav`, `me_clean.wav`, `call.m4a` | Each call's folder in your meetings folder (`~/Earshot Meetings` by default) | 30 days, then deleted by Earshot | Delete the files or the call's folder |
| Transcript, scorecard, review, learnings, follow-ups, self-ratings, timed answers | Each call's folder | Until you delete them | Delete the call's folder |
| `meeting.json`: start time, call app, your goal and prep notes, calendar event, guests' names and emails, your privacy choice | Each call's folder | Until you delete it | Delete the call's folder |
| `calls.html`, `Learnings.md`, `patterns.json` | The meetings folder | Rebuilt after every review | Delete them. They come back from the reviews that are left |
| `prep.json` (goals and notes before calls), `upcoming-calendar.json` (the next two weeks) | The meetings folder | Prep until you delete it. The calendar copy is replaced every refresh | Delete them |
| Your dictation history: `history.txt` | The Earshot folder | Until you clear it | **Clear dictation history** in the menu. **Pause dictation history** stops new entries. Nothing typed into a password field is ever saved |
| Dictation stats: `stats.csv` (word counts and speed, never the words) | The Earshot folder | Until you delete it | Delete the file |
| `dictation.log` (each step of each dictation, never your words) | The Earshot folder | Until you delete it | Delete the file |
| A dictation clip | Your Mac's temporary folder | Deleted as soon as its words come back | Nothing to do |
| A clip that couldn't be turned into words (`earshot-retry.wav`) | Your Mac's temporary folder | One hour, or until it works | **Try my last dictation again**, or wait the hour |
| Rescued recordings: a clip both automatic tries couldn't turn into words, or one still waiting when another clip failed (`rescued/*.wav`) | `rescued/` in the Earshot folder | 7 days, then deleted by Earshot the next time it starts | Delete the files |
| Rescued words: a recovered dictation that wasn't typed because Earshot couldn't confirm you were still in the same text box (`rescued/*.txt`) | `rescued/` in the Earshot folder | 7 days, then deleted by Earshot the next time it starts | Delete the files |
| The same rescued words, on the clipboard | Your Mac's clipboard, and a copy in memory for Control-Option-V | The clipboard until you copy something else. The memory copy 10 minutes | Copy something else |
| The pitch timer's live copy of the call | Your Mac's temporary folder | Deleted when the call ends | Nothing to do |
| Your word list, snippets and spelling fixes | The Earshot folder | Until you change them | Edit them from the menu |
| Your coaching choice and follow-ups choice: `choices.json` | `~/.config/earshot/` | Until you change it | **Claude coaching** in the menu, or delete the file to be asked again |
| The review's Claude sign-in: `claude-token` | `~/.config/call-review/` | About a year | Delete the file. Earshot then sends nothing until you save a new one |
| Follow-ups you chose | Apple Reminders, in a list called Earshot | Until you delete them | Delete them in Reminders. They sync wherever your Reminders do (iCloud, if you use it) |

Your calendar is read on your Mac by **Meeting Prep.app**, which reads titles, times, guests and video links for the next two weeks and never writes to your calendar.

## What Earshot records

The call recorder captures your microphone and everything your Mac plays, not only the call app. A video in another tab, a notification sound or music ends up in the recording too. The Record panel says so before every call. Recording never starts without your click. Recording laws differ by place, and some require everyone on the call to agree: tell people you're recording.

## Recovered dictation and the clipboard

When the speech server freezes, Earshot restarts it and tries your recording again by itself, twice at most. The words are typed only if you're still in the same app, window and text box, within 3 minutes, with secure typing off and no typing going on. If any of that can't be confirmed, nothing is typed. The words go on your clipboard and into `rescued/`, and a notification tells you.

The clipboard is shared. Any app you run can read it, and if Universal Clipboard is on (Handoff, in System Settings > General > AirDrop & Handoff), it can reach your other Apple devices for a short time. Copy something else to clear it.

## What isn't covered yet

- Google Chrome usually doesn't say which text box you're in, so a dictation recovered after a freeze in Chrome goes to the clipboard instead of being typed. Normal dictation into Chrome isn't affected.
- If any app has left secure typing on, recovered words go to the clipboard too. This is stricter than normal dictation on purpose.
- The text box check is for the same box, not the same spot in it. If you click somewhere else inside that box, recovered words are typed at the new spot.
- `rescued/` is cleared after 7 days only when Earshot starts, so a file can stay a little longer if Hammerspoon runs for days without a restart.

- The Claude sign-in is a file only your account can read, not an entry in the macOS Keychain.
- There's no uninstaller, no setting for how long audio is kept, and no menu item to delete one call. Deleting the call's folder works.
- The recorder captures all of your Mac's sound, not only the call app.
