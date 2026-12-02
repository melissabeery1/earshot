# How Earshot works

What each part does, what you can tune, and how to test it all without a live call. For installing and using Earshot, see the [README](README.md).

- [How it works](#how-it-works)
- [The pieces](#the-pieces)
- [Things you can tune](#things-you-can-tune)
- [Testing without a live call](#testing-without-a-live-call)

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
| `dictrec/dictrec.swift` | The dictation recorder. It always uses the built-in mic, starts in about 0.1 seconds and keeps recording 0.3 seconds after you let go |
| `meetcap/meetcap.swift` | Records both sides of a call on one clock with ScreenCaptureKit. Reports both sides' loudness five times a second and keeps a live copy of their side for the pitch timer |
| `calcheck/calcheck.swift` | **Meeting Prep.app**, a tiny app with no Dock icon that reads your calendar |
| `meeting_finish.py` | Echo removal, transcription, and merging the two sides into `transcript.md` |
| `meeting_coach.py` | The scorecard: talk time, monologues, overlaps and pauses from the sound, questions from the words |
| `meeting_review.py` | Asks Claude for the review as structured JSON, then builds the review page with timed clips |
| `meeting_followups.py` | Asks Claude for your own follow-ups from a call and adds each one to Apple Reminders |
| `meeting_ideas.py` | Get ideas: an opener, things to touch on, questions and the habit to watch, for the prep panel and the card |
| `meeting_history.py` | Builds the All my calls page and asks Claude what keeps coming up across calls |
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

### Things you can tune

| Where | What |
|---|---|
| `settings.json`: `answer_seconds` | The pitch timer's target (60) |
| `settings.json`: `pitch_timer`, `call_reviews` | Turn the live timer or the Claude review off |
| `settings.json`: `call_card`, `webinar_offer`, `follow_ups` | Turn the card, the webinar offer or the follow-ups off |
| `settings.json`: `reminders_list` | The Reminders list follow-ups go into ("Earshot") |
| `settings.json`: `meetings_folder` | Where calls, reviews and the history page are kept |
| `pitch.lua`: `THEM_ON`, `ME_ON` | How loud counts as talking on each side. Measured on a real call: 0.02 and 0.015 |
| `pitch.lua`: `OPEN`, `CLOSED` | The phrases that make a question open, and the ones that rule it out |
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

  Leave out `--dry` to add them. A call that's already been read is skipped, so add `--again` to read it once more.

- **The card,** from the Hammerspoon console, with words of your own:

  ```lua
  meetings.showCard({ title = "Test call" }, { goal = "Try the card", card = { opener = "Hello!", questions = { "One?", "Two?" } } })
  meetings.closeCard()
  ```

- **Just the review page, without asking Claude again:**

  ```bash
  .venv/bin/python meeting_review.py "<meeting folder>" --page
  ```

Back to the [README](README.md).
