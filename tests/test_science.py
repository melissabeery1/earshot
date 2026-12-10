"""Every Where to grow card names the research it comes from, and its link lands on a real card on The science tab."""
import os
import re
import sys
import unittest

from helpers import CODE, Sandbox
sys.path.insert(0, CODE)
from meeting_review import GROW_SCIENCE, GROW_KEYS, SCHEMA, grow_research   # noqa: E402


class Science(unittest.TestCase):
    def setUp(self):
        self.sb = Sandbox()
        self.sb.call("2026-11-01 1000 Zoom", local_only=False, canary="CANARY-SCI", review=True, title="Weekly sync")

    def tearDown(self):
        self.sb.cleanup()

    def test_claude_must_pick_one_of_the_studies(self):
        fix = SCHEMA["properties"]["fixes"]["items"]
        self.assertIn("research", fix["required"])
        self.assertEqual(fix["properties"]["research"]["enum"], GROW_KEYS)

    def test_older_reviews_get_a_sensible_guess(self):
        self.assertEqual(grow_research({"title": "You talked over them about the lag"}), "overlap")
        self.assertEqual(grow_research({"title": "Asked her opinion, then answered it yourself"}), "wait_time")
        self.assertEqual(grow_research({"title": "Celebrate their win before show-and-tell"}), "good_news")
        self.assertEqual(grow_research({"title": "Record the whole call"}), "none")
        self.assertEqual(grow_research({"title": "Anything", "research": "reflection"}), "reflection")
        self.assertEqual(grow_research({"title": "Anything", "research": "made-up"}), "responding")

    def test_each_card_shows_its_research_and_the_link_lands(self):
        folder = os.path.join(self.sb.meet, "2026-11-01 1000 Zoom")
        for script, *args in (("meeting_review.py", folder, "--page"), ("meeting_history.py",)):
            r = self.sb.run(script, *args)
            self.assertEqual(r.returncode, 0, r.stderr)
        review = open(os.path.join(folder, "review.html")).read()
        calls = open(os.path.join(self.sb.meet, "calls.html")).read()
        self.assertEqual(review.count('class="sci-why'), 3)
        ids = set(re.findall(r'id="(sci-[a-z]+)"', calls))
        for *_, anchor in GROW_SCIENCE.values():
            self.assertIn(anchor, ids)           # every study a card can name has its card on The science tab
        for anchor in re.findall(r'calls\.html#(sci-[a-z]+)', review):
            self.assertIn(anchor, ids)


if __name__ == "__main__":
    unittest.main()
