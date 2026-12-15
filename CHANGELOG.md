# What's new

## 0.10, December 2026

### Know who you're meeting

- The prep window has two tabs: **The call** (your goal, notes, links and Claude's ideas) and **People**.
- On **People**, add each person's name and LinkedIn link, plus anything that helps find them, and press **Look them up**. In about a minute Claude searches the web for who they are, then compares it with your **About you** and what the call is for. You get what you have in common, people you may both know, what they'll want from the call, the parts of your story worth telling, questions to ask, and where it found it all.
- Claude can't see LinkedIn connections, so people you may both know come from real overlaps: the same company in the same years, the same production, the same school. It names a person only when a source links them to you both.
- The names on the invite are filled in for you. **Get ideas** now fits its opener and questions to what the lookups found.

### Prep a meeting before it's booked

- Put a hold on your calendar with "hold" in its title, and prep it like any call.
- When the real invite lands, its prep page offers **Bring that prep here**: your goal, notes, people and ideas move across in one click, whether or not you've deleted the hold yet.

### Graded against the time you had

- Earshot now saves how long each call was booked for, from your calendar, and the review page shows it beside the kind of call: booked, how long it ran, and how much over or to spare.
- The review grades the moves that take seconds the same at any length: letting them finish, asking what else, naming a feeling. On a call with a time limit it no longer counts a lightly touched second topic against you, gives only the one or two follow-ups that mattered most, and credits steering the time (naming the time, parking a topic, summing up before moving on).
- The research is on The science tab: calls with a time limit, asking what else (Heritage 2007) and steering the time (Lehmann-Willenbrock 2013). The full notes are in docs/research-time-limits.md.

### The research behind every card

- Every What worked, Where to grow, Follow-ups and How you came across card now ends with **The research**: the study the advice comes from, what it found, a link to the paper, and **How Earshot uses it**, which opens that study's card on The science tab.
- Three studies joined The science tab for the advice that isn't a measure: responding to good news (Gable et al. 2004), understanding before advice (Miller & Rollnick) and waiting for the answer (Rowe 1986).
- How you came across rests on research about how people are judged: warmth and competence (Fiske et al. 2007), concrete words (Packard & Berger 2021), hedges and apologies (Erickson et al. 1978) and opening up (Collins & Miller 1994). All four have cards on The science tab.
- Most follow-ups rest on Huang et al. 2017. One that picks up a feeling, links to something said earlier, asks about good news or gives back a cut-off thought names that research instead.
- Reviews written before this get a best guess from the card's own words, starting with any study the card already names. Recording problems name no study.

### A teleprompter that follows your voice

- **Control-Option-T,** or **Teleprompter** in the menu. Paste a script and press Start.
- Your script box and the reading panel both hang from the top of the screen around your camera, in black, so they look like part of the screen. The reading panel drops down from there. The words you're on glow amber, what you've read fades out, and a small light under the camera pulses as you talk.
- It listens on your Mac with the speech engine dictation already runs. Pause and it waits. Skip ahead or go back to redo a line and it finds you. If the microphone or the speech server isn't working, it switches to a steady scroll and says so.
- **✕ Done** at the top of the panel, or Control-Option-T again, turns it off at any point. Web addresses in a pasted script are left out, since you won't read them aloud.
- When you reach the end, the mic goes off, a martini comes out for a toast, and the panel puts itself away.
- While it's listening, the call recorder doesn't ask whether you're on a call.

### Your day's calls, prepped each morning

- The first time you're at your Mac after 7, a prep window opens over the screen with today's events, the likely calls already ticked. **Draft prep** has Claude draft a goal, an opener, questions and what to touch on for each ticked call. Your own goal is never replaced.
- The same window opens from **Prep today's calls** and from any call under Upcoming calls, in the look of All my calls. What you type saves as you go and reaches the card beside the call.
- Get ideas now suggests a goal when you haven't written one.

### Leave a call out of your average

- A webinar you only watched no longer drags your grade down. Tick **A webinar I'm watching** in the Record panel, click **Don't grade this one** beside any call on All my calls, or pick **Leave this call out of my average** under it in the menu. The review stays, marked **Not counted**. Your latest grade, the trend charts, Learnings.md and the summary of what keeps coming up all leave it out. **Grade it again** puts it back.
- Before, the Webinar tick only kept the recording going.

### Fixes

- **Dictation pastes even when Chrome has left secure typing on.** A password field turns on secure typing for the whole Mac, and Chrome sometimes leaves it on after you move away. Earshot then refused every paste, everywhere. It now only refuses when the app you're in is the one with secure typing on.
- **Transcripts no longer slow dictation.** Call transcripts run at low priority, so a long one finishes a little later instead of making dictation crawl.
- **Dictation no longer comes back as nonsense.** To save time, Earshot used to shrink the window the speech engine listens through to match the clip's length. Clips of about 8 seconds then came back cut off, slow, or as random words in other alphabets (5 of 6 in a test on a real recording, against none with the full window). Every clip now gets the full window, which takes about 1.3 seconds. If an answer still comes back in another alphabet, it's asked again once without the word list, and if it's still nonsense, nothing is typed.
- **The prep page for today's calls saves to the right call, and gets out of your way.** It used to open on the first event of the day even when that wasn't a call, so prep could go in under the wrong one. It now opens on the first call you've ticked, and ticking a call shows it. A Done button and a "Saved" time stay in the top corner. Words still being saved are sent before you switch calls or close the page, and Claude's ideas arriving never wipe what you're typing. It's an ordinary window now, so Cmd-Tab takes you to another app.
- **Prep has room to say what you mean, and a place for links.** Goals were cut off at 160 to 200 characters. They now take 2,000, and the boxes grow as you write. The prep page fills almost the whole screen, with a slimmer list of today's calls. A Links box keeps the meeting link, their site or a doc with the call, and each link has its own Open button.
- **The prep page is a window of its own.** It used to cover the whole screen, dimming everything behind it, which hid a video call. Now it has a title bar, so you can move it beside the call, resize it, minimise it or Cmd-Tab away. Made narrow, it stacks into one column. A solid red bar across the top, in Earshot's red, moves the window when you drag it. Drag the bottom-right corner to resize. Done saves anything you were still typing and puts the window away. It opens as an ordinary window, so Cmd-Tab to another app puts that app in front. It used to be pinned above everything.
- **Hide today's calls.** A button on the prep window's red bar folds the list of calls away, so the call you're on gets the whole window. It remembers your choice.
- **Words are no longer held back when you haven't left the app.** A pop-up or suggestion list in Chrome could make Earshot think you'd moved, and it held 55 words with "You moved to Google Chrome". Inside the same app it now checks which window your text box is in, and if it can't tell, it looks again for up to a second before holding anything. Moving to another app still holds your words at once, and the message now says when it's another window of the same app.
- **The speech server no longer gets stuck every hour or two.** It writes about 2 KB of notes for every clip, and nothing read them, so after 70 to 110 minutes the space they go into filled and the server stopped. That was behind lost dictation, the teleprompter stalling and 12 restarts in one day. Its notes are now read as they come, and only the last few lines are kept, in memory.
- **A speech server stuck at startup is restarted.** One that never began listening was missed by the check every 2.5 minutes. It's now restarted once it has had 90 seconds to start.
- **A frozen speech server is forced off and on, and your words come back.** A dictation that gets no answer keeps its recording, restarts the server and tries again by itself, twice at most. The words are typed only if you're still in the same app, window and text box, within 3 minutes, with secure typing off and you not mid-typing. They're never typed twice.
- **When the words can't be typed safely, they go on your clipboard.** They're also saved in `rescued/` in the Earshot folder, Control-Option-V pastes them for 10 minutes, and a notification tells you. Nothing is typed anywhere else.
- **A recording is never lost to a retry.** A retry that fails keeps the recording, and a new failed dictation saves the one still waiting into `rescued/`. If both tries fail, the recording is copied into `rescued/` and **Try my last dictation again** still works.
- **`rescued/` is cleared after 7 days.** Everything in it stays on your Mac. See PRIVACY.md for the clipboard and what it can reach.
- Limits: Chrome usually doesn't say which text box you're in, so a dictation recovered there goes to the clipboard. Secure typing left on by any app does the same. The check is for the same text box, not the same spot in it.
- **The teleprompter ignores answers that are out of date.** Clicking a word, an arrow key, pausing, carrying on, the end, Script, closing or a speech server restart all drop the answer on its way, so a late one can't drag the text back.
- **A pasted post's footer is left off the script,** such as "4 Likes", "1 Restack" and "Write a comment...", so the teleprompter can reach the end. A script that ends on a word like "Share" or "Subscribe" keeps it.

## 0.9, December 2026

A pass on privacy and the bugs that could cost you words, a clipboard or a reminder. If you already use Earshot, the first time you record after updating it asks you one question.

### You choose what goes to Claude

- **Asked once, before anything is sent.** The first time you record, Earshot asks: everything on this Mac, or Claude coaching. Until you pick, every call stays on your Mac. Change it any time with **Claude coaching** in the menu.
- **One rule for every way in.** The review, follow-ups, patterns across calls and Get ideas all check the same rule right before sending, whether a call just ended or you clicked something in the menu. If a setting or a call's choice is missing or can't be read, the call stays on your Mac.
- **A kept call stays kept.** Ask for a review of a call you kept on your Mac and Earshot says so and asks first. Send it once and it goes that one time. It's never used later in patterns or Get ideas.
- **Get ideas uses only what you let go.** Learnings from calls you kept on your Mac stay out of it. Past calls are matched by the people invited, no longer by a shared word in the title.
- **Claude gets the call and nothing else.** Your own Claude Code settings, hooks, plugins and tools are switched off for Earshot's requests, only a few basic settings from your Mac are passed along, and the transcript is fenced off as call content. Without the sign-in saved by `./save-review-token.sh`, nothing is sent at all, so it can't fall back to another login.
- **Reviews stick to what was said.** Claude is told not to guess at anyone's personality, motives or feelings. A quote that isn't word for word in the transcript is flagged on the review page.

### Follow-ups: you pick, then they're added

- After a call, a notification opens the list. Each follow-up shows the words it came from and when. Tick the ones you want and they go into Reminders. Ones whose words aren't in the transcript are flagged and left unticked.
- A due date is only set when you named a day, and never before the call.
- Each follow-up carries a short tag in its Reminders note, and Earshot looks for it before adding, one run at a time per call. That's there to stop a retry, a Reminders timeout or a crash halfway from adding one again.
- Prefer the old way? **Follow-ups: add them all to Reminders** in the menu. If your Mac already had follow-ups going into Reminders, it keeps doing that.

### Dictation

- **Your words go where you started.** If you've moved to another app or window by the time they come back, or you're in a password field, nothing is pasted. Press **Control-Option-V** to paste them where you are now.
- **Your clipboard survives,** images and files included, and something you copy mid-paste is never overwritten. Two quick dictations take turns instead of tripping over each other.
- **A failed clip isn't lost.** It's kept for an hour. Choose **Try my last dictation again**.
- **Your history is yours to stop.** **Pause dictation history** and **Clear dictation history** are in the menu. Nothing typed into a password field is saved.

### Files and recording

- Transcripts, reviews, history and the meetings folder can be read only by your Mac account.
- Audio cleanup never follows a link out of the meetings folder.
- Paths with an apostrophe or a space no longer break opening a file or installing.
- The Record panel says plainly that it records everything your Mac plays, not just the call.
- If the recorder stops mid-call, the message says when, instead of saying it couldn't start.

### Under the hood

- `./tests/run.sh`: 58 checks on made-up calls, with a fake Claude and a fake Reminders. They never send anything or use your Claude plan. [HOW-IT-WORKS.md](HOW-IT-WORKS.md#the-checks) lists them.
- [PRIVACY.md](PRIVACY.md): every kind of data Earshot keeps, what can leave your Mac and how to delete it.
- [TESTING.md](TESTING.md): what to try by hand on a real Mac.
