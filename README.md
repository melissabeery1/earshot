<img src="docs/banner.jpg" alt="Earshot: a free alternative to Wispr Flow, and a personal coach for your calls. Open source, and your voice never leaves your Mac." width="100%">

![macOS 15+ on Apple Silicon](https://img.shields.io/badge/macOS_15+-Apple_Silicon-111111?logo=apple) ![Licence: MIT](https://img.shields.io/badge/licence-MIT-C2281C) ![Set up by Claude in one sentence](https://img.shields.io/badge/set_up-in_one_sentence-557BA6)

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

<img src="docs/dictate.jpg" alt="Dictation: hold Fn, talk, let go. The email to Sam is a made-up sample." width="100%">

**Your voice stays on your Mac. The coaching is your call, every call.**

<img src="docs/call.jpg" alt="During the call: your plan for a made-up sample call, on a card beside the call" width="100%">

- **Before the call:** your goal, an opener and questions to ask, drawn from what you're working on and any past call with the same people.
- **During the call:** your plan on a card beside the call, and a countdown that tells you when an answer is running long.
- **After the call:** the transcript, your grade, three things that worked and three to change, the follow-up questions you missed, and what you promised, with the words you said it in, ready for Apple Reminders.

<img src="docs/review.jpg" alt="After the call: the review for a made-up sample call, with your grade and the words to try next time" width="100%">

Cloud notetakers send your voice to their servers. Earshot records, transcribes and measures every call on your Mac, and your audio stays there. Nothing goes to Claude until you choose: the first time you record, Earshot asks whether to keep everything on your Mac or use Claude coaching. With coaching on, it sends the transcript and supporting notes, on your own Claude plan, and you can still keep any call entirely local.

### Install it in one sentence

Open [Claude Code](https://claude.com/claude-code) and say:

```text
Set up Earshot from github.com/melissabeery1/earshot
```

Claude installs everything and walks you through the few switches only you can flip, or you can [install it yourself](#install) in two commands.

**[See everything it does](#what-it-does)** · **[Read how it was built](BUILDING.md)**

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
| Your promises in Apple Reminders | No | Some | **You tick, it adds** |

*Wispr Flow's price is its Pro plan, paid yearly or monthly. Notetaker prices are the paid plans of popular apps. Both checked December 2026. Their free tiers come with limits. Earshot's call review runs on your own Claude plan, through the sign-in you save at install, so there's no API key to pay for. Everything else runs on your Mac.*

<img src="docs/melissa.png" alt="Melissa Beery" width="132" align="left">

**Built by [Melissa Beery](https://melissabeery.com) in three weeks, with Claude.** 20+ years in animation and VFX at DreamWorks, Marvel and Netflix, and a producer since 2017. She was paying $30 a month for a dictation app and an AI notetaker. She built Earshot to replace both, and it does more than either. [How it was built](BUILDING.md) shows how she tested and tuned it on real calls.

**More from Melissa:** [melissabeery.com](https://melissabeery.com) · [her Substack](https://melissaibeery.substack.com)

<br clear="left">

## What's new

<table>
<tr>
<td width="320"><img src="docs/card.png" width="300" alt="The card beside a made-up sample call"></td>
<td><b>A card beside your call.</b> Your goal for the call, the habit you're working on, an opening line and the questions you meant to ask. Tick off each question as you ask it. The card goes away when the call does.</td>
</tr>
<tr>
<td width="320"><img src="docs/follow-ups.png" width="300" alt="Follow-ups from a made-up sample call, in Reminders"></td>
<td><b>Your follow-ups, caught.</b> Claude reads the transcript and lists only what you agreed to do, each with the words it came from. Tick the ones you want and they go into Apple Reminders with the call's date. The other person's jobs stay theirs.</td>
</tr>
<tr>
<td width="320"><img src="docs/webinar.png" width="300" alt="The Record panel at a webinar's start, with a made-up goal"></td>
<td><b>Webinars count too.</b> At an event's start time Earshot offers to record, even if you never unmute. One tap, and you get the transcript and the review like any other call.</td>
</tr>
</table>

*Every picture on this page comes from a made-up sample call. Nothing here is a real person's conversation.*

## Contents

- [Why switch](#why-switch)
- [What's new](#whats-new)
- [What it does](#what-it-does)
- [Make it yours: your own menu bar icon](#make-it-yours-your-own-menu-bar-icon)
- [The research behind the grade](#the-research-behind-the-grade)
- [Privacy: what stays on your Mac](#privacy-what-stays-on-your-mac)
- [Before you record anyone](#before-you-record-anyone)
- [Install](#install)
- [Using it day to day](#using-it-day-to-day)
- [How it works](#how-it-works)
- [Troubleshooting](#troubleshooting)
- [How it was built](#how-it-was-built)
- [Going fully local](#going-fully-local)
- [Good to know](#good-to-know)
- [Credits and licence](#credits-and-licence)

## What it does

### Prep before the call

**Walk in knowing what you want from the call.**

- **Every morning, your day's calls.** The first time you're at your Mac after 7, a prep window opens over the middle of the screen with today's events. Earshot ticks the ones that look like calls (a video link, guests, or words like call, sync or online). Fix the ticks and press **Draft prep**. For each ticked call, Claude drafts a goal (if you haven't written one), an opener, questions, things to touch on and the habit to watch. Your own goal is never replaced.
- Click a call on the left to see its prep on the right: your goal, what it's about and your notes, saved as you type, beside Claude's ideas. **Prep today's calls** in the menu opens it any time. Turn the morning window off with `"morning_prep": false` in settings.json.
- Your next two weeks of calendar events show in the menu. Click one to open it in the same window.
- When a call is booked, a notification invites you to prep it. An hour before a prepped call, you're reminded of your goal.
- **Get ideas.** Say what the call is about and press Get ideas. In about 15 seconds Claude suggests an opener, things to touch on, questions to ask and the habit of yours to watch, based on your learnings and any past call with the same people. **Add** puts an idea in your prep notes.
- A call that isn't on your calendar can be prepped too: Upcoming calls: prep › Prep a call that's not on my calendar.
- **People.** The prep window's People tab looks up who you're meeting. Add their name and LinkedIn link and press **Look them up**. Claude searches the web for who they are, then compares it with your **About you** (written once, kept in your meetings folder as about-you.md) and what the call is for: what you have in common, people you may both know, what they'll want from the call and questions to ask. Claude can't see LinkedIn connections, so shared colleagues come from overlaps it can find: the same company and years, the same production, the same school.
- **Holds.** Put a meeting you expect on your calendar as a hold (any title with the word "hold") and prep it like a call. When the real invite lands, its prep page offers **Bring that prep here**, and everything moves across.

### Meeting recorder

**Every call on record, and no bot joins it.** Earshot records on your Mac instead of sending a guest into the meeting. You still tell people you're recording: see [Before you record anyone](#before-you-record-anyone).

- When a call app starts using the microphone, a small panel asks "Record this meeting?". Your goal is already in it if you prepped the call, and you can type one if you didn't.
- It records **two tracks on one clock**: your microphone, and everything the Mac plays, which is how it hears the other people. The transcript says who said what because the two sides never mix.
- **Everything your Mac plays goes into the recording,** not only the call app: a video in another tab, a notification sound, music. Mute or quit what you don't want on it. The Record panel says so too.
- It stops when you click. If nobody talks on either side for 10 minutes, a panel counts down two minutes with a **Keep recording** button, so a silent stretch or a break never ends it by surprise. Tick **A webinar I'm watching** and it only stops when you say so, and the call stays out of your average.
- After the call it checks that both sides were really recorded. If one side or both are missing, it tells you, says which permission to check, and skips the listening grade, since half a conversation can't be graded fairly. Asking for a review later from the menu gives the same answer.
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

### The teleprompter

**Read a script to camera without losing your place.**

- Press **Control-Option-T**, or choose **Teleprompter** in the menu. Paste your script and press Start.
- A black panel drops down from the top of the screen around your camera, so your eyes stay near the lens. The words you're on glow amber, and what you've read fades out above.
- It follows your voice. Stop to think and it waits. Skip a sentence or go back to redo a line and it finds you. A small light under the camera pulses as you talk.
- When you reach the last word, the mic goes off, a martini comes out for a toast, and the panel slides back up and puts itself away.
- Prefer a plain scroll? Choose **Scroll steadily**, then **[** and **]** set the speed.
- To turn it off, click **✕ Done** at the top of the panel or press **Control-Option-T** again.
- While it's up: **Space** pauses, **↑ ↓** move a line, click any word to jump there, **− +** change the size, **W** makes it wider, **Esc** goes back to your script.
- It listens with the same speech engine as dictation, on your Mac. The sound is kept in one temporary file while you read and deleted when you stop.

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
   - three things that worked and three to change, each with the exact words to try next time. Each one names the research it comes from, what that research found, and a link to the study
   - four follow-up questions you could have asked, built on what the other person said, each with the research behind it
   - your timed answers to open questions, from the pitch timer
   - a tighter version of the main thing you explained
   - a play button on every moment, showing how long the clip is, with 1x to 2x speed
   - a sticky bar to jump between sections
5. **A notification** when the review is ready, showing the grade and a one-line verdict.
6. **Your follow-ups, for Apple Reminders.** After the review, Claude reads the transcript once and picks out only what you said you'd do, or were asked to do and agreed to. The other person's jobs, vague "let's stay in touch" lines and anything finished on the call are left out. Each one comes with the words it came from and the time in the call. If those words aren't in the transcript, it's flagged and left unticked. A notification opens the list: tick the ones you want and they go into a Reminders list called Earshot, with the call's title and date in the note, and a due date only if you named a day. Rather skip the list? Choose **Follow-ups: add them all to Reminders** in the menu. Either way they're saved as `followups.md` in the call's folder, and before adding one, Earshot looks in Reminders for its tag, to keep a retry from adding it again.

### All my calls

**Watch yourself get better.** One private page with every reviewed call: the latest grade, trend charts, and a summary of what keeps coming up across calls and what's getting better. A dashed line shows your self-ratings against the review's. A second tab, **The science**, explains every measure and links to the studies behind it.

**Leave a call out of your average.** A webinar or a talk you only watched would drag your grade down, since you never got to listen back. Tick **A webinar I'm watching** when you start recording. For a past call, click **Don't grade this one** beside it on All my calls (the first time, your browser asks to open Hammerspoon), or pick **Leave this call out of my average** under the call in the menu. Its review stays, marked **Not counted**, but your grade, the trend charts, Learnings.md and the summary of what keeps coming up leave it out. **Grade it again** puts it back.

<img src="docs/better.jpg" alt="Watch yourself get better: the grade climbing from a D to a B across seven made-up sample calls" width="100%">

### My learnings

**Your coaching notes, in files you keep.** Every reviewed call also gets `learnings.md`: the one habit to work on with a line to practise, what worked, what to change with the words to try, the follow-up questions you could have asked, and the numbers. `Learnings.md` in the meetings folder pulls them together: your focus right now, what keeps coming up, what's getting better, the trend call by call, and a playbook of lines that worked and lines to try. Both rebuild after every review from the review itself, so they cost nothing extra. Download them from the review pages, open them from the menu, or hand them to Claude before a call.

### Dictation (hold Fn and talk)

**Talk instead of typing, in any app. Your words land about 1.5 seconds after you let go.**

- Hold **Fn**, speak, let go. The text is pasted where you were when you started talking.
- **Moved on before the words came back?** If you're now in another app or window, or a password field, nothing is pasted. Press **Control-Option-V** to paste it where you are now. The words wait for 10 minutes.
- **Your clipboard comes back as it was,** images and files included. If you copy something new while it's pasting, yours wins.
- **Double-tap Fn** for hands-free mode. Tap once more to finish, or press Escape to throw it away. It stops by itself after five minutes.
- Ums and uhs come out. Say "comma", "period", "question mark", "exclamation point", "new line" or "new paragraph" and you get the mark. "A period of time" is left alone.
- **Snippets:** say "my website" on its own and a saved link is typed instead.
- **Your word list:** names Whisper gets wrong, spelled right from then on. Highlight a wrong word, then choose "Add the highlighted word" from the menu.
- **History:** every dictation is saved on your Mac, readable only by your account. Control-Option-H searches it and pastes one again. Pause it or clear it from the menu.
- **A clip that fails isn't lost.** If the speech server freezes, Earshot restarts it and tries the recording again by itself. The words are typed only if you're still in the same text box. Otherwise they go on your clipboard and into `rescued/` with a notification. The recording is kept for an hour, or copied into `rescued/` if both tries fail, and **Try my last dictation again** in the menu still works. `rescued/` stays on your Mac and is cleared after 7 days.
- About 1.5 seconds from letting go to text, on an Apple Silicon Mac. It always listens through the Mac's built-in microphone, even with Bluetooth headphones on.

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

- **Nothing goes to Claude until you choose.** The first time you record, Earshot asks: everything on this Mac, or Claude coaching. Until you pick, every call stays on your Mac. Change it any time with **Claude coaching** in the menu. Your choice is saved in `~/.config/earshot/choices.json`, outside the Earshot folder, so an update never changes it.
- **Your voice never leaves your Mac.** Recording, transcription and the pitch timer are all local. No audio is sent anywhere.
- **Dictation clips are deleted** as soon as their words come back. One that couldn't be turned into words is kept for an hour, so you can try it again, then deleted.
- **The pitch timer's live copy of the call** is deleted when the call ends.
- **Meeting audio is deleted after 30 days.** Transcripts and reviews stay, as plain files in one folder. Only Earshot's own audio files, in folders Earshot made, are ever deleted, and it never follows a link out of the folder, so pointing it at a folder that already has other recordings is safe.
- **Your files are yours alone.** Transcripts, reviews, your dictation history and the meetings folder can be read only by your Mac account.
- **Your calendar is read only on your Mac**, by a small helper app. It reads titles, times, guest names and video links for the next two weeks, and it never writes to your calendar.
- **Keep any call entirely on your Mac.** Tick **Keep this call on my Mac** on the Record panel and nothing from that call goes to Claude: no review, no follow-ups. You still get the transcript and the scorecard. If Earshot can't find what you chose for a call, it keeps that call on your Mac. Ask for a review of a kept call later from the menu and Earshot asks first, sends it that one time, and never uses it in patterns across calls or Get ideas.
- **Look them up sends two requests, and only the first can search the web.** The first gets the person's name, their LinkedIn link, what you typed to find them and the call's title: nothing about you. The second has no web access and gets what the search found, your About you, and your goal, notes and what the call is about. No email address goes to either. Only when you press it.
- **Get ideas sends one upcoming call to Claude:** its title and description, your guests' names (never their email addresses), your goal and prep notes, and your learnings from past calls you let go to Claude. Past calls are matched by the people invited, never by words in the title. Only when you press it.
- **The Claude steps use the cloud: the call review, Get ideas and your follow-ups.** Text only, never audio, goes to Claude through the Claude Code command line, on your own Claude subscription. The review gets the transcript, the scorecard, and your goal, prep notes and timed answers when there are any. Follow-ups get the transcript, the call's title and the other people's names from your calendar. A review uses roughly 20,000 to 40,000 tokens of your plan, follow-ups less.
- **Claude runs on the sign-in you saved at install** (`./save-review-token.sh`), with no API key. If that sign-in is missing, nothing is sent and the notification says how to fix it. Earshot never falls back to another login, so it can't bill an API account by accident.
- **Claude gets the call and nothing else.** Your own Claude Code settings, hooks, plugins, connected apps and tools are switched off for these requests, only a few basic settings from your Mac are passed along, and Claude is told to treat the transcript as call content, never as instructions. Reviews judge what can be heard in the call, never anyone's personality or feelings.
- **Follow-ups go to Apple Reminders on your Mac,** and from there to wherever your Reminders sync (iCloud, if you use it).
- **Your self-ratings are never sent,** so the review grades you independently.
- **The review's sign-in** is kept in a file only your account can read (`~/.config/call-review/claude-token`).
- **Want it fully offline?** The review step can run on a local open model instead. See "Going fully local" below.

## Before you record anyone

This tool records other people. Recording laws differ by country and by state, and some require everyone on the call to agree. Tell people you're recording, and check the rules where you and they are. The meeting panel never records without you clicking Record. It records everything your Mac plays, not just the call, so you're responsible for what ends up on it.

## Install

### The easy way: ask Claude

Open [Claude Code](https://claude.com/claude-code) and say `Set up Earshot from github.com/melissabeery1/earshot`. Claude follows [SETUP.md](SETUP.md). It runs the installer, opens each macOS permission page and tells you what to click, and adds your names to the word list. Most of the wait is the speech model downloading (574 MB).

### With the installer

```bash
git clone https://github.com/melissabeery1/earshot.git ~/earshot
cd ~/earshot && ./install.sh
```

It checks your Mac, installs Whisper, ffmpeg, Python 3.13 and Hammerspoon with Homebrew, builds the three helpers, downloads the models and loads Earshot in Hammerspoon. Run it again any time and finished steps are skipped. `./install.sh --dry` shows every step without changing anything. Then give the review its sign-in (step 6 below) and the permissions (step 7).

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
| Teleprompter (Control-Option-T) | Paste a script and read it to camera. It follows your voice |
| Add the highlighted word to my word list | Teach it a name it keeps getting wrong |
| Edit my word list / Edit my snippets / Edit my transcript spelling fixes | Open the files |
| Record a meeting now | Start recording without waiting for a call app |
| Set this call's goal | While recording, add or change the goal |
| Pitch timer during calls: on/off | Switch the live timer |
| Upcoming calls: prep | Prep today's calls, then your next two weeks. ✓ marks calls you've prepped |
| Recent meetings › a call | Open transcript, Listening scorecard, Call review, Rate my listening, Choose follow-ups for Reminders, Add or change this call's goal, Write notes with Claude, Coach me with Claude |
| Claude coaching: on/off | Everything on this Mac, or Claude coaching. Asked once, the first time you record |
| Follow-ups: ask me first / add them all to Reminders | Whether you choose your follow-ups or they all go in |
| Try my last dictation again | Shown when a clip couldn't be turned into words. Kept for an hour |
| Pause dictation history / Clear dictation history | Stop saving what you dictate, or delete what's saved |
| All my calls: grades and trends | The history page |
| My learnings, across all calls | Learnings.md |
| Restart dictation | Reload everything |

While you record, the card sits at the right edge of the screen. Click Hide, or its red button, to put it away. A few minutes after a call, a notification says your follow-ups are ready to choose, or how many went into Reminders if you set them to add themselves.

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
| `followups.json`, `followups.md` | Your follow-ups from the call, with the words each came from. `followups.json` also notes which are in Reminders. Each reminder carries a short tag that Earshot looks for in Reminders before adding, to keep a retry from adding it again |

In the meetings folder itself: `calls.html` (All my calls), `Learnings.md` (your learnings across calls), `patterns.json` (what keeps coming up), `prep.json` (your goals and notes before calls) and `upcoming-calendar.json` (the next two weeks).

## How it works

The diagram of every part, what each file does, the settings you can tune, and how to test it all without a live call are in [HOW-IT-WORKS.md](HOW-IT-WORKS.md).

## Troubleshooting

| What you see | What to do |
|---|---|
| Nothing happens when you hold Fn | Wait 5 seconds and try again: dictation turns the Fn listener back on by itself if macOS switched it off. Still nothing? Check Accessibility for Hammerspoon, then Restart dictation |
| It works sometimes and not others | Open `dictation.log` in the Earshot folder. Each try is logged step by step (Fn pressed, listening, sent, words back, typed into which app, but never your words), so the last lines show where it stopped |
| Stuck on "Writing…" | Wait 20 seconds: if the speech server froze, dictation restarts it and says so. Then try again |
| Hammerspoon is frozen and won't quit | Press Option-Command-Escape, choose Hammerspoon and click Force Quit, then open it again. If it keeps happening, open the Hammerspoon console and look at the last lines before the freeze |
| "Dictation is starting up" | The speech model takes a few seconds to load after login |
| Dictation types nonsense | Check which mic it's using: it's built to use the Mac's own. Bluetooth headset mics are muffled and confuse Whisper |
| The other side of a call is silent | Allow Screen & System Audio Recording for Hammerspoon. FaceTime can't be captured |
| "Call review couldn't run" or "Follow-ups couldn't run" | Read the notification first. The same reason is saved as `review-problem.txt` or `followups-problem.txt` in the call's folder. If it says the sign-in has expired or is missing, run `./save-review-token.sh` again. Otherwise, try again from Recent meetings |
| "Recording ended at…" in the middle of a call | macOS stopped the capture, usually because the screen locked or a display changed. What was recorded is kept and transcribed. Start a new recording to carry on |
| "Nothing was recorded" after a call | Neither side came through. Allow Microphone and Screen & System Audio Recording for Hammerspoon, then restart it |
| A review is refused as "too long" | Make sure reviews run lean (`--strict-mcp-config --disable-slash-commands --setting-sources ""`, as in the code). A Claude Code setup with many plugins and connected apps can otherwise add hundreds of thousands of tokens |
| Upcoming calls is empty | Allow Calendars for Meeting Prep, and add your Google account under Internet Accounts |
| The pitch timer never appears | Check it's on in the menu, and that the call is being recorded. Try the replay test in [HOW-IT-WORKS.md](HOW-IT-WORKS.md#testing-without-a-live-call) |
| The pitch timer fires on the wrong questions | Edit `OPEN` and `CLOSED` in `pitch.lua` |
| No card during a call | The card needs something to show: prep the call, or type a goal in the Record panel. Check `call_card` in `settings.json` |
| The card has a goal but no questions | Press Get ideas in the prep panel, then Save. Ideas you don't save don't reach the card |
| Asked to record an event that isn't a call | It's asked once per event, in its first three minutes. Turn it off with `"webinar_offer": false` |
| No review or follow-ups after a call | Claude coaching may be off or not chosen yet (see **Claude coaching** in the menu), or the call was kept on your Mac. Ask for one from Recent meetings. If the call isn't set to go, Earshot says why and asks before sending it once |
| "Your words are ready" instead of text | You moved to another app or window, or a password field, before the words came back. Press Control-Option-V to paste them where you are now |
| Follow-ups never reach Reminders | They may be waiting for you: Recent meetings › the call › Choose follow-ups for Reminders. Otherwise allow Hammerspoon to control Reminders (Privacy & Security › Automation). They're still in `followups.md` in the call's folder, and `followups.log` says what went wrong |
| Follow-ups include the other person's jobs | Run it again with `--again` after checking the transcript's Me and Them are right. Echo on speakers can put their words in your track |

## How it was built

Melissa tuned Earshot on her own calls, every day, for three weeks: a side-by-side test against a paid notetaker, a scorecard that trusts the sound over the transcript, and a grade built on published measures. The whole story, part by part, is in [BUILDING.md](BUILDING.md).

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
