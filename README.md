<img src="docs/banner.png" alt="Earshot: a free alternative to Wispr Flow, and a personal coach for your calls. Open source, and your voice never leaves your Mac." width="100%">

![macOS 15+ on Apple Silicon](https://img.shields.io/badge/macOS_15+-Apple_Silicon-111111?logo=apple) ![Licence: MIT](https://img.shields.io/badge/licence-MIT-2B1626) ![Set up by Claude in one sentence](https://img.shields.io/badge/set_up-in_one_sentence-16653F)

**A free alternative to Wispr Flow, and a personal coach for every call you take.**

<table>
<tr>
<td width="50%" valign="top">

### Talk instead of typing

Hold Fn, talk, let go. Your words appear wherever you're typing, about a second and a half later, in any app. Ums and uhs come out, "comma" becomes a comma, the names you add are spelled right, and every dictation is saved and searchable.

Double-tap Fn to talk hands-free. Say "my website" and your saved link is typed for you.

Wispr Flow costs $12 to $15 a month and turns your voice into text in the cloud. Earshot does it on your Mac, for free.

</td>
<td width="50%" valign="top">

### Get better at every call

Earshot records your calls and coaches you on them. After each one you get a grade on how well you listened, using measures from published research: how much you talked, the follow-up questions you asked, whether you showed people you understood them. Every point is tied to the moment it happened, with a play button and the exact words to try next time.

And it remembers. It tracks what keeps coming up, picks the one habit to work on next, and puts it on a card beside your next call.

</td>
</tr>
</table>

**Your voice stays on your Mac. The coaching is your call, every call.**

![Earshot during a call: the card with your goal and questions at the edge of the screen, the pitch timer at the top](docs/hero.gif)

- **Before the call:** your goal, an opener and questions to ask, drawn from what you're working on and any past call with the same people.
- **During the call:** your plan on a card beside the call, and a countdown that tells you when an answer is running long.
- **After the call:** the transcript, your grade, three things that worked and three to change, the follow-up questions you missed, and what you promised, already in Apple Reminders.

Cloud notetakers send your voice to their servers. Earshot records, transcribes and measures every call on your Mac. Only the transcript's text goes to Claude for the review, on your own Claude plan, and any call can stay off it.

### Install it in one sentence

Open [Claude Code](https://claude.com/claude-code) and say:

```text
Set up Earshot from github.com/melissabeery1/earshot
```

Claude installs everything and walks you through the few switches only you can flip, or you can [install it yourself](#install) in two commands.

**[See everything it does](#what-it-does)** · **[Read how it was built](#how-it-was-built)**

## Why switch

| | Wispr Flow | Cloud AI notetakers | Earshot |
|---|:---:|:---:|:---:|
| Your voice goes to someone else's servers | Yes | Yes | **Never** |
| What it costs | $12 to $15 a month | About $8 to $18 a month | **Free and open source** |
| Type by voice in any app | Yes | No | **Yes** |
| A transcript of every call | No | Yes | **Yes** |
| A bot joins your call | No | Often | **Never** |
| A grade on how well you listened | No | No | **Yes, built on published measures** |
| The exact words to try next time | No | No | **Yes** |
| Coaching that remembers your habits from call to call | No | No | **Yes** |
| A live countdown that keeps your answers under a minute | No | No | **Yes** |
| Your promises in Apple Reminders | No | Some | **Automatic** |

*Wispr Flow's price is its Pro plan, paid yearly or monthly. Notetaker prices are the paid plans of popular apps. Both checked December 2026. Their free tiers come with limits. Earshot's call review runs on your own Claude plan, with no extra bill. Everything else runs on your Mac.*

<img src="docs/melissa.png" alt="Melissa Beery" width="132" align="left">

**Made by [Melissa Beery](https://melissabeery.com), with Claude, in three weeks.** Producing since 2017, after about two decades in animation and VFX at DreamWorks, Marvel and Netflix, and not an engineer. Earshot started as a swap for two subscriptions, a dictation app and an AI meeting notetaker, about $30 a month together. It outgrew both. [How it was built](#how-it-was-built) shows how it was tested and tuned on real calls.

<br clear="left">

## What's new

<table>
<tr>
<td width="320"><img src="docs/card.png" width="300" alt="The card beside a call"></td>
<td><b>A card beside your call.</b> Your goal for the call, the habit you're working on, an opening line and the questions you meant to ask. Tick off each question as you ask it. The card goes away when the call does.</td>
</tr>
<tr>
<td width="320"><img src="docs/follow-ups.png" width="300" alt="Follow-ups in Reminders"></td>
<td><b>Your follow-ups, caught.</b> Claude reads the transcript and lists only what you agreed to do, then puts each one in Apple Reminders with the call's date. The other person's jobs stay theirs.</td>
</tr>
<tr>
<td width="320"><img src="docs/webinar.png" width="300" alt="The Record panel at a webinar's start"></td>
<td><b>Webinars count too.</b> At an event's start time Earshot offers to record, even if you never unmute. One tap, and you get the transcript and the review like any other call.</td>
</tr>
</table>

*Every picture on this page comes from a made-up sample call. Nothing here is a real person's conversation.*

## Contents

- [Why switch](#why-switch)
- [What's new](#whats-new)
- [What it does](#what-it-does)
- [The research behind the grade](#the-research-behind-the-grade)
- [Privacy: what stays on your Mac](#privacy-what-stays-on-your-mac)
- [Before you record anyone](#before-you-record-anyone)
- [Install](#install)
- [Using it day to day](#using-it-day-to-day)
- [How it works](#how-it-works)
- [Make it yours: your own menu bar icon](#make-it-yours-your-own-menu-bar-icon)
- [Testing without a live call](#testing-without-a-live-call)
- [Troubleshooting](#troubleshooting)
- [How it was built](#how-it-was-built)
- [Going fully local](#going-fully-local)
- [Good to know](#good-to-know)
- [Credits and licence](#credits-and-licence)

## What it does

### Prep before the call

**Walk in knowing what you want from the call.**

- Your next two weeks of calendar events show in the menu. Click one to write what you want from the call, plus prep notes: questions to ask, things to mention.
- When a call is booked, a notification invites you to prep it. An hour before a prepped call, you're reminded of your goal.
- **Get ideas.** Say what the call is about and press Get ideas. In about 15 seconds Claude suggests an opener, things to touch on, questions to ask and the habit of yours to watch, based on your learnings and any past call with the same people. **Add** puts an idea in your prep notes.
- A call that isn't on your calendar can be prepped too: Upcoming calls: prep › Prep a call that's not on my calendar.

### Meeting recorder

**Every call on record, and no bot joins it.** Earshot records on your Mac instead of sending a guest into the meeting. You still tell people you're recording: see [Before you record anyone](#before-you-record-anyone).

- When a call app starts using the microphone, a small panel asks "Record this meeting?". Your goal is already in it if you prepped the call, and you can type one if you didn't.
- It records **two tracks on one clock**: your microphone, and what the Mac plays (the other people). The transcript says who said what because the two sides never mix.
- It stops when you click. If nobody talks on either side for 10 minutes, a panel counts down two minutes with a **Keep recording** button, so a silent stretch or a break never ends it by surprise. Tick **Webinar or long break** and it only stops when you say so.
- After the call it checks that both sides were really recorded. If one side or both are missing, it tells you, says which permission to check, and skips the listening grade, since half a conversation can't be graded fairly.
- Every recording gets its own folder, even two calls in the same minute.
- If Hammerspoon reloads or crashes mid-call, the recording isn't lost. Next time it starts, a notification offers to finish the transcript, and the call shows in Recent meetings as unfinished until you do.
- **Webinars and livestreams** never use your mic, so nothing would notice them. Instead, at a calendar event's start time, the same panel offers to record once. It counts timed events of up to four hours, plus any event you prepped. It leaves out all-day events, daily repeats, flights and anything on a calendar named Family.
- Transcription runs on your Mac with Whisper. If you're on speakers, the other side's voices are taken out of your track.

### The pitch timer (live, during calls)

**Know when to stop talking.**

- When the other person asks an open question ("What are you working on?", "Tell me about...", "How did that go?"), a countdown appears at the top of the screen, near your camera.
- It starts when you start answering: one minute, amber with 15 seconds left, red at zero, then it counts how far over you went.
- It stops when they take the floor or you pause, then flashes your time. Click it to hide it.
- Yes/no and scheduling questions ("Can you hear me?", "Are you going to that?") are ignored.

### The card beside your call

**Your plan for the call, right where you can see it.**

- When recording starts, a slim card opens at the right edge of the screen, under the menu bar and clear of the pitch timer.
- It shows your goal for the call, the habit you're working on (the "Focus right now" line from your learnings), an opening line and up to five questions.
- The opener and questions come from **Get ideas** in the prep panel. Save your prep after getting ideas and they go on the card. With only a goal, the card shows just that. With no prep and no goal, there's no card.
- Click a question once you've asked it and it's crossed off. The card goes away when recording stops. Nothing on it is saved.

### After the call

**Hang up. The debrief comes to you.**

1. **A self-rating panel**, 20 seconds, before you see anything else. You rate your own listening on the same three parts the review uses, plus one thing you'd do differently. These ratings are never sent anywhere.
2. **A transcript**, Me and Them, with timestamps.
3. **A scorecard**, measured on your Mac from the audio: how long you talked and listened, your longest monologue, your follow-up questions, your pause before answering, and when you talked over someone.
4. **A call review page**, written by Claude from the transcript:
   - an overall grade, whether you got what you came for, and what kind of call it was
   - your own rating next to the review's, so you can see the gap
   - your listening, on the three parts of a published listening scale, with the moment behind each score
   - three things that worked and three to change, each with the exact words to try next time
   - four follow-up questions you could have asked, built on what the other person said
   - your timed answers to open questions, from the pitch timer
   - a tighter version of the main thing you explained
   - a play button on every moment, showing how long the clip is, with 1x to 2x speed
   - a sticky bar to jump between sections
5. **A notification** when the review is ready, showing the grade and a one-line verdict.
6. **Your follow-ups, in Apple Reminders.** After the review, Claude reads the transcript once and picks out only what you said you'd do, or were asked to do and agreed to. The other person's jobs, vague "let's stay in touch" lines and anything finished on the call are left out. Each one goes into a Reminders list called Earshot, with the call's title and date in the note, and a due date if a day was named. They're also saved as `followups.md` in the call's folder.

### All my calls

**Watch yourself get better.** One private page with every reviewed call: the latest grade, trend charts, and a summary of what keeps coming up across calls and what's getting better. A dashed line shows your self-ratings against the review's. A second tab, **The science**, explains every measure and links to the studies behind it.

### My learnings

**Your coaching notes, in files you keep.** Every reviewed call also gets `learnings.md`: the one habit to work on with a line to practise, what worked, what to change with the words to try, the follow-up questions you could have asked, and the numbers. `Learnings.md` in the meetings folder pulls them together: your focus right now, what keeps coming up, what's getting better, the trend call by call, and a playbook of lines that worked and lines to try. Both rebuild after every review from the review itself, so they cost nothing extra. Download them from the review pages, open them from the menu, or hand them to Claude before a call.

### Dictation (hold Fn and talk)

**Talk instead of typing, in any app. Your words land about 1.5 seconds after you let go.**

- Hold **Fn**, speak, let go. The text is pasted at your cursor and your clipboard is put back.
- **Double-tap Fn** for hands-free mode. Tap once more to finish, or press Escape to throw it away. It stops by itself after five minutes.
- Ums and uhs come out. Say "comma", "period", "question mark", "exclamation point", "new line" or "new paragraph" and you get the mark. "A period of time" is left alone.
- **Snippets:** say "my website" on its own and a saved link is typed instead.
- **Your word list:** names Whisper gets wrong, spelled right from then on. Highlight a wrong word, then choose "Add the highlighted word" from the menu.
- **History:** every dictation is saved on your Mac. Control-Option-H searches it and pastes one again.
- About 1.5 seconds from letting go to text, on an Apple Silicon Mac. It always listens through the Mac's built-in microphone, even with Bluetooth headphones on.

## The research behind the grade

Every measure in the grade is borrowed from published research or large sets of recorded calls, and the table says how strong the evidence is for each. The grade itself is Earshot's own way of putting them together: a coaching guide, not a validated test. The science tab on your history page shows the same, with links to the studies.

| Measure | Source | Evidence | How it's measured here |
|---|---|---|---|
| Overall grade: sensing, processing, responding | Bodie (2011), the Active-Empathic Listening Scale | Validated as a questionnaire, not for this use | Claude rates each part 1 to 7 from the transcript, quoting the moment. The average becomes a letter: 6 is an A, 5 a B, 4 a C |
| Follow-up questions | Huang, Yeomans, Brooks, Minson & Gino (2017), *JPSP* | Peer reviewed | Questions that share key words with what the other person just said. Two per 10 minutes is this tool's bar |
| Reflections per question | MITI, the Motivational Interviewing Treatment Integrity code | Clinical coding manual | Claude counts them the way a MITI coder would. One per question is the starting level |
| Talk share, 43% to 57% | Gong's analysis of recorded sales calls | Industry data, not peer reviewed | From the audio of each side |
| Longest monologue under 2.5 minutes | Gong | Industry data, not peer reviewed | From the audio. A stretch ends when they speak, or after 5 seconds of silence |
| Pause before answering, about 0.2 seconds | Stivers et al. (2009), *PNAS* | Peer reviewed | From the audio (context only, no pass or fail) |
| Talking over vs talking together | Tannen, cooperative overlap | Linguistics research | An overlap only counts against you if the other person stops |
| Answering open questions in about a minute | Elevator-pitch practice, and Gong's monologue data | Practice target | The pitch timer, live |

Context matters. If the call was mainly you being interviewed or advised, talk share and monologue length are marked "doesn't apply". The research behind them is about leading a conversation.

Links:
[Bodie 2011](https://doi.org/10.1080/01463373.2011.583495) ·
[Huang et al. 2017](https://doi.org/10.1037/pspi0000097) ·
[MITI 4.2 manual](https://casaa.unm.edu/assets/docs/miti4_2.pdf) ·
[Gong talk-to-listen ratio](https://www.gong.io/blog/talk-to-listen-conversion-ratio) ·
[Gong call stats and monologues](https://help.gong.io/docs/understand-your-team-s-call-stats) ·
[Stivers et al. 2009](https://doi.org/10.1073/pnas.0903616106) ·
[Li 2001, on cooperative and intrusive interruptions](https://www.interruptions.net/literature/Li-JLSP01.pdf)

## Privacy: what stays on your Mac

- **Your voice never leaves your Mac.** Recording, transcription and the pitch timer are all local. No audio is sent anywhere.
- **Dictation clips are deleted** as soon as their words are typed.
- **The pitch timer's live copy of the call** is deleted when the call ends.
- **Meeting audio is deleted after 30 days.** Transcripts and reviews stay, as plain files in one folder. Only Earshot's own audio files, in folders Earshot made, are ever deleted, so pointing it at a folder that already has other recordings is safe.
- **Your calendar is read only on your Mac**, by a small helper app. It reads titles, times, guest names and video links for the next two weeks, and it never writes to your calendar.
- **Keep any call entirely on your Mac.** Tick **Keep this call on my Mac** on the Record panel and nothing from that call goes to Claude: no review, no follow-ups. You still get the transcript and the scorecard.
- **Get ideas sends one upcoming call to Claude:** its title and description, your guests' names (never their email addresses), your goal and prep notes, and your learnings from past calls. Only when you press it.
- **The Claude steps use the cloud: the call review, Get ideas and your follow-ups.** Text only, never audio, goes to Claude through the Claude Code command line, on your own Claude subscription. There's no API key and no extra bill. A review uses roughly 20,000 to 40,000 tokens of your plan. Follow-ups use less, as they read the transcript alone.
- **Follow-ups go to Apple Reminders on your Mac,** and from there to wherever your Reminders sync (iCloud, if you use it).
- **Your self-ratings are never sent,** so the review grades you independently.
- **The review's sign-in** is kept in a file only your account can read (`~/.config/call-review/claude-token`).
- **Want it fully offline?** The review step can run on a local open model instead. See "Going fully local" below.

## Before you record anyone

This tool records other people. Recording laws differ by country and by state, and some require everyone on the call to agree. Tell people you're recording, and check the rules where you and they are. The meeting panel never records without you clicking Record.

## Install

### The easy way: ask Claude

Open [Claude Code](https://claude.com/claude-code) and say `Set up Earshot from github.com/melissabeery1/earshot`. Claude follows [SETUP.md](SETUP.md). It runs the installer, opens each macOS permission page and tells you what to click, and adds your names to the word list. Most of the wait is the 575 MB speech model downloading.

### With the installer

```bash
git clone https://github.com/melissabeery1/earshot.git ~/earshot
cd ~/earshot && ./install.sh
```

It checks your Mac, installs Whisper, ffmpeg, Python 3.13 and Hammerspoon with Homebrew, builds the three helpers, downloads the models and loads Earshot in Hammerspoon. Run it again any time and finished steps are skipped. `./install.sh --dry` shows every step without changing anything. Then give the permissions (step 7 below) and the review its sign-in (step 6).

### Requirements

- A Mac with Apple Silicon, on macOS 15 (Sequoia) or later. The call recorder captures your microphone through a part of macOS that arrived in 15. It was built on an M4 MacBook Air with 32 GB of memory.
- [Hammerspoon](https://www.hammerspoon.org), free. In its preferences, tick "Launch Hammerspoon at login".
- [Homebrew](https://brew.sh), then `brew install whisper-cpp ffmpeg python@3.13`.
- Xcode Command Line Tools, for `swiftc`: `xcode-select --install`.
- Python 3.12 or later. The one that comes with macOS is too old, so the installer gets 3.13 from Homebrew.
- For the review step: [Claude Code](https://claude.com/claude-code) and a Claude subscription.

### Step by step, by hand

1. **Get the code and build the three small helpers:**

   ```bash
   git clone https://github.com/melissabeery1/earshot.git ~/earshot
   cd ~/earshot
   /opt/homebrew/bin/python3.13 -m venv .venv && .venv/bin/pip install numpy
   swiftc -O dictrec/dictrec.swift -o dictrec/dictrec
   swiftc -O meetcap/meetcap.swift -o meetcap/meetcap
   mkdir -p "calcheck/Meeting Prep.app/Contents/MacOS"
   cp calcheck/Info.plist "calcheck/Meeting Prep.app/Contents/Info.plist"
   swiftc -O calcheck/calcheck.swift -o "calcheck/Meeting Prep.app/Contents/MacOS/calcheck"
   codesign --force -s - "calcheck/Meeting Prep.app"
   ```

2. **Get the models.** `models/README.md` has the three commands: two downloads (the Whisper model, 574 MB, and the Silero voice detector, 1 MB) and one line that makes the warm-up clip with your Mac's own voice.

3. **Check `settings.json`.** It says where your meetings are kept (`~/Earshot Meetings` unless you change it), the answer target for the pitch timer (60 seconds), and which parts are on. The pitch timer, call reviews, the card, the webinar offer and follow-ups are all on until you set one to `false`. The code finds its own folder, so you can clone it anywhere.

4. **Your word list, snippets and spelling fixes** are made from `words.example.txt`, `snippets.example.txt` and `fixes.example.txt` the first time it runs. Edit them from the menu afterwards. They stay out of git.

5. **Load it in Hammerspoon.** Add these lines to `~/.hammerspoon/init.lua`, then choose Reload Config:

   ```lua
   require("hs.ipc")
   dictation = dofile(os.getenv("HOME") .. "/earshot/dictation.lua")
   meetings  = dofile(os.getenv("HOME") .. "/earshot/meetings.lua")
   ```

6. **Give the review its own sign-in.** Skip this if you don't want reviews: set `"call_reviews": false` in `settings.json`, and you still get transcripts and scorecards.

   ```bash
   ./save-review-token.sh
   ```

   It runs `claude setup-token`, which opens your browser. Approve it, copy the token it prints, and paste it once at the hidden prompt. It lasts about a year. Don't use the everyday `claude auth login` sign-in for this: it's shared with the Claude desktop app, and one signs the other out.

7. **Allow the permissions macOS asks for**, each once:

   | Permission | For | Where |
   |---|---|---|
   | Accessibility | The Fn key and pasting | Privacy & Security › Accessibility › Hammerspoon |
   | Microphone | Dictation and your side of calls | Asked on first use |
   | Screen & System Audio Recording | The other side of calls | Privacy & Security › Screen & System Audio Recording › Hammerspoon |
   | Calendars | Prep before calls | Asked by Meeting Prep on first run |
   | Automation › Reminders | Adding your follow-ups | Asked the first time follow-ups are added ("Hammerspoon wants to control Reminders") |

8. **If your meetings live in Google Calendar,** add the account under System Settings › Internet Accounts and switch on Calendars only.

## Using it day to day

Everything lives in the menu bar icon.

| Menu item | What it does |
|---|---|
| Search what I've dictated (Control-Option-H) | Find any past dictation and paste it again |
| Add the highlighted word to my word list | Teach it a name it keeps getting wrong |
| Edit my word list / Edit my snippets / Edit my transcript spelling fixes | Open the files |
| Record a meeting now | Start recording without waiting for a call app |
| Set this call's goal | While recording, add or change the goal |
| Pitch timer during calls: on/off | Switch the live timer |
| Upcoming calls: prep | Your next two weeks. ✓ marks calls you've prepped |
| Recent meetings › a call | Open transcript, Listening scorecard, Call review, Rate my listening, Add or change this call's goal, Write notes with Claude, Coach me with Claude |
| All my calls: grades and trends | The history page |
| My learnings, across all calls | Learnings.md |
| Restart dictation | Reload everything |

While you record, the card sits at the right edge of the screen. Click Hide, or its red button, to put it away. A few minutes after a call, a notification says how many follow-ups went into Reminders.

### What each call's folder contains

Every call gets a folder like `2026-01-15 1000 Call/` in your meetings folder (`~/Earshot Meetings` by default).

| File | What it is |
|---|---|
| `meeting.json` | When it started, the call app, your goal and prep notes, the calendar event and guests |
| `me.wav`, `them.wav`, `me_clean.wav`, `call.m4a` | The audio (deleted after 30 days) |
| `transcript.md` | Me and Them in paragraphs of about a minute, with timestamps, titled with the calendar event |
| `turns.json`, `me.json`, `them.json` | The transcript with exact timings, used for the scorecard and the clips |
| `capture.json` | How long each side's recording is, and whether it has any sound |
| `coach.md`, `coach.json` | The scorecard |
| `selfcheck.json` | Your own ratings |
| `pitches.json` | Each open question and how long your answer took |
| `review.json`, `review.html` | Claude's review, and the page made from it |
| `learnings.md` | The review as markdown |
| `followups.json`, `followups.md` | Your follow-ups from the call. `followups.json` also marks the call as read, so it's never read twice |

In the meetings folder itself: `calls.html` (All my calls), `Learnings.md` (your learnings across calls), `patterns.json` (what keeps coming up), `prep.json` (your goals and notes before calls) and `upcoming-calendar.json` (the next two weeks).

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
| `docs/` | The pictures in this README |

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

## Make it yours: your own menu bar icon

The menu bar icon keeps its colours. Most menu bar icons are "template" images, which macOS turns black and white to match the bar. This one isn't: the code calls `setIcon(img, false)`, and `false` tells macOS to show the picture as it is. So your icon can be any colour, or your own face.

There are three icons, in `icons/`:

| File | When it shows |
|---|---|
| `idle.png` | Most of the time. It's also the picture on review notifications |
| `listening.png` | While you dictate. The idle icon with a coloured ring |
| `recording.png` | While a call is recording. A dark ring and a red dot |

**Make all three in one line** with `make_icons.py` (it needs Pillow: `.venv/bin/pip install pillow`):

```bash
# a disc in your colours
.venv/bin/python make_icons.py --color "#1B4F8F" --mark "#FFFFFF" --ring "#7FB8F0"

# your photo, cropped to a circle
.venv/bin/python make_icons.py --photo ~/Pictures/me.jpg

# your photo in shades of one colour, which reads better at this size
.venv/bin/python make_icons.py --photo ~/Pictures/me.jpg --tint "#F4C6D6" --ring "#E57BA6"
```

Then choose **Restart dictation** in the menu.

| Option | What it sets |
|---|---|
| `--color`, `--mark` | The disc and its sound waves, when there's no photo |
| `--photo` | A photo to use instead, cropped from just above the middle so a face sits well |
| `--tint` | Turns the photo into shades of one colour |
| `--ring` | The ring while you dictate |
| `--rec-ring`, `--dot` | The ring and dot while a call records |

**Drawing your own by hand** works too. Make three PNGs, 104 pixels square, with a transparent background, and keep the important part inside the middle 76 pixels so the ring and dot have room. The menu bar shows them at 26 points, which is why 104 pixels stays sharp on a Retina screen. Keep shapes bold: fine detail disappears at that size. Your icons are yours, so if you'd rather not share your face, add `icons/` to `.gitignore` in your copy.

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

## Troubleshooting

| What you see | What to do |
|---|---|
| Nothing happens when you hold Fn | Wait 5 seconds and try again: dictation turns the Fn listener back on by itself if macOS switched it off. Still nothing? Check Accessibility for Hammerspoon, then Restart dictation |
| It works sometimes and not others | Open `dictation.log` in the Earshot folder. Each try is logged step by step (Fn pressed, listening, sent, words back, typed into which app; never your words), so the last lines show where it stopped |
| Stuck on "Writing…" | Wait 20 seconds: if the speech server froze, dictation restarts it and says so. Then try again |
| Hammerspoon is frozen and won't quit | Press Option-Command-Escape, choose Hammerspoon and click Force Quit, then open it again. If it keeps happening, open the Hammerspoon console and look at the last lines before the freeze |
| "Dictation is starting up" | The speech model takes a few seconds to load after login |
| Dictation types nonsense | Check which mic it's using: it's built to use the Mac's own. Bluetooth headset mics are muffled and confuse Whisper |
| The other side of a call is silent | Allow Screen & System Audio Recording for Hammerspoon. FaceTime can't be captured |
| "Call review couldn't run" or "Follow-ups couldn't run" | The notification says why. The same reason is saved as `review-problem.txt` or `followups-problem.txt` in the call's folder. Try again from Recent meetings |
| "Recording ended at…" in the middle of a call | macOS stopped the capture, usually because the screen locked or a display changed. What was recorded is kept and transcribed. Start a new recording to carry on |
| "Nothing was recorded" after a call | Neither side came through. Allow Microphone and Screen & System Audio Recording for Hammerspoon, then restart it |
| "Call review couldn't run" | The review's sign-in has expired or is missing: run `./save-review-token.sh` again |
| A review is refused as "too long" | Make sure reviews run lean (`--strict-mcp-config --disable-slash-commands`, as in the code). A Claude Code setup with many plugins and connected apps can otherwise add hundreds of thousands of tokens |
| Upcoming calls is empty | Allow Calendars for Meeting Prep, and add your Google account under Internet Accounts |
| The pitch timer never appears | Check it's on in the menu, and that the call is being recorded. Try the replay test above |
| The pitch timer fires on the wrong questions | Edit `OPEN` and `CLOSED` in `pitch.lua` |
| No card during a call | The card needs something to show: prep the call, or type a goal in the Record panel. Check `call_card` in `settings.json` |
| The card has a goal but no questions | Press Get ideas in the prep panel, then Save. Ideas you don't save don't reach the card |
| Asked to record an event that isn't a call | It's asked once per event, in its first three minutes. Turn it off with `"webinar_offer": false` |
| Follow-ups never reach Reminders | Allow Hammerspoon to control Reminders (Privacy & Security › Automation). They're still in `followups.md` in the call's folder, and `followups.log` says what went wrong |
| Follow-ups include the other person's jobs | Run it again with `--again` after checking the transcript's Me and Them are right. Echo on speakers can put their words in your track |

## How it was built

Earshot was tuned on real calls, every day, for three weeks. Each part below is something that was measured, and what changed because of it. Useful if you want to build something like it.

### 1. Start simple, then measure

Version one was 300 lines of Lua: ffmpeg recorded while Fn was held, and a Whisper server turned the clip into text. Its own history file showed exactly what to fix:

- **First words cut off:** "Side of this new script" instead of "Inside of this new script". Timing showed ffmpeg took half a second to start listening, and people start talking the moment they press the key.
- **Last words cut off:** "Put this note into". Recording stopped the instant the key came up.
- **Invented sentences:** "And I'll see you next time." Whisper fills silence with phrases it has seen thousands of times.
- **Slow after a break:** the first dictation after a few minutes took 3.5 seconds. Apple's graphics memory let go of the model after 180 seconds idle.
- **Two servers running at once:** an old copy ignored the normal stop signal and survived two weeks of restarts.

**Fixes:** a small Swift recorder that starts in about 0.1 seconds and keeps listening 0.3 seconds after release. Whisper's built-in voice detection on the server. A keep-alive setting (`GGML_METAL_RESIDENCY_KEEP_ALIVE_S`) plus a tiny warm-up clip every 2.5 minutes. A force-stop of stray servers on every start.

**Lesson:** keep a log of what the tool produced. The bugs were all sitting in plain sight in `history.txt`.

### 2. Built for Bluetooth headphones

One morning dictation turned a normal sentence into "Nova's night was gone". The cause: wireless headphones had become the Mac's microphone. Their headset mic is narrow, muffled audio, and turning it on changes the audio format mid-stream, which crashed the recorder.

The first fix, pointing Apple's audio engine at the built-in mic, crashed too. The engine insists on the system's default input. Rebuilding the recorder on `AVCaptureSession`, which takes a named device, fixed it for good.

**Lesson:** test with the hardware people actually wear.

### 3. A side-by-side test against the paid notetaker

The same 30-minute call went through both tools, and the transcripts were compared line by line.

- **This tool won on who said what,** because the two sides are separate recordings.
- **The paid tool won on readability and names:** "Substack" came out as "sub stack" and "sub snack".

Three Whisper settings made up most of the gap:

- **`--carry-initial-prompt`** sends your word list to every 30-second window, not just the first.
- **`-ml 120 -sow`** gives sentence-length lines, so one side's long turn can't swallow the other side's interruption.
- **The word list goes in as a punctuated sentence,** not a bare list of names. Whisper copies the style of its prompt. A bare list gave six minutes with zero punctuation. The same names in a sentence gave 65 marks.

A second round, on a two-hour webinar, added three more fixes:

- **A spelling fix list.** With Claude in the word list, Whisper still wrote "Cloud Code". Adding a product name to the list made Whisper misspell it a new way. So `fixes.txt` puts these right after transcription instead, and every one came out right.
- **The calendar title** names the transcript and goes into Whisper's word hint, so a webinar isn't filed as "Meeting".
- **Paragraphs of about a minute.** A "yeah" from one side no longer cuts the other side's sentence in two, and a long talk no longer comes out as one 20-minute block.

The same test found that Earshot caught a side conversation in the room that the paid tool left out entirely.

Two ideas were tested and dropped. Removing Whisper's memory of earlier text fixed one skipped passage, but cost minutes of punctuation. Shrinking the audio window for short clips was three times faster, but it made up words.

**Lesson:** compare against the thing you're replacing, on the same input.

### 4. The scorecard: trust the sound, not the transcript

The first scorecard said the user interrupted 35 times in 30 minutes. Wrong: Whisper's line endings run on into the silence after someone stops, so every handover looked like an overlap.

Measuring from the audio fixed it. Each side has its own track on one clock, so loudness frame by frame shows exactly who is talking. The real number was 12, and the other person did it 12 times too. That's two people talking with energy.

**Lesson:** when two signals disagree, measure the one nearer to reality.

### 5. A grade built on published measures

The grade had to borrow from published research, not invent its own yardstick. There's no single test that grades a call automatically. The validated listening scales are filled in by a trained observer or the other person. So Earshot combines:

- **things a computer can count from audio,** each matched to a published benchmark
- **a published listening scale** (Bodie's Active-Empathic Listening Scale) **rated by Claude acting as the observer**, with a quoted moment behind every score. The scale was validated for people rating each other, not for an AI reading a transcript, so treat the scores as coaching, not a measurement

Reflections per question are counted by Claude, because word matching misses the best ones. "Branching out your ecosystem" is a perfect reflection that shares no words with what the other person said.

**Lesson:** say which parts are evidence and which are your own judgment. The science tab does exactly that.

### 6. Make the review usable in two minutes

A wall of numbers doesn't change how you talk. The review page is built so you can act on it in two minutes:

- Every finding is pinned to a moment: what they said, what you said, and the words to try instead.
- A play button for each moment, timed from Whisper's own line timings, so you hear the exchange instead of reading it. Clips were checked by transcribing them again.
- The grade and talk-versus-listen bar at the top. A sticky bar to jump between sections.

Readability got its own pass. Pink text on white and a murky dark mode were both hard to read, so colour now only marks what kind of card you're looking at.

### 7. Context changes the grade

A call where you're being advised shouldn't be graded like a pitch. With an optional goal, or a call type the review works out itself, a call that scored D− became C−. The talk-share bars were marked "doesn't apply", and the review says whether you got what you came for.

Prep before the call came next, so the goal is written when the meeting is booked rather than in the scramble just before it. A self-rating at the end of each call came with it: rating yourself before you read the review makes the gap visible.

### 8. A live coach, not just a report

The hardest request: notice, during the call, when someone asks a question that invites a long answer, and put a one-minute timer on screen.

The recorder already separated the two sides, so it needed two additions: loudness for each side five times a second, and a live copy of the other side's audio. When they finish speaking, their last few seconds go to the speech server that dictation keeps warm, and the words are checked against patterns for open questions.

Whisper takes about a second, and people start answering faster than that. So the timer counts from when you actually started talking, not from when the question was recognised. It was tested by replaying a real call in real time: it caught "So what's new with you?" and timed the answer.

### 9. Small engineering notes

- **Calendar access needed its own tiny app.** Hammerspoon can't request calendar access, and a plain command line can't either. A minimal app bundle (`LSUIElement`, with a calendar usage description) can, and Hammerspoon runs it in the background.
- **Your own calendar events look different from invites.** Events you create often have no guests, and Google keeps Meet links where the Mac's calendar doesn't show them. So every timed event counts as a possible call, except daily repeats, flights and long blocks.
- **The review needs its own sign-in, and a lean setup.** The command line's normal sign-in is shared with the Claude desktop app, so one would sign the other out. A long-lived token from `claude setup-token` fixed that. And with every plugin and connected app loaded, a one-line request was 260,000 tokens and refused, so reviews run with `--strict-mcp-config --disable-slash-commands` from an empty folder (about 10,000).
- **Review notifications come through a marker file.** The review runs as a detached process, so it can't call back into Hammerspoon. Instead it drops a `review-new` file, and a folder watcher turns that into a clickable notification.
- **Panels that take typing are small web views.** Hammerspoon's drawing canvas can't take keyboard input, so the record, prep, goal and self-rating panels are tiny web pages that post their answers back. They never take focus from your call app until you click into them. The goal box first used Hammerspoon's built-in text prompt. That prompt is modal: until it's answered, all of Hammerspoon stops, dictation included, and the app can't be quit. When it slipped behind other windows, the whole thing looked broken.
- **Dictation repairs itself.** macOS switches off a key listener (an event tap) whenever the app that owns it stalls, even briefly, and never switches it back on. Fn simply stopped working until a restart. A 5-second check now turns the listener back on and restarts the speech server or the recorder if either has stopped.
- **Short clips are four times faster.** Whisper always encodes a 30-second window, so a two-word clip cost as much as a long one: about 3.5 seconds on an M4. Each clip now sends `audio_ctx` sized to its length (50 steps a second plus a margin, never under 512, since smaller windows garbled short clips). Measured on an M4: a 2-second clip went from 4.2 to 0.9 seconds, an 18-second one from 5.5 to 3.5, with the same words.
- **A frozen server gets replaced.** whisper-server can freeze without quitting: it keeps its port and never answers, so a check for "is it running" passes while every clip waits forever. Each clip now has a 20-second limit, and the warm-up clip every 2.5 minutes doubles as a health check. Either one timing out forces the server off and starts a fresh one.
- **Typesetting rules are enforced in code.** The pages pass a layout checker at four widths: no single word alone on a last line, and no sentence starting at the end of a line. The page generator joins words with non-breaking spaces where needed.

## Going fully local

Your voice already stays on your Mac. Only text goes to Claude, for the review, Get ideas and follow-ups. Want that offline too? Swap the `claude -p` calls in `meeting_review.py`, `meeting_history.py`, `meeting_ideas.py` and `meeting_followups.py` for a local model through [llama.cpp](https://github.com/ggml-org/llama.cpp). It's `llama-server --json-schema` with the same schema the review already uses. Google's Gemma 4 26B (about 14 GB) fits a 32 GB Mac. Claude stays the default because its reviews are sharper.

## Good to know

- **Transcripts take a few minutes.** A 30-minute call is ready in 2 to 15 minutes, depending on what else your Mac is doing.
- **FaceTime keeps its call audio away from screen capture,** so use Zoom, Meet, Teams, Webex, Slack or Discord for calls you want on record.
- **Teach it your names.** Your word list fixes names Whisper hasn't heard. If one still comes out wrong in calls, like "Cloud Code" for "Claude Code", add it to your spelling fixes from the menu.
- **The pitch timer listens for open questions in English.** Tune its phrase lists in `pitch.lua`.
- **Follow-ups are strict on purpose.** Only clear promises make the list, so a passing "I'll look into it" may not.
- **The grade fits conversations where listening matters.** It's built on research from sales calls, counselling and lab studies, so a friendly catch-up will score differently.

## Credits and licence

[whisper.cpp](https://github.com/ggml-org/whisper.cpp) and OpenAI's Whisper model ·
[Silero VAD](https://github.com/snakers4/silero-vad) ·
[Hammerspoon](https://www.hammerspoon.org) ·
[ffmpeg](https://ffmpeg.org) ·
Claude, for the reviews and much of the code ·
the researchers above, whose work the grade stands on.

Licence: MIT (see `LICENSE`).

**Like it? Star the repo** so the next person finds it.
