"""Tests for redacting. Fictional names only.  Run: python3 -m unittest -v redacting/test_redacting.py"""
import os
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import redacting as R  # noqa: E402

SCRIPT = os.path.join(HERE, "redacting.py")
MAP = (
    "# comment\n"
    "Alice\tAlice Example\tAli\tPlatform\tDevOps Engineer\n"
    "Amir\tAmir Evans\t\tPlatform\tDevOps Engineer\n"
    "Bob\tRobert Sample\t\tQA\tQA Lead\n"
    "=Mills\tMills Parker\t\tProduct\tProduct Owner\n"
)


def people(text=MAP):
    with tempfile.NamedTemporaryFile("w", suffix=".tsv", delete=False) as f:
        f.write(text)
    try:
        return R.load_people(f.name)
    finally:
        os.unlink(f.name)


class Roles(unittest.TestCase):
    def test_title_plus_initial(self):
        self.assertEqual(["DevOpsEngineer_AE", "DevOpsEngineer_AmE", "QALead_RS", "ProductOwner_MP"],
                         [p.role for p in people()])

    def test_override(self):
        p = people("Cy\tCy Dane\t\tT\tLead\tLeadCy\n")
        self.assertEqual("LeadCy", p[0].role)

    def test_single_word_full_name_is_refused(self):
        with self.assertRaises(R.MapError):
            people("Cy\tCy\t\tT\tLead\\n".replace("\\n", "\n"))

    def test_bad_line(self):
        with self.assertRaises(R.MapError):
            people("Only\ttwo\n")

    def test_alias_shared_by_two_people(self):
        with self.assertRaises(R.MapError):
            R.Redactor(people("Al\tAl Hart\tPat\tT\tA\nBo\tBo Lane\tPat\tT\tB\n"))


class Redaction(unittest.TestCase):
    def setUp(self):
        self.r = R.Redactor(people())

    def test_clean_names_tags_possessives_and_case(self):
        out = self.r.clean("Ask Alice :@agendas:Alice:\nali's view; ALICE EXAMPLE said\n")
        self.assertEqual("Ask DevOpsEngineer_AE :@agendas:DevOpsEngineer_AE:\n"
                         "DevOpsEngineer_AE's view; DevOpsEngineer_AE said\n", out)

    def test_longest_form_wins(self):
        self.assertEqual("DevOpsEngineer_AE", self.r.clean("Alice Example"))

    def test_word_boundaries(self):
        self.assertEqual("Alicent Amirah Bobcat", self.r.clean("Alicent Amirah Bobcat"))

    def test_case_sensitive_alias(self):
        self.assertEqual("ProductOwner_MP and 100 mills", self.r.clean("Mills and 100 mills"))

    def test_idempotent(self):
        once = self.r.clean("Alice and Bob")
        self.assertEqual(once, self.r.clean(once))

    def test_smudge_role_to_name(self):
        self.assertEqual("ask Alice, Bob", self.r.smudge("ask DevOpsEngineer_AE, QALead_RS"))

    def test_hits(self):
        hits = list(self.r.hits("x\nBob here\n"))
        self.assertEqual([(2, "Bob")], [(n, f) for n, f, _ in hits])


class GitIntegration(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.env = dict(os.environ, REDACTING_MAP=os.path.join(self.tmp.name, "names.tsv"),
                        GIT_CONFIG_GLOBAL="/dev/null", GIT_CONFIG_SYSTEM="/dev/null")
        with open(self.env["REDACTING_MAP"], "w") as f:
            f.write(MAP)

    def tearDown(self):
        self.tmp.cleanup()

    def sh(self, *cmd, cwd, ok=True):
        r = subprocess.run(cmd, cwd=cwd, env=self.env, capture_output=True, text=True)
        if ok:
            self.assertEqual(0, r.returncode, r.stderr)
        return r

    def repo(self, name, *flags):
        d = os.path.join(self.tmp.name, name)
        os.makedirs(d)
        self.sh("git", "init", "-q", cwd=d)
        self.sh("git", "config", "user.email", "t@example.com", cwd=d)
        self.sh("git", "config", "user.name", "T", cwd=d)
        self.sh(sys.executable, SCRIPT, "install", *flags, cwd=d)
        return d

    def test_filter_stores_roles_keeps_names_in_working_tree(self):
        d = self.repo("a")
        path = os.path.join(d, "n.org")
        with open(path, "w") as f:
            f.write("* Ask Alice :@agendas:Alice:\n")
        self.sh("git", "add", ".gitattributes", "n.org", cwd=d)
        self.sh("git", "commit", "-q", "-m", "note", cwd=d)
        stored = self.sh("git", "show", "HEAD:n.org", cwd=d).stdout
        self.assertNotIn("Alice", stored)
        self.assertIn("DevOpsEngineer_AE", stored)
        self.assertIn("Alice", open(path).read())

    def test_hooks_only_blocks_commit_and_push(self):
        d = self.repo("b", "--no-filter")
        remote = os.path.join(self.tmp.name, "remote.git")
        self.sh("git", "init", "-q", "--bare", remote, cwd=self.tmp.name)
        self.sh("git", "remote", "add", "origin", remote, cwd=d)
        with open(os.path.join(d, "n.org"), "w") as f:
            f.write("* Ask Bob\n")
        self.sh("git", "add", "n.org", cwd=d)
        blocked = self.sh("git", "commit", "-q", "-m", "note", cwd=d, ok=False)
        self.assertNotEqual(0, blocked.returncode)
        self.assertIn("QALead_RS", blocked.stderr)
        # bypassing pre-commit must still be stopped by pre-push
        self.sh("git", "commit", "-q", "--no-verify", "-m", "note", cwd=d)
        pushed = self.sh("git", "push", "-q", "origin", "HEAD:refs/heads/x", cwd=d, ok=False)
        self.assertNotEqual(0, pushed.returncode)
        self.assertIn("would leak", pushed.stderr)

    def test_commit_message_checked(self):
        d = self.repo("c", "--no-filter")
        with open(os.path.join(d, "n.org"), "w") as f:
            f.write("* fine\n")
        self.sh("git", "add", "n.org", cwd=d)
        r = self.sh("git", "commit", "-q", "-m", "talk to Alice", cwd=d, ok=False)
        self.assertNotEqual(0, r.returncode)

    def test_existing_foreign_hook_is_not_overwritten(self):
        d = os.path.join(self.tmp.name, "d")
        os.makedirs(d)
        self.sh("git", "init", "-q", cwd=d)
        hook = os.path.join(d, ".git", "hooks", "pre-commit")
        with open(hook, "w") as f:
            f.write("#!/bin/sh\nexit 0\n")
        r = self.sh(sys.executable, SCRIPT, "install", cwd=d, ok=False)
        self.assertNotEqual(0, r.returncode)
        self.assertEqual("#!/bin/sh\nexit 0\n", open(hook).read())

    def test_missing_map_blocks_filter(self):
        os.unlink(self.env["REDACTING_MAP"])
        r = self.sh(sys.executable, SCRIPT, "clean", cwd=self.tmp.name, ok=False)
        self.assertEqual(2, r.returncode)


if __name__ == "__main__":
    unittest.main()
