# Trying Earshot by hand

`./tests/run.sh` checks the logic on made-up calls. These are the things only a real Mac can show: a microphone, macOS permissions, Reminders and a fresh install. Each takes a minute or two. Use a test call with a friend who knows they're being recorded, or a video playing to yourself.

Write down what you see next to each one, with your macOS version and Mac model.

## Install

- [ ] On a Mac that never had Earshot, follow the README's install. Every permission page opens and says what to click.
- [ ] Install from a folder whose name has a space and an apostrophe in it (for example `~/Sam's Apps/earshot`). Dictation and the menu still work.
- [ ] Run `./save-review-token.sh` and paste the sign-in at the hidden prompt. Nothing you paste shows on screen.

## The first-use choice

- [ ] Before choosing, record a 30-second test call. No review and no follow-ups come, and the call shows as kept on your Mac.
- [ ] The first time you press Record, the Claude coaching panel appears once. Pick **Keep it on my Mac**. Record a call: still nothing goes to Claude.
- [ ] Switch to **Claude coaching: on** in the menu. Record a call with **Keep this call on my Mac** unticked. A review and a follow-ups notification arrive.
- [ ] Record a call with **Keep this call on my Mac** ticked. Then ask for its review from Recent meetings. Earshot says it was kept and offers **Send this once**. Click **Keep it on my Mac**: nothing is sent.

## Recording

- [ ] The Record panel says it records everything your Mac plays.
- [ ] Play a video in another tab during a test call. It's in the recording. (That's expected. This is the check that the notice is true.)
- [ ] Lock the screen mid-call. The notification says when recording stopped, and what was recorded is transcribed.
- [ ] Turn off Microphone for Hammerspoon in System Settings and record. Earshot says which side is missing and which permission to check.

## Follow-ups

- [ ] After a call where you promised something, the notification opens a list with your words and the time beside each one. Untick one and add the rest. Only the ticked ones are in the Earshot list in Reminders.
- [ ] Choose the call's follow-ups again from Recent meetings. Nothing new is added.
- [ ] Set **Follow-ups: add them all to Reminders**, record another call. They go straight in, once each.
- [ ] Deny Hammerspoon access to Reminders. The notification says what went wrong, and `followups.md` still lists them.

## Dictation

- [ ] Hold Fn in Notes, say a sentence, let go. It lands in Notes.
- [ ] Hold Fn in Notes, say a long sentence, let go and switch to another app straight away. Nothing is pasted, and an alert mentions Control-Option-V. Press it: the words land where you are.
- [ ] Copy an image, then dictate into Notes. Paste afterwards: the image is still on the clipboard.
- [ ] Dictate into a password field (a browser login page, without submitting). Nothing is pasted, and the words aren't in Control-Option-H history.
- [ ] Quit the speech server (`pkill whisper-server`) and dictate straight away. Earshot keeps the clip. **Try my last dictation again** in the menu types it once the server is back.
- [ ] **Pause dictation history**, dictate, check Control-Option-H: the new words aren't there. **Clear dictation history** empties it after asking.

## Files

- [ ] In Terminal, `ls -l ~/"Earshot Meetings"` shows the call folders as `drwx------` (only you).
- [ ] Make a link inside an old call's folder to a file elsewhere, and set its date back 31 days. After the daily cleanup the file the link points to is still there.
