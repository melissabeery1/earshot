"""A throwaway Earshot for each test: its own install folder (a copy of the scripts), its own home folder (with a
fake `claude` and a made-up sign-in), its own meetings folder, and a fake Reminders. Nothing touches your real
Earshot, your calls, your Claude sign-in or Reminders, and nothing is sent anywhere.

Every call here is made up. Each carries marker words (CANARY-...) so a test can see exactly where its text went.
"""
import glob
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FAKES = os.path.join(REPO, "tests", "fakes")
CODE = os.environ.get("EARSHOT_CODE", REPO)      # another copy of Earshot to check, such as an older version
PY = sys.executable


class Sandbox:
    def __init__(self, choice="on", settings=None, token=True, follow_ups_mode=None):
        self.root = tempfile.mkdtemp(prefix="earshot-test-")
        self.install = os.path.join(self.root, "install")
        self.home = os.path.join(self.root, "home")
        self.meet = os.path.join(self.root, "meetings")
        os.makedirs(self.install)
        os.makedirs(self.meet)
        for f in glob.glob(os.path.join(CODE, "*.py")):
            shutil.copy(f, self.install)
        shutil.copytree(os.path.join(CODE, "fonts"), os.path.join(self.install, "fonts"))
        with open(os.path.join(CODE, "settings.json")) as f:
            conf = json.load(f)
        conf["meetings_folder"] = self.meet
        conf.update(settings or {})
        self.write_settings(conf)
        bin_dir = os.path.join(self.home, ".local", "bin")
        os.makedirs(bin_dir)
        shutil.copy(os.path.join(FAKES, "claude"), bin_dir)
        os.makedirs(os.path.join(self.home, ".config", "call-review"))
        if token:
            with open(os.path.join(self.home, ".config", "call-review", "claude-token"), "w") as f:
                f.write("made-up-token-for-tests\n")
        if choice is not None:
            self.set_choice(choice, follow_ups_mode)
        self.claude_log = os.path.join(self.root, "claude.log")
        self.reminders = os.path.join(self.root, "reminders.json")

    # --- setup
    def write_settings(self, conf, raw=None):
        with open(os.path.join(self.install, "settings.json"), "w") as f:
            f.write(raw if raw is not None else json.dumps(conf))

    def set_choice(self, cloud, follow_ups_mode=None, raw=None):
        d = os.path.join(self.home, ".config", "earshot")
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, "choices.json"), "w") as f:
            if raw is not None:
                f.write(raw)
            else:
                c = {"cloud": cloud}
                if follow_ups_mode:
                    c["follow_ups_mode"] = follow_ups_mode
                json.dump(c, f)

    def call(self, name, local_only=False, canary="CANARY-X", people=None, title="A made-up call",
             review=False, meta_raw=None, sent_once=False, side="both", transcript=None):
        """A made-up call folder. local_only: True, False, or None to leave the choice out."""
        folder = os.path.join(self.meet, name)
        os.makedirs(folder)
        meta = {"started": time.mktime(time.strptime(name[:15], "%Y-%m-%d %H%M")), "app": "Zoom",
                "goal": f"goal {canary}", "notes": f"notes {canary}", "event": title, "people": people or []}
        if local_only is not None:
            meta["local_only"] = local_only
        if sent_once:
            meta["sent_once"] = [{"what": "review", "at": "2026-12-01T10:00:00"}]
        with open(os.path.join(folder, "meeting.json"), "w") as f:
            f.write(meta_raw if meta_raw is not None else json.dumps(meta))
        text = transcript or (f"# {title}\n\n**Them** (0:03): Can you send me the plan? {canary}\n\n"
                              f"**Me** (0:12): Sure, I'll send you the plan by Friday. {canary}\n\n"
                              "**Them** (0:20): Great, thanks.\n")
        with open(os.path.join(folder, "transcript.md"), "w") as f:
            f.write(text)
        cap = {"me": {"seconds": 60, "sound": side in ("both", "me")}, "them": {"seconds": 60, "sound": side in ("both", "them")}}
        with open(os.path.join(folder, "capture.json"), "w") as f:
            json.dump(cap, f)
        if review:
            with open(os.path.join(folder, "review.json"), "w") as f:
                json.dump(made_up_review(canary), f)
        return folder

    def fake(self, **opts):
        """How the fake claude answers: sleep (seconds), followups ({"items": [...]}), due (YYYY-MM-DD)."""
        with open(os.path.join(self.root, "fake.json"), "w") as f:
            json.dump(opts, f)

    # --- running
    def env(self, **extra):
        e = {"HOME": self.home, "PATH": FAKES + ":/usr/bin:/bin", "TMPDIR": self.root + "/",
             "FAKE_CLAUDE_LOG": self.claude_log, "FAKE_REMINDERS": self.reminders,
             "SECRET_TEST_VAR": "should-never-reach-claude", "ANTHROPIC_API_KEY": "made-up-should-never-reach-claude",
             "PYTHONDONTWRITEBYTECODE": "1"}
        e.update({k: str(v) for k, v in extra.items()})
        return e

    def run(self, script, *args, timeout=60, **extra):
        return subprocess.run([PY, os.path.join(self.install, script), *args], capture_output=True, text=True,
                              env=self.env(**extra), timeout=timeout, cwd=self.root)

    def start(self, script, *args, **extra):
        return subprocess.Popen([PY, os.path.join(self.install, script), *args], stdout=subprocess.PIPE,
                                stderr=subprocess.PIPE, text=True, env=self.env(**extra), cwd=self.root)

    # --- reading back
    def requests(self):
        try:
            with open(self.claude_log) as f:
                return [json.loads(line) for line in f]
        except OSError:
            return []

    def sent_text(self):
        return "\n".join(r["input"] + " " + " ".join(r["args"]) for r in self.requests())

    def reminders_added(self):
        try:
            with open(self.reminders) as f:
                return json.load(f)
        except (OSError, ValueError):
            return []

    def cleanup(self):
        shutil.rmtree(self.root, ignore_errors=True)


def made_up_review(canary):
    m = {"time": "0:12", "they_said": f"Can you send me the plan {canary}", "you_said": f"I'll send you the plan {canary}"}
    return {"call_title": f"Call {canary}", "call_type": "Catch-up",
            "goal_check": {"goal": f"goal {canary}", "result": "Partly", "why": canary},
            "verdict": f"verdict {canary}",
            "one_thing": {"habit": f"habit {canary}", "why": canary, "practice_line": f"line {canary}"},
            "listening_scale": [{"part": p, "score": 5, "why": canary, "moment": m}
                                for p in ("Sensing", "Processing", "Responding")],
            "wins": [{"title": f"win {canary}", "moment": m, "why_it_worked": canary}] * 3,
            "fixes": [{"title": f"fix {canary}", "moment": m, "what_happened": canary, "try_this": f"try {canary}"}] * 3,
            "missed_follow_ups": [{"time": "0:12", "they_said": canary, "ask": canary}] * 4,
            "reflections": {"count": 1, "questions": 2, "best": {"time": "0:12", "quote": canary, "note": canary}},
            "came_across": [{"kind": "Strength", "title": f"came {canary}", "time": "0:12", "quote": canary, "note": canary}] * 3,
            "tighter_version": {"topic": canary, "time": "0:12", "took": "1 minute", "say_this": canary},
            "next_call": [f"next {canary}"] * 3}
