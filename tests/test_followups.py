"""Follow-ups: chosen before they go to Reminders, checked against the call, and never added twice (P2.01, P2.02).
Reminders is a fake: a JSON file in the test folder."""
import json
import os
import time
import unittest

from helpers import Sandbox

CALL = "2026-12-01 1000 Zoom"          # a Tuesday


def saved(folder):
    with open(os.path.join(folder, "followups.json")) as f:
        return json.load(f)["items"]


class ReviewMode(unittest.TestCase):
    def setUp(self):
        self.sb = Sandbox(follow_ups_mode="review")
        self.f = self.sb.call(CALL, local_only=False)

    def tearDown(self):
        self.sb.cleanup()

    def test_nothing_goes_to_reminders_until_chosen(self):
        r = self.sb.run("meeting_followups.py", self.f)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.sb.reminders_added(), [])
        self.assertTrue(os.path.exists(os.path.join(self.f, "followups-new")))
        items = saved(self.f)
        self.assertEqual(len(items), 2)
        self.assertTrue(items[0]["found"])                     # its words are in the transcript
        self.assertFalse(items[1]["found"])                    # made-up words: flagged, not shown as said
        r = self.sb.run("meeting_followups.py", self.f, "--approve", items[0]["id"])
        self.assertEqual(r.returncode, 0, r.stderr)
        added = self.sb.reminders_added()
        self.assertEqual([x["title"] for x in added], ["Send the plan to Sam"])
        self.assertIn("[earshot:" + items[0]["id"] + "]", added[0]["body"])
        self.assertTrue(saved(self.f)[1]["declined"])
        self.sb.run("meeting_followups.py", self.f)              # a later retry adds nothing more
        self.assertEqual(len(self.sb.reminders_added()), 1)
        self.assertEqual(len(self.sb.requests()), 1)            # and doesn't ask Claude again

    def test_followups_md_shows_the_words(self):
        self.sb.run("meeting_followups.py", self.f)
        with open(os.path.join(self.f, "followups.md")) as f:
            md = f.read()
        self.assertIn("I'll send you the plan by Friday", md)
        self.assertIn("not found in the call", md)


class DueDates(unittest.TestCase):
    def tearDown(self):
        self.sb.cleanup()

    def due(self, due, quote="I'll send you the plan by Friday"):
        self.sb = Sandbox(follow_ups_mode="review")
        f = self.sb.call(CALL, local_only=False)
        self.sb.fake(followups={"items": [{"title": "Send the plan", "why": "w", "quote": quote, "time": "0:12",
                                           "due": due}]})
        self.sb.run("meeting_followups.py", f)
        return saved(f)[0]["due"]

    def test_a_named_day_is_kept(self):
        self.assertEqual(self.due("2026-12-04"), "2026-12-04")

    def test_a_date_before_the_call_is_dropped(self):
        self.assertEqual(self.due("2026-11-20"), "")

    def test_no_day_said_means_no_date(self):
        self.assertEqual(self.due("2026-12-04", quote="Sure, I'll send you the plan"), "")


class NeverTwice(unittest.TestCase):
    def setUp(self):
        self.sb = Sandbox(follow_ups_mode="auto")
        self.f = self.sb.call(CALL, local_only=False)

    def tearDown(self):
        self.sb.cleanup()

    def test_auto_mode_adds_each_once(self):
        self.sb.run("meeting_followups.py", self.f)
        self.sb.run("meeting_followups.py", self.f)
        self.assertEqual(len(self.sb.reminders_added()), 2)

    def test_timeout_after_reminders_saved_it(self):
        self.sb.run("meeting_followups.py", self.f, FAKE_OSA_MODE="added_then_fail")
        self.assertEqual(len(self.sb.reminders_added()), 2)
        self.assertFalse(saved(self.f)[0]["in_reminders"])      # looked like a failure
        self.sb.run("meeting_followups.py", self.f)               # the retry finds them already there
        self.assertEqual(len(self.sb.reminders_added()), 2)
        self.assertTrue(all(x["in_reminders"] for x in saved(self.f)))

    def test_crash_between_adding_and_saving(self):
        r = self.sb.run("meeting_followups.py", self.f, FAKE_OSA_MODE="added_then_die")
        self.assertLess(r.returncode, 0)                          # killed mid-run
        self.assertEqual(len(self.sb.reminders_added()), 1)
        self.assertTrue(saved(self.f)[0].get("pending"))
        self.sb.run("meeting_followups.py", self.f)
        self.assertEqual(len(self.sb.reminders_added()), 2)       # the first isn't added again

    def test_reminders_refuses_then_works(self):
        self.sb.run("meeting_followups.py", self.f, FAKE_OSA_MODE="fail")
        self.assertEqual(self.sb.reminders_added(), [])
        self.sb.run("meeting_followups.py", self.f)
        self.assertEqual(len(self.sb.reminders_added()), 2)

    def test_two_runs_at_once(self):
        self.sb.fake(sleep=1.5)
        a = self.sb.start("meeting_followups.py", self.f)
        time.sleep(0.4)
        b = self.sb.start("meeting_followups.py", self.f, "--again")
        out_b = b.communicate(timeout=60)
        a.communicate(timeout=60)
        self.assertIn("already running", out_b[0])
        self.assertEqual(len(self.sb.requests()), 1)
        self.assertEqual(len(self.sb.reminders_added()), 2)

    def test_reading_again_skips_reworded_ones(self):
        self.sb.run("meeting_followups.py", self.f)
        self.sb.fake(followups={"items": [{"title": "Email Sam the plan", "why": "w",
                                           "quote": "I'll send you the plan by Friday", "time": "0:12", "due": ""}]})
        self.sb.run("meeting_followups.py", self.f, "--again")
        self.assertEqual(len(self.sb.reminders_added()), 2)

    def test_older_followups_json_still_retries_once(self):
        with open(os.path.join(self.f, "followups.json"), "w") as f:
            json.dump({"list": "Earshot", "items": [{"title": "Old one", "why": "w", "due": "", "in_reminders": False},
                                                    {"title": "Done one", "why": "w", "due": "", "in_reminders": True}]}, f)
        self.sb.run("meeting_followups.py", self.f)
        self.sb.run("meeting_followups.py", self.f)
        self.assertEqual([x["title"] for x in self.sb.reminders_added()], ["Old one"])
        self.assertEqual(self.sb.requests(), [])


if __name__ == "__main__":
    unittest.main()
