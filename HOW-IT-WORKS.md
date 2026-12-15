# How Earshot works

What each part does, what you can tune, and how to test it all without a live call. For installing and using Earshot, see the [README](README.md).

- [How it works](#how-it-works)
- [The pieces](#the-pieces)
- [Things you can tune](#things-you-can-tune)
- [Testing without a live call](#testing-without-a-live-call)
- [The checks](#the-checks)

## How it works

```
 Hold Fn ──► dictrec (Swift, built-in mic) ──► whisper-server (model kept loaded) ──► tidy ──► paste

 Calendar ──► Meeting Prep.app ──► upcoming calls ──► prep panel (goal, notes) ──► prep.json

 Call starts ──► record panel (goal filled in) ──► meetcap (Swift, ScreenCaptureKit)
                                                      │  me.wav + them.wav on one clock
                                                      │  live loudness of both sides ──► pitch.lua ──► countdown
                                                      │  live copy of their side ──► whisper-server ──► open question?
                                                      ▼
                  self-rating panel ◄── call ends     meeting_finish.py: echo removal, whisper-cli, transcript.md
                                                      ▼
                                                      meeting_coach.py: timing from the audio, coach.md
                                                      ▼
                                                      meeting_review.py: claude -p with a JSON schema, review.html
                                                      ▼
                                                      meeting_followups.py: claude -p, then Reminders
                                                      ▼
                                                      meeting_history.py: calls.html, patterns across calls

 Recording starts ──► the card (goal, focus, opener, questions from Get ideas) ──► goes away when recording stops

 Event start time, mic off ──► record panel offered once (webinars and livestreams)
```

### The pieces

| File | What it does |
|---|---|
| `dictation.lua` | The Fn key, the speech server, the tidy step, snippets, history and the menu bar icon |
| `meetings.lua` | The record, prep and self-rating panels, the card beside a call, the webinar offer, the calendar refresh, review notifications, the meetings menu |
| `pitch.lua` | The live pitch timer: spots open questions on the other side and runs the one-minute countdown |
| `prompter.lua` | The teleprompter. ffmpeg records the built-in mic to one temporary file, the last 4 seconds go to the speech server every 0.7 seconds, and what comes back is matched against the script to find your place |
| `dictrec/dictrec.swift` | The dictation recorder. It always uses the built-in mic, starts in about 0.1 seconds and keeps recording 0.3 seconds after you let go |
| `meetcap/meetcap.swift` | Records both sides of a call on one clock with ScreenCaptureKit. Reports both sides' loudness five times a second and keeps a live copy of their side for the pitch timer |
| `calcheck/calcheck.swift` | **Meeting Prep.app**, a tiny app with no Dock icon that reads your calendar |
| `earshot_privacy.py` | The one privacy rule every script asks before anything goes to Claude. If anything it needs is missing or unreadable, the call stays on your Mac |
| `meeting_finish.py` | Echo removal, transcription, and merging the two sides into `transcript.md` |
| `meeting_coach.py` | The scorecard: talk time, monologues, overlaps and pauses from the sound, questions from the words |
| `meeting_review.py` | Asks Claude for the review as structured JSON, then builds the review page with timed clips |
| `meeting_followups.py` | Asks Claude for your own follow-ups from a call, checks each one's words against the transcript, and adds the ones you pick to Apple Reminders, looking first for any it already added |
| `meeting_ideas.py` | Get ideas: an opener, things to touch on, questions and the habit to watch, for the prep panel and the card |
| `meeting_person.py` | Look them up, on the People tab: a web search for who someone is (name, LinkedIn link, your hint, the call's title only), then a brief with no web access against your About you and the call: in common, people you may both know, what they'll want, questions to ask |
| `meeting_history.py` | Builds the All my calls page and asks Claude what keeps coming up across calls. A call with `leave-out.json` in its folder (a webinar, or left out from the menu) is listed but kept out of the grade, the charts and the summary |
| `save-review-token.sh` | Gives the review its own long-lived Claude sign-in |
| `install.sh` | Sets everything up, and skips what's already done |
| `SETUP.md`, `CLAUDE.md` | The steps Claude follows when you ask it to set Earshot up |
| `pitch_replay.py` | Replays part of a recorded call in real time, to test the pitch timer |
| `settings.json` | Where meetings are kept, the answer target, and which parts are on |
| `icons/` | The menu bar icons: idle, listening, and recording a call |
| `make_icons.py` | Makes your own icons, in your colours or from your photo |
| `words.example.txt`, `snippets.example.txt`, `fixes.example.txt` | Starting points for your word list, snippets and spelling fixes |
| `models/` | The speech models and the warm-up clip (see `models/README.md`) |
| `docs/` | The pictures in the README |
| `tests/` | The checks: see [The checks](#the-checks) |
| `PRIVACY.md` | Every kind of data Earshot keeps, where it lives, what can leave your Mac and how to delete it |

### Things you can tune

| Where | What |
|---|---|
| `settings.json`: `answer_seconds` | The pitch timer's target (60) |
| `settings.json`: `pitch_timer`, `call_reviews` | Turn the live timer or the Claude review off. Anything that sends to Claude counts as on only when it's exactly `true` |
| `settings.json`: `call_card`, `webinar_offer`, `follow_ups`, `morning_prep` | Turn the card, the webinar offer, the follow-ups or the morning prep window off. `morning_prep_hour` (7) is when the morning window can first open |
| `settings.json`: `follow_ups_mode` | `"review"` to choose your follow-ups first, `"auto"` to add them all. Left out, the choice from the menu is used |
| `settings.json`: `reminders_list` | The Reminders list follow-ups go into ("Earshot") |
| `settings.json`: `meetings_folder` | Where calls, reviews and the history page are kept |
| `pitch.lua`: `THEM_ON`, `ME_ON` | How loud counts as talking on each side. Measured on a real call: 0.02 and 0.015 |
| `pitch.lua`: `OPEN`, `CLOSED` | The phrases that make a question open, and the ones that rule it out |
| `prompter.lua`: `LISTEN_SECONDS` | How much of the latest sound each check hears (4 seconds) |
| `prompter.lua`: `P.follow` | How sure it has to be before it moves you: 3 words in order going on, 4 going back |
| `prompter.lua`: `WIDTHS` | The three panel widths **W** cycles through, as a share of the screen |
| `meetings.lua`: `QUIET_STOP`, `STOP_WARN` | Seconds with nobody talking before the stop countdown (600), and how long it counts down (120) |
| `meeting_coach.py` | The benchmark bars (talk share, monologue, follow-ups) |
| `meeting_review.py`: `SCHEMA`, `PROMPT` | What the review contains and how Claude is asked for it |

## Testing without a live call

- **The pitch timer:** in the Hammerspoon console, replay a stretch of a recorded call in real time. For example, 110 seconds from 7:10:

  ```lua
  meetings.pitchReplay(os.getenv("HOME") .. "/Earshot Meetings/2026-01-15 1000 Call", 430, 110, "/tmp/pitchtest")
  ```

  The countdown appears as it would live, and `/tmp/pitchtest/pitches.json` shows what it logged.

- **A transcript, scorecard and review for an existing recording:**

  ```bash
  .venv/bin/python meeting_finish.py "<meeting folder>"
  ```

- **Follow-ups from an existing call, without adding anything to Reminders:**

  ```bash
  .venv/bin/python meeting_followups.py "<meeting folder>" --dry
  ```

  Leave out `--dry` to read them for real. A call that's already been read is skipped, so add `--again` to read it once more. To add chosen ones by hand, pass `--approve` with their ids from `followups.json`.

- **The card,** from the Hammerspoon console, with words of your own:

  ```lua
  meetings.showCard({ title = "Test call" }, { goal = "Try the card", card = { opener = "Hello!", questions = { "One?", "Two?" } } })
  meetings.closeCard()
  ```

- **Just the review page, without asking Claude again:**

  ```bash
  .venv/bin/python meeting_review.py "<meeting folder>" --page
  ```

## The checks

```bash
./tests/run.sh
```

About a minute. 41 Python checks and 17 Lua checks, every one on made-up calls in a throwaway folder. A fake `claude` writes down what would have been sent instead of sending it, a fake Reminders keeps a list, and a stand-in for Hammerspoon drives `dictation.lua` and `meetings.lua` in plain Lua (`brew install lua`). Nothing touches your calls, your Claude sign-in, your clipboard or Reminders, and nothing uses your Claude plan.

| File | What it checks |
|---|---|
| `test_privacy.py` | Every mix of coaching choice, settings and per-call choice, including missing and broken files. Only one mix sends by itself. Each script that talks to Claude refuses a call it may not send |
| `test_derived.py` | A call kept on your Mac, or sent once by your click, never turns up later in patterns across calls or Get ideas. Past calls match by people, not title words |
| `test_person.py` | Look them up: two Claude runs, only the first with web search, and nothing about you (About you, goal, notes) and no email address reaches it |
| `test_isolation.py` | Claude runs with your settings, hooks and plugins off, gets only a few basic settings from your Mac, finds the transcript fenced off, and gets nothing at all without the saved sign-in |
| `test_followups.py` | Nothing reaches Reminders until chosen. Against a stand-in for Reminders: two runs at once, a crash between adding and saving, a Reminders timeout or a second read add nothing twice. Due dates only when a day was said |
| `test_quotes.py` | A review quote that isn't in the transcript is flagged on the page |
| `test_files.py` | A call's review and follow-up files, and your coaching choice, can be read only by your account |
| `lua/run.lua` | The menu's privacy rule matches the Python one, case by case. Asking before sending a kept call. Dictation pastes only where you started, keeps your clipboard, waits in a password field, keeps a failed clip and respects paused history. Cleanup never follows a link |

To run the same checks against another copy of Earshot, such as an older version, set `EARSHOT_CODE` to its folder.

What they can't cover, a real microphone, macOS permissions, Reminders itself and a fresh install, is in [TESTING.md](TESTING.md).

Back to the [README](README.md).
