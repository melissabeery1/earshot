"""Every What worked, Where to grow, Follow-ups and How you came across card names the research it comes from, and its link lands on a real card on The science tab."""
import os
import re
import sys
import unittest

from helpers import CODE, Sandbox
sys.path.insert(0, CODE)
from meeting_review import GROW_SCIENCE, GROW_KEYS, ASK_KEYS, CAME_KEYS, SCHEMA, grow_research, ask_research, came_research   # noqa: E402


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
        win = SCHEMA["properties"]["wins"]["items"]
        self.assertIn("research", win["required"])
        self.assertNotIn("none", win["properties"]["research"]["enum"])   # a win always has its research
        ask = SCHEMA["properties"]["missed_follow_ups"]["items"]
        self.assertIn("research", ask["required"])
        self.assertEqual(ask["properties"]["research"]["enum"], ASK_KEYS)
        came = SCHEMA["properties"]["came_across"]["items"]
        self.assertIn("research", came["required"])
        self.assertEqual(came["properties"]["research"]["enum"], CAME_KEYS)

    def test_older_came_across_cards_get_a_sensible_guess(self):
        def guess(title, note=""):
            return came_research({"title": title, "note": note})
        self.assertEqual(guess("Apologizing for your expertise", "You called yourself nerdy four times."), "powerless")
        self.assertEqual(guess("Your pitch is vivid and concrete"), "concrete")
        self.assertEqual(guess("Generous with practical help", "a concrete offer"), "warmth")
        self.assertEqual(guess("Honest about almost failing"), "disclosure")
        self.assertEqual(guess("Off-the-books idea on the record", "Leave the payment setup until later."), "warmth")
        self.assertEqual(guess("Her voice is missing from the recording"), "none")

    def test_older_follow_ups_get_a_sensible_guess(self):
        self.assertEqual(ask_research({"they_said": "We just went live.", "ask": "How did launch day go?"}), "follow_up")
        self.assertEqual(ask_research({"they_said": "I wonder if you're on my phone", "ask": "Can you see me?"}), "follow_up")
        self.assertEqual(ask_research({"they_said": "We booked two new clients!", "ask": "Who are they?"}), "good_news")
        self.assertEqual(ask_research({"they_said": "maybe I need to step away", "ask": "What would that look like?"}), "sensing")
        self.assertEqual(ask_research({"they_said": "do you think you're a", "ask": "Sorry, finish that."}), "overlap")
        self.assertEqual(ask_research({"they_said": "(nothing from Sian was transcribed)", "ask": "How are you?"}), "none")

    def test_older_reviews_get_a_sensible_guess(self):
        self.assertEqual(grow_research({"title": "You talked over them about the lag"}), "overlap")
        self.assertEqual(grow_research({"title": "Asked her opinion, then answered it yourself"}), "wait_time")
        self.assertEqual(grow_research({"title": "Celebrate their win before show-and-tell"}), "good_news")
        self.assertEqual(grow_research({"title": "Record the whole call"}), "none")
        self.assertEqual(grow_research({"title": "Anything", "research": "reflection"}), "reflection")
        self.assertEqual(grow_research({"title": "Anything", "research": "made-up"}), "responding")
        self.assertEqual(grow_research({"title": "Named the feeling", "why_it_worked": "A short reflection of meaning."}), "reflection")
        self.assertEqual(grow_research({"title": "You matched their excitement", "why_it_worked": "You met their energy."}), "good_news")
        self.assertEqual(grow_research({"title": "Stayed to the end", "why_it_worked": "You kept all 2 hours 44 minutes."}), "responding")
        self.assertEqual(grow_research({"title": "A follow-up", "why_it_worked": "The kind Huang et al. (2017) tie to liking."}), "follow_up")

    def test_each_card_shows_its_research_and_the_link_lands(self):
        folder = os.path.join(self.sb.meet, "2026-11-01 1000 Zoom")
        for script, *args in (("meeting_review.py", folder, "--page"), ("meeting_history.py",)):
            r = self.sb.run(script, *args)
            self.assertEqual(r.returncode, 0, r.stderr)
        review = open(os.path.join(folder, "review.html")).read()
        calls = open(os.path.join(self.sb.meet, "calls.html")).read()
        self.assertEqual(review.count('class="sci-why'), 14)       # 3 wins, 3 fixes, 4 follow-ups, 3 came-across, best reflection
        ids = set(re.findall(r'id="(sci-[a-z]+)"', calls))
        for *_, anchor in GROW_SCIENCE.values():
            self.assertIn(anchor, ids)           # every study a card can name has its card on The science tab
        for anchor in re.findall(r'calls\.html#(sci-[a-z]+)', review):
            self.assertIn(anchor, ids)


if __name__ == "__main__":
    unittest.main()
