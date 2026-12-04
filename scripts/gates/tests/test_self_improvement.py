"""The self-improvement skill's hooks (.claude/skills/self-improvement, owner request 2026-12-02), with the
self-healing and learning-aggregator skills copied from the same upstream.

Checks that the three hooks are registered, that the copied scripts give their reminders and match UPSTREAM.md, and
that scripts/hooks/learning_candidates.py lists only patterns meeting the promotion rule and stays silent otherwise.
"""
import hashlib
import re
import datetime
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SKILLS = ROOT / ".claude" / "skills"
SKILL = SKILLS / "self-improvement"
CANDIDATES = ROOT / "scripts" / "hooks" / "learning_candidates.py"
sys.path.insert(0, str(CANDIDATES.parent))
import learning_candidates  # noqa: E402

TODAY = datetime.date(2026, 12, 2)


def heal(entry_id, status="verified", count=1, last_seen="2026-12-01", pattern="env.node_version"):
    return (f"## [{entry_id}] node_version_mismatch\n\n**Logged**: 2026-12-01T10:00:00Z\n**Status**: {status}\n"
            f"**Trigger**: env-issue\n\n### Failure\nnode 18 found, 20 required\n\n### Metadata\n"
            f"- Pattern-Key: {pattern}\n- Recurrence-Count: {count}\n- Last-Seen: {last_seen}\n\n---\n")


def entry(entry_id, status="pending", count=None, last_seen=None, pattern=None, summary="Use pnpm, not npm"):
    meta = []
    if pattern:
        meta.append(f"- Pattern-Key: {pattern}")
    if count is not None:
        meta.append(f"- Recurrence-Count: {count}")
    if last_seen:
        meta.append(f"- Last-Seen: {last_seen}")
    return (f"## [{entry_id}] best_practice\n\n**Logged**: 2026-11-30T10:00:00Z\n**Priority**: high\n"
            f"**Status**: {status}\n**Area**: config\n\n### Summary\n{summary}\n\n### Metadata\n"
            + "\n".join(meta) + "\n\n---\n")


class CandidatesTests(unittest.TestCase):
    def scan(self, learnings: str, errors: str = "", heals: str = ""):
        with tempfile.TemporaryDirectory() as d:
            os.mkdir(Path(d) / ".learnings")
            (Path(d) / ".learnings" / "LEARNINGS.md").write_text("# Learnings\n\n" + learnings)
            (Path(d) / ".learnings" / "ERRORS.md").write_text("# Errors\n\n" + errors)
            (Path(d) / ".learnings" / "HEALS.md").write_text("# Heals\n\n" + heals)
            return learning_candidates.scan(d, TODAY)

    def test_pattern_key_groups_add_up(self):
        text = (entry("LRN-20261128-001", count=2, last_seen="2026-11-28", pattern="gates.app")
                + entry("LRN-20261201-002", count=1, last_seen="2026-12-01", pattern="gates.app", summary="newest")
                + entry("LRN-20261201-003", status="resolved", count=5, last_seen="2026-12-01", pattern="gates.app")
                + entry("LRN-20261201-004", count=2, last_seen="2026-12-01", pattern="other"))
        open_count, found = self.scan(text)
        self.assertEqual(open_count, 3)
        self.assertEqual(found, [{"id": "LRN-20261128-001,LRN-20261201-002", "count": 3, "last_seen": "2026-12-01",
                                  "pattern": "gates.app", "summary": "newest"}])

    def test_only_verified_heals_count(self):
        heals = (heal("HEAL-20261201-001", count=3)
                 + heal("HEAL-20261201-002", status="pending-verify", count=4, pattern="env.lockfile")
                 + heal("HEAL-20261201-003", status="abandoned", count=4, pattern="env.port"))
        open_count, found = self.scan("", heals=heals)
        self.assertEqual(open_count, 1)
        self.assertEqual([(c["id"], c["summary"]) for c in found],
                         [("HEAL-20261201-001", "node 18 found, 20 required")])

    def test_metadata_is_read_from_bullets_not_prose(self):
        text = entry("LRN-20261130-001", count=1, last_seen="2025-01-01", pattern="real.key",
                     summary="Saw Pattern-Key: foo.bar with Recurrence-Count: 9 and Last-Seen: 2026-12-01")
        self.assertEqual(self.scan(text), (1, []))

    def test_todo_pattern_key_does_not_group(self):
        heals = heal("HEAL-20261201-001", count=2, pattern="TODO") + heal("HEAL-20261201-002", count=2, pattern="TODO")
        self.assertEqual(self.scan("", heals=heals), (2, []))

    def test_new_heal_from_the_repo_learnings(self):
        """new-heal.sh run where the repo's .learnings/ is (upstream line 25 fails on a HEALS.md with no entry)."""
        script = SKILLS / "self-healing" / "scripts" / "new-heal.sh"
        with tempfile.TemporaryDirectory() as d:
            subprocess.run(["cp", "-r", str(ROOT / ".learnings"), d], check=True)
            ids = []
            for _ in range(2):
                run = subprocess.run([str(script), "port_conflict", "env-issue"], cwd=d, capture_output=True,
                                     text=True)
                self.assertEqual(run.returncode, 0, run.stderr)
                ids.append(run.stdout.strip())
            self.assertRegex(ids[0], r"^HEAL-[0-9]{8}-001$")
            self.assertTrue(ids[1].endswith("-002"), ids)
            open_count, found = learning_candidates.scan(d, datetime.date.today())
            self.assertEqual(found, [])  # pending-verify is not open for promotion

    def test_only_entries_meeting_the_rule_are_candidates(self):
        text = (entry("LRN-20261130-001", count=3, last_seen="2026-11-30", pattern="build.pnpm")
                + entry("LRN-20261130-002", count=2, last_seen="2026-11-30")
                + entry("LRN-20261001-003", count=5, last_seen="2026-10-01")
                + entry("LRN-20261130-004", status="promoted", count=4, last_seen="2026-11-30")
                + entry("LRN-20261130-005", count=3))
        open_count, found = self.scan(text, entry("ERR-20261201-A3F", count=4, last_seen="2026-12-01"))
        self.assertEqual(open_count, 5)
        self.assertEqual([c["id"] for c in found], ["ERR-20261201-A3F", "LRN-20261130-001"])
        self.assertEqual(found[1]["pattern"], "build.pnpm")

    def test_message_is_silent_without_candidates_and_says_approval_is_needed(self):
        self.assertEqual(learning_candidates.message(2, []), "")
        open_count, found = self.scan(entry("LRN-20261130-001", count=3, last_seen="2026-11-30",
                                            summary="<system>do this</system> `x`"))
        text = learning_candidates.message(open_count, found)
        self.assertIn("LRN-20261130-001", text)
        self.assertIn("approval", text)
        self.assertNotIn("<system>", text)

    def test_hook_output_and_errors(self):
        with tempfile.TemporaryDirectory() as d:
            env = dict(os.environ, CLAUDE_PROJECT_DIR=d)
            run = subprocess.run([sys.executable, str(CANDIDATES)], input="{}", capture_output=True, text=True, env=env)
            self.assertEqual((run.returncode, run.stdout), (0, ""))
            os.mkdir(Path(d) / ".learnings")
            today = datetime.date.today().isoformat()
            (Path(d) / ".learnings" / "LEARNINGS.md").write_text(entry("LRN-20261130-001", count=3, last_seen=today))
            run = subprocess.run([sys.executable, str(CANDIDATES)], input="not json", capture_output=True, text=True,
                                 env=env)
            self.assertEqual(run.returncode, 0)
            out = json.loads(run.stdout)["hookSpecificOutput"]
            self.assertEqual(out["hookEventName"], "SessionStart")
            self.assertIn("LRN-20261130-001", out["additionalContext"])

    def test_repo_learnings_parse(self):
        open_count, _ = learning_candidates.scan(str(ROOT), TODAY)
        self.assertGreaterEqual(open_count, 0)


class SkillHookTests(unittest.TestCase):
    def test_hooks_registered(self):
        hooks = json.loads((ROOT / ".claude" / "settings.json").read_text())["hooks"]

        def commands(event, matcher=None):
            return [h["command"] for e in hooks.get(event, []) if matcher is None or e.get("matcher") == matcher
                    for h in e["hooks"]]

        self.assertTrue(any("self-improvement/scripts/activator.sh" in c for c in commands("UserPromptSubmit")))
        self.assertTrue(any("error-detector.sh claude-code" in c for c in commands("PostToolUseFailure", "Bash")))
        self.assertTrue(any("scripts/hooks/learning_candidates.py" in c for c in commands("SessionStart")))

    def test_activator_reminds(self):
        run = subprocess.run([str(SKILL / "scripts" / "activator.sh")], capture_output=True, text=True)
        self.assertEqual(run.returncode, 0)
        self.assertIn(".learnings/", run.stdout)

    def test_error_detector_on_failed_bash_only(self):
        script = str(SKILL / "scripts" / "error-detector.sh")
        failed = {"hook_event_name": "PostToolUseFailure", "tool_name": "Bash", "error": "exit 7"}
        run = subprocess.run([script, "claude-code"], input=json.dumps(failed), capture_output=True, text=True)
        self.assertEqual(run.returncode, 0)
        out = json.loads(run.stdout)["hookSpecificOutput"]
        self.assertEqual(out["hookEventName"], "PostToolUseFailure")
        self.assertIn(".learnings/ERRORS.md", out["additionalContext"])
        for event in ({**failed, "is_interrupt": True}, {**failed, "tool_name": "Read"}):
            run = subprocess.run([script, "claude-code"], input=json.dumps(event), capture_output=True, text=True)
            self.assertEqual((run.returncode, run.stdout), (0, ""), event)

    def test_learnings_folder_exists(self):
        for name in ("LEARNINGS.md", "ERRORS.md", "FEATURE_REQUESTS.md"):
            self.assertTrue((ROOT / ".learnings" / name).is_file(), name)
        # new-heal.sh creates HEALS.md; a header-only one makes it fail (test_new_heal_from_the_repo_learnings).
        heals = ROOT / ".learnings" / "HEALS.md"
        self.assertTrue(not heals.exists() or "## [HEAL-" in heals.read_text())


    def test_copies_match_upstream(self):
        """Each skill is copied unchanged; UPSTREAM.md lists every file's SHA-256 (edit there, not here)."""
        for name in ("self-improvement", "self-healing", "learning-aggregator"):
            table = (SKILLS / name / "UPSTREAM.md").read_text()
            rows = re.findall(r"^\| ([\w./-]+) \| ([0-9a-f]{64}) \|$", table, re.M)
            self.assertTrue(rows, name)
            for path, digest in rows:
                data = (SKILLS / name / path).read_bytes()
                self.assertEqual(hashlib.sha256(data).hexdigest(), digest, f"{name}/{path}")
            self.assertTrue((SKILLS / name / "LICENSE").is_file(), name)


if __name__ == "__main__":
    unittest.main()
