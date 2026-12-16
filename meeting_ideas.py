"""Ideas for an upcoming call: what to touch on, questions to ask, and your own habit to watch.

    .venv/bin/python meeting_ideas.py call.json      call.json: {"title", "about", "goal", "notes", "people"}

Used by the prep panel (meetings.lua, "Get ideas"). Prints one JSON object. Claude reads what you typed about the
call, your learnings across calls, and the learnings from up to two past calls with the same people, so the ideas fit
both the call and what you're working on. Runs on your Claude subscription through the command line, like the reviews.
Only text goes to Claude.

Only calls you let go to Claude from the start are part of it (earshot_privacy.may_reuse): never a call kept on your
Mac, one you sent once from the menu, or one whose choice is missing. A past call counts as "with the same people"
only when someone on this call's invite was on its invite too. With Claude coaching off, it runs only when the panel
passes --send, after asking you.
"""
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from meeting_review import CLAUDE, CLAUDE_LEAN, NO_CLAUDE, UNTRUSTED, NoToken, claude_env, lean_dir, names_only, wrap   # noqa: E402
from meeting_history import MEET, calls, kept_patterns, shared   # noqa: E402
from earshot_privacy import cloud_choice, may_reuse   # noqa: E402

SCHEMA = {"type": "object", "properties": {
    "goal": {"type": "string", "description": "what they want from this call: theirs if they gave one, kept as it is; "
             "if not, the most likely goal for a call like this, in plain words as they'd say it, under 16 words"},
    "opener": {"type": "string", "description": "a natural first thing to say once hellos are done, under 25 words"},
    "touch_on": {"type": "array", "minItems": 3, "maxItems": 5, "items": {"type": "object", "properties": {
        "point": {"type": "string", "description": "a topic or point to raise, under 12 words"},
        "why": {"type": "string", "description": "one short sentence on why it matters for this call"},
        "link": {"type": "string", "description": "the address of a page that shows it (one of their tools, a show, a "
                 "festival), copied exactly from ABOUT THEM or THE CALL; empty if neither has one"}},
        "required": ["point", "why", "link"]}},
    "questions": {"type": "array", "minItems": 3, "maxItems": 5, "items": {"type": "string"},
                  "description": "open questions to ask them, each under 20 words"},
    # 15 Dec 2026, her: "the smaller context ... under the questions that you came up with for me to ask". Kept beside the
    # questions, not inside them, so everything that reads the questions as plain text (the Morning page) still works.
    "question_notes": {"type": "array", "minItems": 3, "maxItems": 5, "items": {"type": "string"},
                       "description": "for each question, in the same order, what asking it does for the user, under 12 "
                       "words, e.g. 'Lets you place yourself as the bridge.'"},
    "watch_for": {"type": "string", "description": "their own habit most likely to show up on this call, and what to do instead, under 30 words"},
    "from_before": {"type": "string", "description": "if a past call with these people is given, one sentence on what to pick up from it; else empty"}},
    "required": ["goal", "opener", "touch_on", "questions", "question_notes", "watch_for", "from_before"]}


def who(people):
    """Invite entries made comparable: each email on its own, and each name in lower case. "Sam Lee <sam@x.com>"
    gives both "sam@x.com" and "sam lee"."""
    out = set()
    for p in people or []:
        p = str(p).lower()
        out.update(re.findall(r"[\w.+-]+@[\w-]+(?:\.[\w-]+)+", p))
        name = re.sub(r"[(<]?[\w.+-]+@[\w-]+(?:\.[\w-]+)+[)>]?", "", p).strip(" ,;")
        if len(name) >= 3:
            out.add(" ".join(name.split()))
    return out


def past_calls(call):
    """Learnings from up to two earlier reviewed calls with the same people: someone on this invite was on theirs.
    Title words never count, so a shared word like "weekly" can't pull in an unrelated call. Only calls that may
    be shared."""
    want = who(call.get("people"))
    if not want:
        return []
    found = []
    for name in sorted(os.listdir(MEET), reverse=True):
        folder = os.path.join(MEET, name)
        lm = os.path.join(folder, "learnings.md")
        if not os.path.exists(lm) or not may_reuse(folder):
            continue
        try:
            meta = json.load(open(os.path.join(folder, "meeting.json")))
        except (OSError, ValueError):
            continue
        if isinstance(meta, dict) and want & who(meta.get("people")):
            found.append(open(lm).read()[:5000])
        if len(found) == 2:
            break
    return found


def learnings_text():
    """Your learnings across calls, rebuilt from the shareable calls only (not Learnings.md, which has them all).
    The patterns go in only when every call they came from may be shared."""
    import meeting_learnings
    items = shared(calls())
    if not items:
        return "(no reviewed calls yet)"
    try:
        p = json.load(open(os.path.join(MEET, "patterns.json")))
        pats = (kept_patterns(p, items) if p.get("calls") and all(may_reuse(os.path.join(MEET, n)) for n in p["calls"])
                else None)                                   # and none of them since left out of your average
    except (OSError, ValueError, KeyError, AttributeError, TypeError):
        pats = None
    return meeting_learnings.overall_md(items, pats).split("## Playbook: lines to try")[0][:9000]


def about_you():
    """Their About you (Meetings/about-you.md, written on the People tab): roles, shows, and the things they've built.
    15 Dec 2026, her: "claude should be able to give me an example of my own tools since I built most of them"."""
    try:
        return open(os.path.join(MEET, "about-you.md")).read()[:6000]
    except OSError:
        return ""


URL = re.compile(r"https?://[^\s<>\"')\]]+")
PROOF = ("When a point is about their own experience or proof of a skill, name one specific thing from About them (a "
         "show, a role, a tool they built) and what it did. Never a placeholder like 'one AI workflow you have run' or "
         "'a show you delivered': pick the real one that fits this call best. ")


def main():
    args = [a for a in sys.argv[1:] if a != "--send"]
    call = json.load(open(args[0])) if args else json.load(sys.stdin)
    if cloud_choice() != "on" and "--send" not in sys.argv:
        print(json.dumps({"error": "Claude coaching is off, so nothing was sent."}))
        return
    learnings = learnings_text()
    before = past_calls(call)
    you = about_you()
    prompt = (
        "The user has a call coming up and wants a few ideas before it. Give them things to touch on, open questions "
        "to ask, a natural opener, and the one habit of theirs to watch on this call, taken from their learnings. "
        "If they didn't say what they want from the call, suggest the most likely goal; it's a draft they can change. "
        "Fit everything to what this call is about and what they want from it. Concrete and specific to this call, "
        "not generic advice. If the call has who_they_are (what a web search found about the people on it), fit the "
        "opener and questions to those people. " + PROOF + "Plain words, short sentences, no em dashes, no flattery. Speak to them as 'you'.\n"
        + UNTRUSTED + "\n\n"
        "THE CALL\n" + wrap("call", json.dumps(dict(call, people=names_only(call.get("people"))), indent=1, ensure_ascii=False)) + "\n\n"
        + ("ABOUT THEM\n" + wrap("you", you) + "\n\n" if you.strip() else "")
        + "THEIR LEARNINGS ACROSS PAST CALLS\n" + wrap("reviews", learnings) + "\n\n"
        + ("PAST CALLS WITH THESE PEOPLE\n" + wrap("reviews", "\n\n---\n\n".join(before)) if before else "No past reviewed call with these people.")
    )
    try:
        run = subprocess.run([CLAUDE, "-p", "--no-session-persistence", "--model", "sonnet", "--output-format", "json",
                              "--tools", "", *CLAUDE_LEAN, "--json-schema", json.dumps(SCHEMA)],
                             input=prompt, capture_output=True, text=True, timeout=240, env=claude_env(), cwd=lean_dir())
        out = json.loads(run.stdout).get("structured_output")
    except (ValueError, subprocess.SubprocessError, OSError, NoToken) as err:
        out, run = None, None
        print(json.dumps({"error": NO_CLAUDE if isinstance(err, FileNotFoundError) else str(err) if isinstance(err, NoToken)
                          else f"Couldn't reach Claude ({type(err).__name__})."}))
        return
    if out:                       # a link stays only if it was in what Claude was given: it has no web, so others are made up
        known = {u.rstrip("/.,;") for u in URL.findall(prompt)}
        for t in out.get("touch_on") or []:
            if isinstance(t, dict):
                u = str(t.get("link") or "").strip()
                t["link"] = u if URL.fullmatch(u) and u.rstrip("/.,;") in known else ""
    if out:                       # one note per question, in step with them
        qs, notes = out.get("questions") or [], out.get("question_notes") or []
        out["question_notes"] = [str(notes[i]) if i < len(notes) and isinstance(notes[i], str) else "" for i in range(len(qs))]
    if not out:
        msg = (run.stdout or run.stderr or "")[-300:] if run else ""
        print(json.dumps({"error": "Claude didn't send ideas back. " + msg.strip()}))
        return
    print(json.dumps(out, ensure_ascii=False))


if __name__ == "__main__":
    main()
