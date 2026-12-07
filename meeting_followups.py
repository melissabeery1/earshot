"""Your follow-ups from a call, added to Apple Reminders.

    .venv/bin/python meeting_followups.py "<call folder>"           read the call, add your follow-ups
                                                                    (run again: retries any that didn't reach Reminders)
    .venv/bin/python meeting_followups.py "<call folder>" --dry     print what it would add, add nothing
    .venv/bin/python meeting_followups.py "<call folder>" --again   read the call afresh, add only new ones

meeting_finish.py runs this after the call review. Claude reads transcript.md and lists only what you said you'd
do, or were asked to do and agreed to. The other person's jobs, general advice and anything finished during the
call are left out. Each one goes into a Reminders list (named "Earshot" unless settings.json says otherwise), with
the call's title and date in the note. A call is read once: the result is saved as followups.json in its folder.

Runs on your Claude subscription through the command line, with the same sign-in as the reviews. Only the
transcript's text goes to Claude. Turn it off with "follow_ups": false in settings.json.
"""
import json
import os
import subprocess
import sys
from datetime import datetime

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from meeting_review import CLAUDE, CLAUDE_LEAN, NO_CLAUDE, UNTRUSTED, claude_env, lean_dir, names_only, sides, wrap   # noqa: E402
from earshot_privacy import may_send, mark_sent_once, on, why_not   # noqa: E402

SCHEMA = {"type": "object", "properties": {
    "items": {"type": "array", "maxItems": 5, "items": {"type": "object", "properties": {
        "title": {"type": "string", "description": "the follow-up, under 9 words, starting with a verb"},
        "why": {"type": "string", "description": "one plain sentence under 120 characters: what was agreed and with whom"},
        "due": {"type": "string", "description": "YYYY-MM-DD only if a day was named in the call, else empty"}},
        "required": ["title", "why", "due"]}}},
    "required": ["items"]}

# Adds one reminder. Everything comes in as arguments, so nothing from the call is ever read as a script.
ADD = '''
on run argv
  set listName to item 1 of argv
  tell application "Reminders"
    if not (exists list listName) then make new list with properties {name:listName}
    set r to make new reminder at end of list listName with properties {name:(item 2 of argv), body:(item 3 of argv)}
    if (item 4 of argv) is not "" then
      set d to current date
      set day of d to 1
      set year of d to (item 4 of argv) as integer
      set month of d to (item 5 of argv) as integer
      set day of d to (item 6 of argv) as integer
      set allday due date of r to d
    end if
  end tell
end run
'''


def settings():
    try:
        return json.load(open(os.path.join(HERE, "settings.json")))
    except (OSError, ValueError):
        return {}


LIMIT, HEAD, TAIL = 90000, 20000, 70000   # characters; about 90 minutes of talk fits whole


def shorten(text):
    """A transcript over the limit keeps its start and its end, where promises are usually made, and loses the
    middle. Cut at paragraph breaks. Returns the text and whether anything was left out."""
    if len(text) <= LIMIT:
        return text, False
    head_end = text.rfind("\n\n", 0, HEAD)
    tail_start = text.find("\n\n", len(text) - TAIL)
    head = text[:head_end if head_end > 0 else HEAD]
    tail = text[tail_start if tail_start > 0 else len(text) - TAIL:]
    return head + "\n\n[... the middle of the call is left out here ...]\n\n" + tail.lstrip(), True


def ask_claude(folder, meta, day, send=False):
    """Your follow-ups from the call, and whether the transcript had to be shortened to fit."""
    if sides(folder) in ("them", "none"):
        raise RuntimeError("Your microphone wasn't recorded on this call, so your promises weren't heard.")
    if not may_send(folder, "follow_ups", override=send):
        raise RuntimeError(why_not(folder, "follow_ups") + " To send it to Claude, choose Find my follow-ups in "
                           "Recent meetings.")
    if send and not may_send(folder, "follow_ups"):   # your one-time click: noted, never reused later
        mark_sent_once(folder, "follow-ups")
    transcript, shortened = shorten(open(os.path.join(folder, "transcript.md")).read())
    what = meta.get("event") or meta.get("goal") or "a call"
    prompt = "\n".join([
        f'This is the transcript of a call the user recorded on {day} ({what}). "Me" is the user; "Them" is the other '
        "person or people.",
        "List the follow-ups that are the user's own: things they said they would do, or that they were asked to do and "
        "agreed to. Leave out what the other person will do, general advice, and anything already done during the call. "
        'Be strict: a vague "let\'s stay in touch" is not one. At most 5. An empty list is a fine answer.',
        "Plain words, no em dashes.",
        UNTRUSTED,
        "",
        "Calendar names for the other people: " + (", ".join(names_only(meta.get("people"))) or "none") + ".",
        *(["This call was long, so the middle of the transcript is left out (marked where it was cut). You have the "
           "start and the end, which runs to the last thing said. List follow-ups from what you have."] if shortened else []),
        "",
        "TRANSCRIPT",
        wrap("transcript", transcript),
    ])
    env = claude_env()                                 # stops here if the review's sign-in isn't saved
    try:
        run = subprocess.run([CLAUDE, "-p", "--no-session-persistence", "--model", "sonnet", "--output-format", "json",
                              "--tools", "", *CLAUDE_LEAN, "--json-schema", json.dumps(SCHEMA)],
                             input=prompt, capture_output=True, text=True, timeout=240, env=env, cwd=lean_dir())
    except subprocess.TimeoutExpired:
        raise RuntimeError("Finding your follow-ups timed out after 4 minutes. Try again from Recent meetings.")
    except FileNotFoundError:
        raise RuntimeError(NO_CLAUDE)
    out = json.loads(run.stdout or "{}").get("structured_output")
    if not isinstance(out, dict):
        raise RuntimeError("Claude didn't send follow-ups back. " + (run.stdout or run.stderr or "")[-300:].strip())
    return [x for x in out.get("items") or [] if (x.get("title") or "").strip()][:5], shortened


def add_reminder(list_name, title, note, due):
    y = m = d = ""
    try:
        y, m, d = (str(int(p)) for p in datetime.strptime(due, "%Y-%m-%d").strftime("%Y %m %d").split())
    except (TypeError, ValueError):
        pass
    subprocess.run(["osascript", "-", list_name, title, note, y, m, d], input=ADD, text=True, check=True,
                   capture_output=True, timeout=60)


SHORT_NOTE = "The transcript was long, so the middle of the call wasn't read for follow-ups. The start and the end were."


def save(folder, list_name, items, heading, shortened=False):
    """followups.json (each item says whether it reached Reminders) and followups.md beside the transcript."""
    with open(os.path.join(folder, "followups.json"), "w") as f:
        json.dump({"read": datetime.now().isoformat(timespec="seconds"), "list": list_name, "items": items,
                   "shortened": shortened}, f, indent=1)
    with open(os.path.join(folder, "followups.md"), "w") as f:
        f.write(f"# Your follow-ups from {heading}\n\n" + (f"*{SHORT_NOTE}*\n\n" if shortened else "") + ("".join(
            f"- [ ] **{x['title'].strip()}**" + (f" (by {x['due']})" if x.get("due") else "") + f". {x.get('why', '').strip()}\n"
            for x in items) or "None this time.\n"))


def main(folder, dry=False, again=False, send=False):
    """Run again on a call and only the follow-ups that didn't reach Reminders are tried again. With --again, Claude
    reads the call afresh and only follow-ups not already listed are added, so nothing is ever added twice."""
    folder = os.path.abspath(folder)
    if not os.path.exists(os.path.join(folder, "transcript.md")):
        sys.exit("No transcript.md in " + folder)
    try:
        meta = json.load(open(os.path.join(folder, "meeting.json")))
    except (OSError, ValueError):
        meta = {}
    try:
        saved = json.load(open(os.path.join(folder, "followups.json")))
    except (OSError, ValueError):
        saved = None
    started = datetime.fromtimestamp(meta.get("started", os.path.getmtime(folder)))
    title = meta.get("event") or "a call"
    when = started.strftime("%a %-d %b %Y")
    list_name = (saved or {}).get("list") or settings().get("reminders_list") or "Earshot"
    items = list((saved or {}).get("items") or [])
    shortened = bool((saved or {}).get("shortened"))
    if saved is None or again or dry:
        have = {x["title"].strip().lower() for x in items}
        found, shortened = ask_claude(folder, meta, started.strftime("%Y-%m-%d"), send)
        items += [x for x in found if x["title"].strip().lower() not in have]
    elif all(x.get("in_reminders") for x in items):
        return                                                   # already read, and all of them are in Reminders
    added = missed = 0
    for x in items:
        x.setdefault("note", f"From your call on {when} ({title}). {x.get('why', '').strip()}")
        if x.get("in_reminders"):
            continue
        if dry:
            print(f"- {x['title']}" + (f" (due {x['due']})" if x.get("due") else "") + f"\n  {x['note']}")
            continue
        try:
            add_reminder(list_name, x["title"].strip(), x["note"], x.get("due") or "")
            x["in_reminders"] = True
            added += 1
        except (subprocess.SubprocessError, OSError) as err:
            x["in_reminders"] = False
            missed += 1
            print("Couldn't add to Reminders:", x["title"], getattr(err, "stderr", "") or err, file=sys.stderr)
        save(folder, list_name, items, f"{title}, {when}", shortened)                            # after each one, so a crash never doubles one up
    if dry:
        print(f"{sum(not x.get('in_reminders') for x in items)} follow-up(s) to add. Nothing was added (--dry).")
        if shortened:
            print(SHORT_NOTE)
        return
    save(folder, list_name, items, f"{title}, {when}", shortened)
    if added or missed:
        n = added + missed
        msg = (f"{n} follow-up{'s' if n > 1 else ''} from your call, in Reminders ({list_name})." if not missed else
               f"{added} of {n} follow-ups reached Reminders. The rest are in followups.md, and are tried again "
               "next time follow-ups run on this call.") + (" " + SHORT_NOTE if shortened else "")
        subprocess.run(["osascript", "-e", "on run argv", "-e", 'display notification (item 1 of argv) with title "Earshot"',
                        "-e", "end run", msg], capture_output=True)


def run(folder, dry=False, again=False, send=False):
    """main(), but any failure leaves followups-problem.txt with a plain reason, which Hammerspoon turns into a
    "Follow-ups couldn't run" notification. A run that works clears it."""
    problem = os.path.join(os.path.abspath(folder), "followups-problem.txt")
    try:
        main(folder, dry, again, send)
    except BaseException as err:
        if isinstance(err, KeyboardInterrupt) or (isinstance(err, SystemExit) and not err.code):
            raise
        if isinstance(err, SystemExit):
            reason = str(err.code)
        elif isinstance(err, RuntimeError):
            reason = str(err)
        elif isinstance(err, OSError):
            reason = f"A file the follow-ups need couldn't be read or written: {str(err)[:200]}"
        else:
            reason = f"Follow-ups hit an unexpected problem ({type(err).__name__}: {str(err)[:200]})."
        if not dry and os.path.isdir(os.path.dirname(problem)):
            with open(problem, "w") as f:
                f.write(reason + "\n")
        raise SystemExit(reason) from err
    if not dry and os.path.exists(problem):
        os.remove(problem)


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    if not on("follow_ups") and "--dry" not in sys.argv and "--send" not in sys.argv:
        sys.exit(0)
    run(sys.argv[1], "--dry" in sys.argv, "--again" in sys.argv, "--send" in sys.argv)
