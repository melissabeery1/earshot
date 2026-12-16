"""Nothing from a call kept on the Mac reaches Claude through a later request: patterns across calls, Get ideas,
or the learnings they read (P0.02). Every call is made up, and carries its own marker words."""
import json
import os
import unittest

from helpers import Sandbox


class Derived(unittest.TestCase):
    def setUp(self):
        sb = self.sb = Sandbox()
        # Two calls marked to send from the start: these may feed later requests.
        sb.call("2026-11-01 1000 Zoom", local_only=False, canary="CANARY-SEND-A", review=True,
                people=["Sam Lee (sample) <sam@example.com>"], title="Weekly sync with Sam")
        sb.call("2026-11-02 1000 Zoom", local_only=False, canary="CANARY-SEND-D", review=True,
                people=["Jo (sample) <jo@example.com>"], title="Planning")
        # Kept on the Mac, but sent once from the menu, so it has a review: never reused.
        sb.call("2026-11-03 1000 Zoom", local_only=True, canary="CANARY-LOCAL-B", review=True, sent_once=True,
                people=["Sam Lee (sample) <sam@example.com>"], title="Private call with Sam")
        # Its choice is missing (an old call): never reused.
        sb.call("2026-11-04 1000 Zoom", local_only=None, canary="CANARY-UNKNOWN-C", review=True,
                people=["Sam Lee (sample) <sam@example.com>"], title="Weekly sync")
        # Marked to send, but with different people and only a title word in common with the next call.
        sb.call("2026-11-05 1000 Zoom", local_only=False, canary="CANARY-TITLE-E", review=True,
                people=["Kim (sample) <kim@example.com>"], title="Weekly sync about budgets")

    def tearDown(self):
        self.sb.cleanup()

    def assert_never_sent(self, *canaries):
        text = self.sb.sent_text()
        for c in canaries:
            self.assertNotIn(c, text)

    def test_patterns_read_only_shareable_calls(self):
        r = self.sb.run("meeting_history.py", "--patterns")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(len(self.sb.requests()), 1)
        text = self.sb.sent_text()
        self.assertIn("CANARY-SEND-A", text)
        self.assertIn("CANARY-SEND-D", text)
        self.assert_never_sent("CANARY-LOCAL-B", "CANARY-UNKNOWN-C")
        with open(os.path.join(self.sb.meet, "patterns.json")) as f:
            cached = json.load(f)
        self.assertNotIn("2026-11-03 1000 Zoom", cached["calls"])
        self.assertNotIn("2026-11-04 1000 Zoom", cached["calls"])

    def test_the_local_page_still_shows_every_call(self):
        self.sb.run("meeting_history.py", "--no-patterns")
        with open(os.path.join(self.sb.meet, "calls.html")) as f:
            page = f.read().replace("\u2011", "-")              # the page keeps hyphenated words together
        self.assertTrue("CANARY-LOCAL-B" in page)                 # on this Mac, all your reviews are yours to see

    def ideas(self, call, *args):
        path = os.path.join(self.sb.root, "call.json")
        with open(path, "w") as f:
            json.dump(call, f)
        return self.sb.run("meeting_ideas.py", path, *args)

    def test_ideas_match_people_not_title_words(self):
        self.sb.run("meeting_history.py", "--patterns")       # builds learnings.md and patterns.json
        before = len(self.sb.requests())
        r = self.ideas({"title": "Weekly sync", "about": "the pilot", "goal": "", "notes": "",
                        "people": ["sam@example.com"]})
        self.assertEqual(r.returncode, 0, r.stderr)
        sent = self.sb.requests()[before]["input"]
        self.assertIn("CANARY-SEND-A", sent)                    # same person, may be shared
        self.assertNotIn("sam@example.com", sent)               # emails never go
        for c in ("CANARY-LOCAL-B", "CANARY-UNKNOWN-C"):        # same person, but not shareable
            self.assertNotIn(c, sent)
        past = sent.split("PAST CALLS WITH THESE PEOPLE")[1] if "PAST CALLS WITH THESE PEOPLE" in sent else ""
        self.assertNotIn("CANARY-TITLE-E", past)                # a shared title word isn't the same people

    def test_ideas_with_no_invite_reads_no_past_call(self):
        self.sb.run("meeting_history.py", "--patterns")
        before = len(self.sb.requests())
        self.ideas({"title": "Weekly sync", "about": "", "goal": "", "notes": "", "people": []})
        self.assertIn("No past reviewed call with these people", self.sb.requests()[before]["input"])

    def test_ideas_read_about_you_for_real_examples(self):
        with open(os.path.join(self.sb.meet, "about-you.md"), "w") as f:
            f.write("Made-up producer. Things I've built: CANARY-TOOL, a made-up app.")
        before = len(self.sb.requests())
        self.ideas({"title": "Anything", "people": []})
        sent = self.sb.requests()[before]["input"]
        self.assertIn("CANARY-TOOL", sent.split("ABOUT THEM")[1])
        self.assertIn("Never a placeholder", sent)

    def test_ideas_keep_only_links_they_were_given(self):
        with open(os.path.join(self.sb.meet, "about-you.md"), "w") as f:
            f.write("Made-up producer. My tool: https://made-up.example/real")
        r = self.ideas({"title": "Anything", "people": []})
        links = [t["link"] for t in json.loads(r.stdout)["touch_on"]]
        self.assertEqual(links, ["https://made-up.example/real", "", ""])

    def test_each_question_gets_its_note(self):
        out = json.loads(self.ideas({"title": "Anything", "people": []}).stdout)
        self.assertEqual(out["question_notes"], ["n1", "", ""])     # one per question; a broken one left blank

    def test_one_time_send_stays_out_of_learnings_sent(self):
        self.sb.run("meeting_history.py", "--patterns")
        before = len(self.sb.requests())
        self.ideas({"title": "Anything", "people": ["nobody@example.com"]})
        self.assert_never_sent("CANARY-LOCAL-B", "CANARY-UNKNOWN-C")
        self.assertGreater(len(self.sb.requests()), before)

    def test_old_patterns_cache_is_not_reused(self):
        # A patterns.json from before this fix, with no list of calls: Get ideas leaves it out.
        with open(os.path.join(self.sb.meet, "patterns.json"), "w") as f:
            json.dump({"key": "old", "patterns": {"headline": "CANARY-OLD-PATTERNS", "keeps_coming_up": [],
                                                  "getting_better": [], "focus_next": "x"}}, f)
        self.sb.set_choice("off")                                # so the history run can't rebuild it
        self.sb.run("meeting_history.py", "--no-patterns")
        self.sb.set_choice("on")
        self.ideas({"title": "Anything", "people": []})
        self.assert_never_sent("CANARY-OLD-PATTERNS")

    def test_a_left_out_call_stays_listed_but_out_of_the_average(self):
        # A webinar you only watched: still on the page with its review, but not the grade, the trend or Claude's patterns.
        folder = self.sb.call("2026-11-06 1000 Zoom", local_only=False, canary="CANARY-WEBINAR-F", review=True,
                              title="A talk I watched")
        with open(os.path.join(folder, "leave-out.json"), "w") as f:
            json.dump({"why": "webinar"}, f)
        r = self.sb.run("meeting_history.py", "--patterns")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assert_never_sent("CANARY-WEBINAR-F")
        with open(os.path.join(self.sb.meet, "calls.html")) as f:
            page = f.read().replace("\u2011", "-")
        self.assertIn("CANARY-WEBINAR-F", page)                   # listed, so you can still open its review
        self.assertIn("Not counted", page)
        self.assertIn("hammerspoon://earshot-grade?call=2026-11-06%201000%20Zoom&amp;count=1", page)
        self.assertIn("1 left out", page)
        with open(os.path.join(self.sb.meet, "Learnings.md")) as f:
            self.assertNotIn("CANARY-WEBINAR-F", f.read())         # not in the trend or the playbook
        with open(os.path.join(folder, "learnings.md")) as f:
            self.assertIn("left out of your average", f.read())
        # A summary of your calls written while the webinar still counted isn't shown once it's left out.
        with open(os.path.join(self.sb.meet, "patterns.json"), "w") as f:
            json.dump({"key": "x", "calls": ["2026-11-01 1000 Zoom", "2026-11-06 1000 Zoom"],
                       "patterns": {"headline": "CANARY-STALE", "keeps_coming_up": [], "getting_better": [],
                                    "focus_next": "CANARY-STALE"}}, f)
        self.sb.run("meeting_history.py", "--no-patterns")
        for name in ("calls.html", "Learnings.md"):
            with open(os.path.join(self.sb.meet, name)) as f:
                self.assertNotIn("CANARY-STALE", f.read())
        # counted again: back in the average
        os.remove(os.path.join(folder, "leave-out.json"))
        self.sb.run("meeting_history.py", "--no-patterns")
        with open(os.path.join(self.sb.meet, "Learnings.md")) as f:
            self.assertIn("CANARY-WEBINAR-F", f.read())


if __name__ == "__main__":
    unittest.main()
