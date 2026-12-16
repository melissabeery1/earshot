"""Looking someone up before a call (meeting_person.py, 15 Dec 2026): two Claude runs, and only the first can search
the web. Nothing about you (About you, your goal, your notes) goes to that one, and no email address goes to either."""
import json
import os
import unittest

from helpers import Sandbox


class Person(unittest.TestCase):
    def setUp(self):
        self.sb = Sandbox()
        with open(os.path.join(self.sb.meet, "about-you.md"), "w") as f:
            f.write("ABOUT-YOU-CANARY: producer, Made Up Studio 2010-2014 (made up)")
        self.job = os.path.join(self.sb.root, "person.json")
        self.write({"name": "Sam Sample <sam@example.com>", "linkedin": "https://www.linkedin.com/in/sam-sample-made-up",
                    "hint": "Made Up Studio"})

    def tearDown(self):
        self.sb.cleanup()

    def write(self, person):
        with open(self.job, "w") as f:
            json.dump({"person": person, "call": {"title": "Sample intro (made up)", "when": "Tue",
                                                  "goal": "GOAL-CANARY", "about": "ABOUT-CANARY", "notes": "NOTES-CANARY"}}, f)

    def test_two_runs_and_only_the_first_searches(self):
        r = self.sb.run("meeting_person.py", self.job)
        out = json.loads(r.stdout)
        self.assertEqual(out["brief"]["summary"], "Sam is made up.")
        self.assertEqual(len(out["brief"]["glance"]["ask"]), 3)
        self.assertEqual([s["url"] for s in out["found"]["sources"]], ["https://example.com/sam"], "only web links kept")
        web, brief = self.sb.requests()
        tools = lambda req: req["args"][req["args"].index("--tools") + 1]
        self.assertEqual(tools(web), "WebSearch,WebFetch")
        self.assertEqual(tools(brief), "", "the brief run has no tools at all")
        self.assertIn("Sam Sample", web["input"])
        self.assertIn("linkedin.com/in/sam-sample-made-up", web["input"])
        for canary in ("ABOUT-YOU-CANARY", "GOAL-CANARY", "ABOUT-CANARY", "NOTES-CANARY"):
            self.assertNotIn(canary, web["input"], canary + " must not reach the run with web search")
        for canary in ("ABOUT-YOU-CANARY", "GOAL-CANARY", "NOTES-CANARY"):
            self.assertIn(canary, brief["input"])
        self.assertNotIn("sam@example.com", self.sb.sent_text(), "no email address goes to Claude")

    def test_a_link_that_isnt_linkedin_isnt_sent(self):
        self.write({"name": "Sam Sample", "linkedin": "https://evil.example.com/x", "hint": ""})
        self.sb.run("meeting_person.py", self.job)
        self.assertNotIn("evil.example.com", self.sb.requests()[0]["input"])

    def test_nothing_to_look_for(self):
        self.write({"name": "", "linkedin": "", "hint": "someone"})
        out = json.loads(self.sb.run("meeting_person.py", self.job).stdout)
        self.assertIn("name", out["error"])
        self.assertEqual(self.sb.requests(), [])

    def test_coaching_off(self):
        self.sb.set_choice("off")
        out = json.loads(self.sb.run("meeting_person.py", self.job).stdout)
        self.assertIn("coaching is off", out["error"])
        self.assertEqual(self.sb.requests(), [])
        self.sb.run("meeting_person.py", self.job, "--send")      # your click, after the window asked
        self.assertEqual(len(self.sb.requests()), 2)


if __name__ == "__main__":
    unittest.main()


class Links(unittest.TestCase):
    """A link in the brief stays only if the search found it, or it was in About you or the call."""
    def test_made_up_links_are_dropped(self):
        import importlib.util
        from helpers import CODE
        spec = importlib.util.spec_from_file_location("mp", os.path.join(CODE, "meeting_person.py"))
        mp = importlib.util.module_from_spec(spec); spec.loader.exec_module(mp)
        found = {"sources": [{"title": "Fest", "url": "https://made-up-fest.example/about"}], "career": [{"org": "A", "url": "nope"}]}
        brief = {"in_common": [{"what": "a", "use_it": "b", "link": "https://made-up-fest.example/about"},
                               {"what": "c", "use_it": "d", "link": "https://invented.example/"}],
                 "may_both_know": [{"who": "w", "why": "y", "link": "https://my-made-up-tool.example"}]}
        mp.keep_links(found, brief, "My tool: https://my-made-up-tool.example", {})
        self.assertEqual([x["link"] for x in brief["in_common"]], ["https://made-up-fest.example/about", ""])
        self.assertEqual(brief["may_both_know"][0]["link"], "https://my-made-up-tool.example")
        self.assertEqual(found["career"][0]["url"], "")


class Photo(unittest.TestCase):
    """The photo download only reaches public https pages, never this Mac, the home network or LinkedIn."""
    def test_only_public_https(self):
        import importlib.util
        import sys
        from helpers import CODE
        sys.path.insert(0, CODE)
        spec = importlib.util.spec_from_file_location("meeting_person", os.path.join(CODE, "meeting_person.py"))
        mp = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mp)
        for url in ["http://example.com/a.jpg", "https://localhost/a.jpg", "https://127.0.0.1/a.jpg",
                    "https://192.168.1.5/a.jpg", "https://media.licdn.com/a.jpg", "https://www.linkedin.com/in/x", "", "file:///etc/hosts"]:
            self.assertFalse(mp._public(url), url)
            self.assertIsNone(mp.fetch_photo(url, ""), url)

