"""Your follow-ups from a call, added to Apple Reminders.

    .venv/bin/python meeting_followups.py "<call folder>"           read the call, add your follow-ups
    .venv/bin/python meeting_followups.py "<call folder>" --dry     print what it would add, add nothing
    .venv/bin/python meeting_followups.py "<call folder>" --again   read a call that was already read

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
from meeting_review import CLAUDE, CLAUDE_LEAN, claude_env, lean_dir   # noqa: E402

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


def ask_claude(folder, meta, day):
    transcript = open(os.path.join(folder, "transcript.md")).read()[:90000]
    what = meta.get("event") or meta.get("goal") or "a call"
    prompt = "\n".join([
        f'This is the transcript of a call the user recorded on {day} ({what}). "Me" is the user; "Them" is the other '
        "person or people.",
        "List the follow-ups that are the user's own: things they said they would do, or that they were asked to do and "
        "agreed to. Leave out what the other person will do, general advice, and anything already done during the call. "
        'Be strict: a vague "let\'s stay in touch" is not one. At most 5. An empty list is a fine answer.',
        "Plain words, no em dashes.",
        "",
        "Calendar names for the other people: " + (", ".join(map(str, meta.get("people") or [])) or "none") + ".",
        "",
        "TRANSCRIPT",
        transcript,
    ])
    run = subprocess.run([CLAUDE, "-p", "--no-session-persistence", "--model", "sonnet", "--output-format", "json",
                          "--tools", "", *CLAUDE_LEAN, "--json-schema", json.dumps(SCHEMA)],
                         input=prompt, capture_output=True, text=True, timeout=240, env=claude_env(), cwd=lean_dir())
    out = json.loads(run.stdout or "{}").get("structured_output")
    if not isinstance(out, dict):
        raise RuntimeError("Claude didn't send follow-ups back. " + (run.stdout or run.stderr or "")[-300:].strip())
    return [x for x in out.get("items") or [] if (x.get("title") or "").strip()][:5]


def add_reminder(list_name, title, note, due):
    y = m = d = ""
    try:
        y, m, d = (str(int(p)) for p in datetime.strptime(due, "%Y-%m-%d").strftime("%Y %m %d").split())
    except (TypeError, ValueError):
        pass
    subprocess.run(["osascript", "-", list_name, title, note, y, m, d], input=ADD, text=True, check=True,
                   capture_output=True, timeout=60)


def main(folder, dry=False, again=False):
    folder = os.path.abspath(folder)
    done = os.path.join(folder, "followups.json")
    if os.path.exists(done) and not again and not dry:
        return
    if not os.path.exists(os.path.join(folder, "transcript.md")):
        sys.exit("No transcript.md in " + folder)
    try:
        meta = json.load(open(os.path.join(folder, "meeting.json")))
    except (OSError, ValueError):
        meta = {}
    started = datetime.fromtimestamp(meta.get("started", os.path.getmtime(folder)))
    items = ask_claude(folder, meta, started.strftime("%Y-%m-%d"))
    title = meta.get("event") or "a call"
    when = started.strftime("%a %-d %b %Y")
    list_name = settings().get("reminders_list") or "Earshot"
    missed = 0
    for x in items:
        x["note"] = f"From your call on {when} ({title}). {x.get('why', '').strip()}"
        if dry:
            print(f"- {x['title']}" + (f" (due {x['due']})" if x.get("due") else "") + f"\n  {x['note']}")
            continue
        try:
            add_reminder(list_name, x["title"].strip(), x["note"], x.get("due") or "")
            x["in_reminders"] = True
        except (subprocess.SubprocessError, OSError) as err:
            x["in_reminders"] = False
            missed += 1
            print("Couldn't add to Reminders:", x["title"], getattr(err, "stderr", "") or err, file=sys.stderr)
    if dry:
        print(f"{len(items)} follow-up(s). Nothing was added (--dry).")
        return
    with open(done, "w") as f:
        json.dump({"read": datetime.now().isoformat(timespec="seconds"), "list": list_name, "items": items}, f, indent=1)
    # Also as followups.md beside the transcript, so they're never lost if Reminders couldn't be reached.
    with open(os.path.join(folder, "followups.md"), "w") as f:
        f.write(f"# Your follow-ups from {title}, {when}\n\n" + ("".join(
            f"- [ ] **{x['title'].strip()}**" + (f" (by {x['due']})" if x.get("due") else "") + f". {x.get('why', '').strip()}\n"
            for x in items) or "None this time.\n"))
    if items:
        n = len(items)
        msg = (f"{n} follow-up{'s' if n > 1 else ''} from your call, in Reminders ({list_name})." if not missed else
               f"{n} follow-up{'s' if n > 1 else ''} from your call. Reminders couldn't be reached, so they're in followups.md.")
        subprocess.run(["osascript", "-e", "on run argv", "-e", 'display notification (item 1 of argv) with title "Earshot"',
                        "-e", "end run", msg], capture_output=True)


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    if not settings().get("follow_ups", True) and "--dry" not in sys.argv:
        sys.exit(0)
    main(sys.argv[1], "--dry" in sys.argv, "--again" in sys.argv)
