# How Earshot was built

Melissa Beery built Earshot in three weeks, with Claude, and tuned it on her own calls every day. Each part below is something she measured, and what changed because of it. Useful if you want to build something like it.

Back to the [README](README.md).

## 1. Start simple, then measure

Version one was 300 lines of Lua: ffmpeg recorded while Fn was held, and a Whisper server turned the clip into text. Its own history file showed exactly what to fix:

- **First words cut off:** "Side of this new script" instead of "Inside of this new script". Timing showed ffmpeg took half a second to start listening, and people start talking the moment they press the key.
- **Last words cut off:** "Put this note into". Recording stopped the instant the key came up.
- **Invented sentences:** "And I'll see you next time." Whisper fills silence with phrases it has seen thousands of times.
- **Slow after a break:** the first dictation after a few minutes took 3.5 seconds. Apple's graphics memory let go of the model after 180 seconds idle.
- **Two servers running at once:** an old copy ignored the normal stop signal and survived two weeks of restarts.

**Fixes:** a small Swift recorder that starts in about 0.1 seconds and keeps listening 0.3 seconds after release. Whisper's built-in voice detection on the server. A keep-alive setting (`GGML_METAL_RESIDENCY_KEEP_ALIVE_S`) plus a tiny warm-up clip every 2.5 minutes. A force-stop of stray servers on every start.

**Lesson:** keep a log of what the tool produced. The bugs were all sitting in plain sight in `history.txt`.

## 2. Built for Bluetooth headphones

One morning dictation turned a normal sentence into "Nova's night was gone". The cause: wireless headphones had become the Mac's microphone. Their headset mic is narrow, muffled audio, and turning it on changes the audio format mid-stream, which crashed the recorder.

The first fix, pointing Apple's audio engine at the built-in mic, crashed too. The engine insists on the system's default input. Rebuilding the recorder on `AVCaptureSession`, which takes a named device, fixed it for good.

**Lesson:** test with the hardware people actually wear.

## 3. A side-by-side test against the paid notetaker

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

## 4. The scorecard: trust the sound, not the transcript

The first scorecard said the user interrupted 35 times in 30 minutes. Wrong: Whisper's line endings run on into the silence after someone stops, so every handover looked like an overlap.

Measuring from the audio fixed it. Each side has its own track on one clock, so loudness frame by frame shows exactly who is talking. The real number was 12, and the other person did it 12 times too. That's two people talking with energy.

**Lesson:** when two signals disagree, measure the one nearer to reality.

## 5. A grade built on published measures

The grade had to borrow from published research, not invent its own yardstick. There's no single test that grades a call automatically. The validated listening scales are filled in by a trained observer or the other person. So Earshot combines:

- **things a computer can count from audio,** each matched to a published benchmark
- **a published listening scale** (Bodie's Active-Empathic Listening Scale) **rated by Claude acting as the observer**, with a quoted moment behind every score. The scale was validated for people rating each other, not for an AI reading a transcript, so treat the scores as coaching, not a measurement

Reflections per question are counted by Claude, because word matching misses the best ones. "Branching out your ecosystem" is a perfect reflection that shares no words with what the other person said.

**Lesson:** say which parts are evidence and which are your own judgment. The science tab does exactly that.

## 6. Make the review usable in two minutes

A wall of numbers doesn't change how you talk. The review page is built so you can act on it in two minutes:

- Every finding is pinned to a moment: what they said, what you said, and the words to try instead.
- A play button for each moment, timed from Whisper's own line timings, so you hear the exchange instead of reading it. Clips were checked by transcribing them again.
- The grade and talk-versus-listen bar at the top. A sticky bar to jump between sections.

Readability got its own pass. Pink text on white and a murky dark mode were both hard to read, so colour now only marks what kind of card you're looking at.

## 7. Context changes the grade

A call where you're being advised shouldn't be graded like a pitch. With an optional goal, or a call type the review works out itself, a call that scored D− became C−. The talk-share bars were marked "doesn't apply", and the review says whether you got what you came for.

Prep before the call came next, so the goal is written when the meeting is booked rather than in the scramble just before it. A self-rating at the end of each call came with it: rating yourself before you read the review makes the gap visible.

## 8. A live coach, not just a report

The hardest request: notice, during the call, when someone asks a question that invites a long answer, and put a one-minute timer on screen.

The recorder already separated the two sides, so it needed two additions: loudness for each side five times a second, and a live copy of the other side's audio. When they finish speaking, their last few seconds go to the speech server that dictation keeps warm, and the words are checked against patterns for open questions.

Whisper takes about a second, and people start answering faster than that. So the timer counts from when you actually started talking, not from when the question was recognised. It was tested by replaying a real call in real time: it caught "So what's new with you?" and timed the answer.

## 9. Small engineering notes

- **Calendar access needed its own tiny app.** Hammerspoon can't request calendar access, and a plain command line can't either. A minimal app bundle (`LSUIElement`, with a calendar usage description) can, and Hammerspoon runs it in the background.
- **Your own calendar events look different from invites.** Events you create often have no guests, and Google keeps Meet links where the Mac's calendar doesn't show them. So every timed event counts as a possible call, except daily repeats, flights and long blocks.
- **The review needs its own sign-in, and a lean setup.** The command line's normal sign-in is shared with the Claude desktop app, so one would sign the other out. A long-lived token from `claude setup-token` fixed that. And with every plugin and connected app loaded, a one-line request was 260,000 tokens and refused, so reviews run with `--strict-mcp-config --disable-slash-commands` from an empty folder (about 10,000).
- **Review notifications come through a marker file.** The review runs as a detached process, so it can't call back into Hammerspoon. Instead it drops a `review-new` file, and a folder watcher turns that into a clickable notification.
- **Panels that take typing are small web views.** Hammerspoon's drawing canvas can't take keyboard input, so the record, prep, goal and self-rating panels are tiny web pages that post their answers back. They never take focus from your call app until you click into them. The goal box first used Hammerspoon's built-in text prompt. That prompt is modal: until it's answered, all of Hammerspoon stops, dictation included, and the app can't be quit. When it slipped behind other windows, the whole thing looked broken.
- **Dictation repairs itself.** macOS switches off a key listener (an event tap) whenever the app that owns it stalls, even briefly, and never switches it back on. Fn simply stopped working until a restart. A 5-second check now turns the listener back on and restarts the speech server or the recorder if either has stopped.
- **Short clips are four times faster.** Whisper always encodes a 30-second window, so a two-word clip cost as much as a long one: about 3.5 seconds on an M4. Each clip now sends `audio_ctx` sized to its length (50 steps a second plus a margin, never under 512, since smaller windows garbled short clips). Measured on an M4: a 2-second clip went from 4.2 to 0.9 seconds, an 18-second one from 5.5 to 3.5, with the same words.
- **A frozen server gets replaced.** whisper-server can freeze without quitting: it keeps its port and never answers, so a check for "is it running" passes while every clip waits forever. Each clip now has a 20-second limit, and the warm-up clip every 2.5 minutes doubles as a health check. Either one timing out forces the server off and starts a fresh one.
- **Typesetting rules are enforced in code.** The pages pass a layout checker at four widths: no single word alone on a last line, and no sentence starting at the end of a line. The page generator joins words with non-breaking spaces where needed.

Back to the [README](README.md).
