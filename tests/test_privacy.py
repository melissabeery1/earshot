"""The privacy rule fails closed, and every way into Claude applies it (P0.01, P0.03)."""
import importlib
import json
import os
import sys
import unittest

from helpers import Sandbox


def rule(sb):
    """earshot_privacy, loaded from this sandbox's install folder with its home folder."""
    os.environ["HOME"] = sb.home
    sys.path.insert(0, sb.install)
    try:
        sys.modules.pop("earshot_privacy", None)
        return importlib.import_module("earshot_privacy")
    finally:
        sys.path.remove(sb.install)


class Matrix(unittest.TestCase):
    """Only one combination sends by itself: coaching on, the feature exactly true, the call marked to send."""

    def setUp(self):
        self.home = os.environ.get("HOME")
        self.sb = Sandbox()

    def tearDown(self):
        os.environ["HOME"] = self.home
        self.sb.cleanup()

    def test_every_combination(self):
        sb = self.sb
        metas = {"send": json.dumps({"local_only": False}), "local": json.dumps({"local_only": True}),
                 "missing": json.dumps({}), "string": json.dumps({"local_only": "false"}),
                 "number": json.dumps({"local_only": 0}), "broken": "{not json", "list": "[]"}
        choices = {"on": '{"cloud": "on"}', "off": '{"cloud": "off"}', "unset": None, "broken": "{nope",
                   "odd": '{"cloud": "yes"}'}
        settings = {"true": '{"call_reviews": true}', "missing": "{}", "string": '{"call_reviews": "true"}',
                    "broken": "{{", "one": '{"call_reviews": 1}'}
        checked = 0
        for mk, mraw in metas.items():
            folder = os.path.join(sb.meet, "2026-12-01 1000 " + mk)
            os.makedirs(folder)
            with open(os.path.join(folder, "meeting.json"), "w") as f:
                f.write(mraw)
            for ck, craw in choices.items():
                path = os.path.join(sb.home, ".config", "earshot", "choices.json")
                if craw is None:
                    if os.path.exists(path):
                        os.remove(path)
                else:
                    sb.set_choice(None, raw=craw)
                for sk, sraw in settings.items():
                    sb.write_settings(None, raw=sraw)
                    p = rule(sb)
                    want = (mk, ck, sk) == ("send", "on", "true")
                    self.assertEqual(p.may_send(folder, "call_reviews"), want, (mk, ck, sk))
                    self.assertEqual(p.may_reuse(folder), mk == "send" and ck == "on", (mk, ck, sk))
                    self.assertTrue(p.may_send(folder, "call_reviews", override=True))   # your own click
                    checked += 1
        self.assertEqual(checked, len(metas) * len(choices) * len(settings))

    def test_after_call_needs_both_sides_for_a_review(self):
        sb = self.sb
        folder = sb.call("2026-12-01 1000 Zoom", local_only=False)
        p = rule(sb)
        self.assertEqual(p.after_call(folder, "both"), (True, True))
        self.assertEqual(p.after_call(folder, "me"), (False, True))
        self.assertEqual(p.after_call(folder, "them"), (False, False))
        sb.set_choice("off")
        self.assertEqual(rule(sb).after_call(folder, "both"), (False, False))


class EntryPoints(unittest.TestCase):
    """Each script that talks to Claude refuses a call it may not send, and sends nothing."""

    def setUp(self):
        self.sb = Sandbox()

    def tearDown(self):
        self.sb.cleanup()

    def test_review_local_call(self):
        f = self.sb.call("2026-12-01 1000 Zoom", local_only=True)
        r = self.sb.run("meeting_review.py", f, "--notify")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("Keep this call on my Mac", r.stderr + open(os.path.join(f, "review-problem.txt")).read())
        self.assertEqual(self.sb.requests(), [])

    def test_review_unknown_choice(self):
        f = self.sb.call("2026-12-01 1000 Zoom", local_only=None)
        self.sb.run("meeting_review.py", f)
        self.assertEqual(self.sb.requests(), [])

    def test_review_broken_meeting_json(self):
        f = self.sb.call("2026-12-01 1000 Zoom", meta_raw="{broken")
        self.sb.run("meeting_review.py", f)
        self.assertEqual(self.sb.requests(), [])

    def test_review_coaching_never_chosen(self):
        self.sb.set_choice(None, raw="")
        f = self.sb.call("2026-12-01 1000 Zoom", local_only=False)
        self.sb.run("meeting_review.py", f)
        self.assertEqual(self.sb.requests(), [])

    def test_review_settings_broken(self):
        self.sb.write_settings(None, raw="{{{")
        f = self.sb.call("2026-12-01 1000 Zoom", local_only=False)
        self.sb.run("meeting_review.py", f)
        self.assertEqual(self.sb.requests(), [])

    def test_review_one_side(self):
        f = self.sb.call("2026-12-01 1000 Zoom", local_only=False, side="me")
        self.sb.run("meeting_review.py", f, "--send")
        self.assertEqual(self.sb.requests(), [])

    def test_review_allowed_call_goes(self):
        f = self.sb.call("2026-12-01 1000 Zoom", local_only=False, canary="CANARY-OK")
        r = self.sb.run("meeting_review.py", f)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("CANARY-OK", self.sb.requests()[0]["input"])

    def test_one_time_send_is_noted_and_choice_kept(self):
        f = self.sb.call("2026-12-01 1000 Zoom", local_only=True, canary="CANARY-ONCE")
        r = self.sb.run("meeting_review.py", f, "--send")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("CANARY-ONCE", self.sb.requests()[0]["input"])
        meta = json.load(open(os.path.join(f, "meeting.json")))
        self.assertIs(meta["local_only"], True)
        self.assertEqual(meta["sent_once"][0]["what"], "review")

    def test_followups_local_call(self):
        f = self.sb.call("2026-12-01 1000 Zoom", local_only=True)
        r = self.sb.run("meeting_followups.py", f)
        self.assertNotEqual(r.returncode, 0)
        self.assertEqual(self.sb.requests(), [])
        self.assertEqual(self.sb.reminders_added(), [])

    def test_followups_off_in_settings(self):
        self.sb.write_settings(None, raw='{"follow_ups": false}')
        f = self.sb.call("2026-12-01 1000 Zoom", local_only=False)
        self.sb.run("meeting_followups.py", f)
        self.assertEqual(self.sb.requests(), [])

    def test_ideas_with_coaching_off(self):
        self.sb.set_choice("off")
        call = os.path.join(self.sb.root, "call.json")
        with open(call, "w") as f:
            json.dump({"title": "x", "people": []}, f)
        r = self.sb.run("meeting_ideas.py", call)
        self.assertIn("coaching is off", r.stdout)
        self.assertEqual(self.sb.requests(), [])
        self.sb.run("meeting_ideas.py", call, "--send")          # your click, after the panel asked
        self.assertEqual(len(self.sb.requests()), 1)

    def test_patterns_with_coaching_off(self):
        self.sb.set_choice("off")
        for i in range(3):
            self.sb.call(f"2026-12-0{i + 1} 1000 Zoom", local_only=False, review=True)
        self.sb.run("meeting_history.py", "--patterns")
        self.assertEqual(self.sb.requests(), [])


if __name__ == "__main__":
    unittest.main()
