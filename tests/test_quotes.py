"""The review page never shows a quote as said unless it's in the transcript (P2.04)."""
import json
import os
import unittest

from helpers import Sandbox, made_up_review


class Quotes(unittest.TestCase):
    def setUp(self):
        self.sb = Sandbox()

    def tearDown(self):
        self.sb.cleanup()

    def test_page_marks_quotes_not_in_the_transcript(self):
        f = self.sb.call("2026-12-01 1000 Zoom", local_only=False, canary="CANARY-Q")
        r = made_up_review("CANARY-Q")
        r["wins"][0] = dict(r["wins"][0], moment={"time": "0:12", "they_said": "Can you send me the plan?",
                                                  "you_said": "Sure, I'll send you the plan... by Friday"})
        r["fixes"][0] = dict(r["fixes"][0], moment={"time": "0:20", "they_said": "Great, thanks",
                                                    "you_said": "Words nobody said on this call"})
        with open(os.path.join(f, "review.json"), "w") as fh:
            json.dump(r, fh)
        res = self.sb.run("meeting_review.py", f, "--page")
        self.assertEqual(res.returncode, 0, res.stderr)
        with open(os.path.join(f, "review.html")) as fh:
            page = fh.read()
        self.assertIn("Not found word for word in the transcript", page)
        flagged = page.split("Not found word for word")
        self.assertTrue(any("nobody said" in part[-400:].replace("&nbsp;", " ") for part in flagged[:-1]))
        self.assertEqual(self.sb.requests(), [])                # remaking the page sends nothing


    def test_said_allows_punctuation_case_and_trims(self):
        import importlib
        import sys
        sys.path.insert(0, self.sb.install)
        try:
            mr = importlib.import_module("meeting_review")
        finally:
            sys.path.remove(self.sb.install)
        mr.CLIPS["text"] = mr.flat("**Me** (0:12): Sure, I'll send you the plan by Friday. **Them** (0:20): Great!")
        self.assertTrue(mr.said("i'll send you the PLAN by friday"))
        self.assertTrue(mr.said("Sure... by Friday"))
        self.assertFalse(mr.said("I'll send you the budget by Friday"))
        self.assertFalse(mr.said("Sure... by Monday"))


if __name__ == "__main__":
    unittest.main()
