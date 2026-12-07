"""Your follow-ups from a call, for Apple Reminders.

    .venv/bin/python meeting_followups.py "<call folder>"           read the call; then, in review mode, wait for you
                                                                    to choose, or in auto mode add them all
                                                                    (run again: retries any that didn't reach Reminders)
    .venv/bin/python meeting_followups.py "<call folder>" --approve id1,id2   add the ones you ticked
    .venv/bin/python meeting_followups.py "<call folder>" --dry     print what it found, add nothing
    .venv/bin/python meeting_followups.py "<call folder>" --again   read the call afresh, keep only new ones

meeting_finish.py runs this after the call review. Claude reads transcript.md and lists only what you said you'd
do, or were asked to do and agreed to. Each one comes with the words from the call it's based on and their time.
If those words can't be found in the transcript, the follow-up is marked "not found in the call", so you can
check it. A due date is kept only when a day was said.

Review mode (follow_ups_mode, see earshot_privacy.py) is the default on a new Mac: a notification lists what was
found and you tick the ones that go to Reminders. Auto mode adds them all, as before.

Guarding against doubles: one run at a time per call (a lock), each one is marked "pending" before it's sent to Reminders,
and each reminder's note carries an [earshot:...] tag that's looked for before anything is added. So a crash, a
timeout or a retry should find the one already there. Reading a call again (--again) skips any follow-up with the same
words from the call as one you already have.

Runs on your Claude subscription through the command line, with the same sign-in as the reviews. What goes to
Claude: the transcript, the call's date and title, and the other people's names from your calendar. Turn it off
with "follow_ups": false in settings.json.
"""
import fcntl
import hashlib
import json
import os
import re
import subprocess
import sys
from datetime import datetime

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from meeting_review import CLAUDE, CLAUDE_LEAN, NO_CLAUDE, UNTRUSTED, claude_env, lean_dir, names_only, sides, wrap   # noqa: E402
from earshot_privacy import follow_ups_mode, may_send, mark_sent_once, on, settings, why_not   # noqa: E402

SCHEMA = {"type": "object", "properties": {
    "items": {"type": "array", "maxItems": 8, "items": {"type": "object", "properties": {
        "title": {"type": "string", "description": "the follow-up, under 9 words, starting with a verb"},
        "why": {"type": "string", "description": "one plain sentence under 120 characters: what was agreed and with whom"},
        "quote": {"type": "string", "description": "the words from the transcript where it was agreed, copied exactly, under 30 words"},
        "time": {"type": "string", "description": "m:ss of that moment, from the transcript"},
        "due": {"type": "string", "description": "YYYY-MM-DD only if a day was named in the call, else empty"}},
        "required": ["title", "why", "quote", "time", "due"]}}},
    "required": ["items"]}

# Adds one reminder, unless one with the same [earshot:...] tag is already in the list. Everything comes in as
# arguments, so nothing from the call is ever read as a script. Prints "added" or "exists".
ADD = '''
on run argv
  set listName to item 1 of argv
  set tag to item 7 of argv
  tell application "Reminders"
    if not (exists list listName) then make new list with properties {name:listName}
    if (count of (reminders of list listName whose body contains tag)) > 0 then return "exists"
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
  return "added"
end run
'''


def flat(s):
    """Text made comparable: lower case, letters and digits only, single spaces."""
    return " ".join(re.sub(r"[^a-z0-9']+", " ", (s or "").lower()).split())


def found_in(quote, transcript):
    """Whether the quoted words are really in the transcript (allowing for punctuation, case, and a speaker label
    or two between the words)."""
    q = flat(quote)
    if len(q.split()) < 3:
        return False
    t = flat(re.sub(r"\*\*(Me|Them)\*\* \(\d+:\d\d(:\d\d)?\):", " ", transcript))
    return q in t


DAY = re.compile(r"\b(today|tonight|tomorrow|monday|tuesday|wednesday|thursday|friday|saturday|sunday|next week|"
                 r"end of (the )?(day|week|month)|weekend|\d{1,2}(st|nd|rd|th)|january|february|march|april|may|june|"
                 r"july|august|september|october|november|december)\b")


def check(items, transcript, day):
    """Each follow-up gets: found (its words are in the transcript), and a due date only if a day was said in those
    words and it isn't before the call."""
    for x in items:
        x["found"] = found_in(x.get("quote"), transcript)
        due = (x.get("due") or "").strip()
        try:
            ok = bool(due) and datetime.strptime(due, "%Y-%m-%d").date() >= datetime.strptime(day, "%Y-%m-%d").date()
        except ValueError:
            ok = False
        x["due"] = due if ok and x["found"] and DAY.search((x.get("quote") or "").lower()) else ""
    return items


def item_id(folder, x):
    return hashlib.sha1((os.path.basename(folder) + "|" + flat(x.get("quote")) + "|" + flat(x.get("title"))).encode()).hexdigest()[:10]


def tag(folder, x):
    return f"[earshot:{item_id(folder, x) if not x.get('id') else x['id']}]"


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
        'Be strict: a vague "let\'s stay in touch" is not one, and nor is a maybe, a joke, or something said in '
        "passing. For each, copy the exact words from the transcript where it was agreed, and their m:ss time. Give a "
        "due date only if a day was named. At most 8. An empty list is a fine answer.",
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
    try:
        out = json.loads(run.stdout or "{}").get("structured_output")
    except ValueError:
        out = None
    if not isinstance(out, dict):
        raise RuntimeError("Claude didn't send follow-ups back. " + (run.stdout or run.stderr or "")[-300:].strip())
    found = [x for x in out.get("items") or [] if isinstance(x, dict) and (x.get("title") or "").strip()][:8]
    return check(found, open(os.path.join(folder, "transcript.md")).read(), day), shortened


def add_reminder(list_name, title, note, due, tagged):
    """Adds one reminder unless one with its tag is already in the list. True if added, False if it was there."""
    y = m = d = ""
    try:
        y, m, d = (str(int(p)) for p in datetime.strptime(due, "%Y-%m-%d").strftime("%Y %m %d").split())
    except (TypeError, ValueError):
        pass
    out = subprocess.run(["osascript", "-", list_name, title, note + "\n" + tagged, y, m, d, tagged], input=ADD,
                         text=True, check=True, capture_output=True, timeout=60)
    return out.stdout.strip() != "exists"


SHORT_NOTE = "The transcript was long, so the middle of the call wasn't read for follow-ups. The start and the end were."


def save(folder, list_name, items, heading, shortened=False):
    """followups.json (each item says whether it reached Reminders) and followups.md beside the transcript.
    Written to a temporary file and moved into place, so a crash never leaves half a file."""
    path = os.path.join(folder, "followups.json")
    with open(path + ".tmp", "w") as f:
        json.dump({"read": datetime.now().isoformat(timespec="seconds"), "list": list_name, "items": items,
                   "shortened": shortened}, f, indent=1)
    os.replace(path + ".tmp", path)

    def line(x):
        box = "[x]" if x.get("in_reminders") else "[ ]"
        state = ("" if x.get("in_reminders") or x.get("found", True) is not False else " *(not found in the call: check it)*")
        state += " *(not added)*" if x.get("declined") else ""
        said = f'\n  > "{x["quote"].strip()}" ({x.get("time", "")})' if x.get("quote") else ""
        return (f"- {box} **{x['title'].strip()}**" + (f" (by {x['due']})" if x.get("due") else "")
                + f". {x.get('why', '').strip()}{state}{said}\n")
    with open(os.path.join(folder, "followups.md"), "w") as f:
        f.write(f"# Your follow-ups from {heading}\n\n" + (f"*{SHORT_NOTE}*\n\n" if shortened else "")
                + ("".join(line(x) for x in items) or "None this time.\n"))


def notify(msg):
    subprocess.run(["osascript", "-e", "on run argv", "-e", 'display notification (item 1 of argv) with title "Earshot"',
                    "-e", "end run", msg], capture_output=True)


def locked(folder):
    """One run at a time per call: the menu, the end of the call and the retry can't race each other. Returns the
    open lock file (kept until the process ends), or None if another run holds it."""
    f = open(os.path.join(folder, "followups.lock"), "w")
    try:
        fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        f.close()
        return None
    return f


def main(folder, dry=False, again=False, send=False, approve=None):
    """Run again on a call and only the follow-ups that didn't reach Reminders are tried again. With --again, Claude
    reads the call afresh and follow-ups with the same words from the call as one you have are skipped.
    approve: the ids you ticked in the review panel; the rest of the waiting ones are marked not added."""
    folder = os.path.abspath(folder)
    if not os.path.exists(os.path.join(folder, "transcript.md")):
        sys.exit("No transcript.md in " + folder)
    lock = None if dry else locked(folder)
    if not dry and lock is None:
        print("Follow-ups are already running for this call.")
        return
    try:
        meta = json.load(open(os.path.join(folder, "meeting.json")))
        meta = meta if isinstance(meta, dict) else {}
    except (OSError, ValueError):
        meta = {}
    try:
        saved = json.load(open(os.path.join(folder, "followups.json")))
        saved = saved if isinstance(saved, dict) else None
    except (OSError, ValueError):
        saved = None
    started = datetime.fromtimestamp(meta.get("started", os.path.getmtime(folder)))
    title = meta.get("event") or "a call"
    when = started.strftime("%a %-d %b %Y")
    heading = f"{title}, {when}"
    list_name = (saved or {}).get("list") or settings().get("reminders_list") or "Earshot"
    items = [x for x in (saved or {}).get("items") or [] if isinstance(x, dict)]
    shortened = bool((saved or {}).get("shortened"))
    for x in items:
        x.setdefault("id", item_id(folder, x))
        if x.get("in_reminders") is False and "chosen" not in x:   # from before review mode: it was on its way
            x["chosen"] = True
    if approve is None and (saved is None or again or dry):
        have_q = {flat(x.get("quote")) for x in items if x.get("quote")}
        have_t = {flat(x.get("title")) for x in items}
        found, shortened = ask_claude(folder, meta, started.strftime("%Y-%m-%d"), send)
        for x in found:
            if flat(x.get("quote")) in have_q or flat(x.get("title")) in have_t:
                continue                                        # one you already have, perhaps worded differently
            x["id"] = item_id(folder, x)
            items.append(x)
    for x in items:
        x.setdefault("note", f"From your call on {when} ({title}). {x.get('why', '').strip()}")
    if dry:
        for x in items:
            if not x.get("in_reminders"):
                print(f"- {x['title']}" + (f" (due {x['due']})" if x.get("due") else "") + f"\n  {x['note']}"
                      + (f'\n  "{x["quote"]}" ({x.get("time", "")})' if x.get("quote") else "")
                      + ("" if x.get("found", True) is not False else "\n  (not found in the call: check it)"))
        print(f"{sum(not x.get('in_reminders') for x in items)} follow-up(s) found. Nothing was added (--dry).")
        if shortened:
            print(SHORT_NOTE)
        return
    # Which ones go to Reminders now. Waiting = found but not yet chosen (review mode).
    waiting = [x for x in items if not x.get("in_reminders") and not x.get("declined") and "chosen" not in x]
    if approve is not None:
        for x in waiting:
            x["chosen"] = x["id"] in approve
            if not x["chosen"]:
                x["declined"] = True
    elif follow_ups_mode() == "auto":
        for x in waiting:
            x["chosen"] = True
    go = [x for x in items if x.get("chosen") and not x.get("in_reminders") and not x.get("declined")]
    save(folder, list_name, items, heading, shortened)
    if not go:
        ask = [x for x in items if not x.get("in_reminders") and not x.get("declined") and "chosen" not in x]
        if ask:                                                  # review mode: Hammerspoon shows them to you
            open(os.path.join(folder, "followups-new"), "w").close()
        return
    added = missed = 0
    for x in go:
        x["pending"] = True                                      # if this run dies now, the next one checks first
        save(folder, list_name, items, heading, shortened)
        try:
            add_reminder(list_name, x["title"].strip(), x["note"], x.get("due") or "", tag(folder, x))
            x["in_reminders"] = True
            added += 1
        except (subprocess.SubprocessError, OSError) as err:
            x["in_reminders"] = False                            # tried again later; the tag stops a double
            missed += 1
            print("Couldn't add to Reminders:", x["title"], getattr(err, "stderr", "") or err, file=sys.stderr)
        x.pop("pending", None)
        save(folder, list_name, items, heading, shortened)
    n = added + missed
    notify((f"{n} follow-up{'s' if n > 1 else ''} from your call, in Reminders ({list_name})." if not missed else
            f"{added} of {n} follow-ups reached Reminders. The rest are in followups.md, and are tried again "
            "next time follow-ups run on this call.") + (" " + SHORT_NOTE if shortened else ""))


def run(folder, dry=False, again=False, send=False, approve=None):
    """main(), but any failure leaves followups-problem.txt with a plain reason, which Hammerspoon turns into a
    "Follow-ups couldn't run" notification. A run that works clears it."""
    problem = os.path.join(os.path.abspath(folder), "followups-problem.txt")
    try:
        main(folder, dry, again, send, approve)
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
    chosen = None
    if "--approve" in sys.argv:
        i = sys.argv.index("--approve")
        chosen = set((sys.argv[i + 1] if i + 1 < len(sys.argv) else "").split(",")) - {""}
    if not on("follow_ups") and chosen is None and "--dry" not in sys.argv and "--send" not in sys.argv:
        sys.exit(0)
    run(sys.argv[1], "--dry" in sys.argv, "--again" in sys.argv, "--send" in sys.argv, chosen)
