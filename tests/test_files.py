"""What Earshot writes for a call is readable only by your account (P1.02)."""
import os
import stat
import subprocess
import unittest

from helpers import PY, Sandbox


class OwnerOnly(unittest.TestCase):
    def setUp(self):
        self.sb = Sandbox()

    def tearDown(self):
        self.sb.cleanup()

    def assertPrivate(self, path):
        mode = stat.S_IMODE(os.stat(path).st_mode)
        self.assertEqual(mode & 0o077, 0, f"{os.path.basename(path)} is {oct(mode)}")

    def test_review_and_followups_files(self):
        f = self.sb.call("2026-12-01 1000 Zoom", local_only=False)
        os.chmod(f, 0o700)
        self.assertEqual(self.sb.run("meeting_review.py", f).returncode, 0)
        self.sb.run("meeting_followups.py", f)
        made = [n for n in os.listdir(f) if n.startswith(("review", "learnings", "followups"))]
        self.assertTrue(any(n.startswith("review") for n in made), made)
        for n in made:
            self.assertPrivate(os.path.join(f, n))

    def test_coaching_choice(self):
        os.remove(os.path.join(self.sb.home, ".config", "earshot", "choices.json"))
        code = "import earshot_privacy as p; p.set_cloud_choice('on')"
        r = subprocess.run([PY, "-c", code], cwd=self.sb.install, env=self.sb.env(), capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertPrivate(os.path.join(self.sb.home, ".config", "earshot", "choices.json"))

if __name__ == "__main__":
    unittest.main()
