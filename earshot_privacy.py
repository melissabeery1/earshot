"""One privacy rule for everything Earshot might send to Claude. Every script that talks to Claude asks here first,
right before it sends, whatever started it: the end of a call, a menu click, a retry or Get ideas.

The rule fails closed. If anything it needs can't be read, or says something unexpected, nothing is sent.

Three things decide it:
  - Your choice for Earshot as a whole: Claude coaching on or off. Asked once, the first time you record, and
    saved in ~/.config/earshot/choices.json (outside the install folder, so updating Earshot never changes it).
    No choice saved yet counts as off.
  - Your choice for each call: "Keep this call on my Mac", saved as local_only in the call's meeting.json.
    Missing, unreadable or not true/false counts as kept on the Mac.
  - settings.json: call_reviews and follow_ups must be exactly true. Missing, unreadable or anything else is off.

A call you send once from the menu (your own click, after being told what goes) is sent that one time. It's
marked sent_once in meeting.json, and its review is never reused in later requests (patterns across calls, Get
ideas). Only calls you let go to Claude from the start, with coaching on, feed those.

meetings.lua has the same rules in Lua, for the menu. tests/ checks the two agree.
"""
import json
import os
from datetime import datetime

HERE = os.path.dirname(os.path.abspath(__file__))
os.umask(0o077)          # every script imports this first: anything it writes (transcripts, reviews) is yours alone
SETTINGS_FILE = os.path.join(HERE, "settings.json")


def choices_file():
    return os.path.expanduser("~/.config/earshot/choices.json")


def _read_json(path):
    try:
        with open(path) as f:
            data = json.load(f)
    except (OSError, ValueError):
        return None
    return data if isinstance(data, dict) else None


def settings():
    """settings.json as a dict, or {} when it's missing or broken. Callers use on() for anything that sends."""
    return _read_json(SETTINGS_FILE) or {}


def on(key, conf=None):
    """A setting that can send something to Claude counts as on only when it is exactly true."""
    return (settings() if conf is None else conf).get(key) is True


def cloud_choice():
    """"on", "off", or "unset" (never asked, or the file can't be read). Only "on" lets calls go by themselves."""
    c = _read_json(choices_file())
    v = c.get("cloud") if c else None
    return v if v in ("on", "off") else "unset"


def set_cloud_choice(value):
    """Saves your choice, readable only by your account."""
    if value not in ("on", "off"):
        raise ValueError(value)
    path = choices_file()
    os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
    data = _read_json(path) or {}
    data.update(cloud=value, chosen=datetime.now().isoformat(timespec="seconds"))
    fd = os.open(path + ".tmp", os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        json.dump(data, f, indent=1)
    os.replace(path + ".tmp", path)


def meta(folder):
    return _read_json(os.path.join(folder, "meeting.json"))


def call_privacy(folder):
    """What you chose for this call: "local" (Keep this call on my Mac), "send", or "unknown" when meeting.json
    can't be read or has no true/false choice saved."""
    m = meta(folder)
    if m is None or not isinstance(m.get("local_only"), bool):
        return "unknown"
    return "local" if m["local_only"] else "send"


def may_send(folder, feature, override=False):
    """Whether this call may go to Claude now, for a feature ("call_reviews" or "follow_ups").

    By itself: only when coaching is on, the feature is on, and the call was marked to send.
    override=True is your own click in the menu, after meetings.lua told you what goes. It sends this call once,
    whatever the settings say."""
    if override:
        return True
    return cloud_choice() == "on" and on(feature) and call_privacy(folder) == "send"


def may_reuse(folder):
    """Whether this call's review may be part of a later request about other calls (patterns, Get ideas).
    Only a call marked to send, with coaching on. A call sent once by override never is."""
    return cloud_choice() == "on" and call_privacy(folder) == "send"


def mark_sent_once(folder, what):
    """Notes in meeting.json that this call went to Claude once by your click, without changing its choice."""
    path = os.path.join(folder, "meeting.json")
    m = meta(folder)
    if m is None:
        return                       # unreadable: rewriting it could lose your choice, so it's left as it is
    m.setdefault("sent_once", []).append({"what": what, "at": datetime.now().isoformat(timespec="seconds")})
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        json.dump(m, f)
    os.replace(tmp, path)


def why_not(folder, feature):
    """A plain reason a call stayed on the Mac, for the problem notification."""
    if call_privacy(folder) == "local":
        return "This call was marked Keep this call on my Mac, so it wasn't sent to Claude."
    if call_privacy(folder) == "unknown":
        return "This call's privacy choice couldn't be found, so it stayed on your Mac."
    if cloud_choice() != "on":
        return "Claude coaching is off, so this call stayed on your Mac."
    return f"{feature.replace('_', ' ').capitalize()} are off in settings.json, so this call stayed on your Mac."


def follow_ups_mode():
    """"review" (you choose which follow-ups go to Reminders) or "auto" (they all go). settings.json's
    follow_ups_mode wins if it's set to one of those. Otherwise the choice saved with Claude coaching: a Mac that
    already had follow-ups in Reminders keeps "auto", a new one starts on "review". Anything unclear is "review",
    so nothing lands in Reminders without you seeing it."""
    v = settings().get("follow_ups_mode")
    if v in ("review", "auto"):
        return v
    c = _read_json(choices_file()) or {}
    return c.get("follow_ups_mode") if c.get("follow_ups_mode") in ("review", "auto") else "review"


def after_call(folder, side):
    """What runs by itself when a call's transcript is made: (review, follow-ups). The review needs both sides (no
    listening grade from half a conversation), follow-ups need your microphone."""
    return (may_send(folder, "call_reviews") and side == "both",
            may_send(folder, "follow_ups") and side in ("both", "me"))
