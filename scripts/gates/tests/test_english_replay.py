"""F-27 §5 item 5 (T-096h): the English PC replay script, offline (no paid call)."""
import contextlib
import io
import json
import pathlib
import sys
import unittest
from unittest import mock

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "eval"))
import english_replay as ev  # noqa: E402


class EnglishReplayTests(unittest.TestCase):
    def test_six_cases_of_section_5_item_5(self):
        self.assertEqual(list(ev.cases(ev.pack_results())),
                         ["greeting", "navigate", "weather", "trip", "events", "failed tool"])

    def test_setup_is_english_and_newest(self):
        parts = ev.newest_parts()
        body = ev.setup(parts["parts"], "default")
        tools = body["setup"]["tools"][0]["functionDeclarations"]
        self.assertIn("find_events", {t["name"] for t in tools})
        self.assertIn("plan_trip", {t["name"] for t in tools})
        self.assertEqual(body["setup"]["systemInstruction"]["parts"][0]["text"], parts["parts"]["base.en.default.search"])
        for note in ev.notes(parts["parts"]):
            self.assertFalse(ev.has_han(note), note)
            self.assertNotIn("<", note)
        for spec in ev.cases(ev.pack_results()).values():
            self.assertFalse(ev.has_han(spec["said"]), spec["said"])  # the driver's words are English

    def test_results_keep_source_chinese_like_the_real_executors(self):
        c = ev.cases(ev.pack_results())
        event = c["events"]["tools"]["find_events"]["events"][0]
        self.assertEqual(event["title"], "2026全球智能制造与电子产品博览会")
        self.assertEqual(event["venue"], "珠海国际会展中心")
        nav = c["navigate"]["tools"]["navigate_to"]
        self.assertTrue(ev.has_han(json.dumps(nav, ensure_ascii=False)))
        self.assertEqual(nav["status"], "navigation_started")

    def test_han_check(self):
        self.assertTrue(ev.has_han("Sure, 澳门 is nice"))
        self.assertFalse(ev.has_han("Sure, Macau is nice — café"))

    def test_dry_run_and_cap_call_nothing(self):
        with mock.patch.object(ev, "run_case", side_effect=AssertionError("paid call")):
            with contextlib.redirect_stdout(io.StringIO()) as out:
                self.assertEqual(ev.main(["--dry-run"]), 0)
                self.assertEqual(ev.main(["--max-calls", "5"]), 2)  # 30 planned > 5
                with mock.patch.dict(ev.os.environ, {"GEMINI_API_KEY": "x"}), \
                        mock.patch("builtins.input", return_value="n"):
                    self.assertEqual(ev.main(["--only", "greeting", "--runs", "1"]), 2)
                with mock.patch.dict(ev.os.environ, {"GEMINI_API_KEY": ""}), \
                        mock.patch("builtins.input", side_effect=AssertionError("asked without a key")):
                    self.assertEqual(ev.main(["--only", "greeting", "--runs", "1"]), 2)
        self.assertIn("30 Gemini sessions", out.getvalue())
        self.assertIn("GEMINI_API_KEY is not set", out.getvalue())

    def test_out_dir_is_created(self):
        import tempfile
        with tempfile.TemporaryDirectory() as tmp:
            out = pathlib.Path(tmp) / "a" / "b"
            fake = mock.AsyncMock(return_value={"calls": [], "she": "Hi there.", "han": False})
            with mock.patch.object(ev, "run_case", fake), mock.patch.dict(ev.os.environ, {"GEMINI_API_KEY": "x"}), \
                    contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(ev.main(["--only", "greeting", "--runs", "1", "--yes", "--out", str(out)]), 0)
            self.assertTrue(any(out.glob("*-english_replay-results.json")))


if __name__ == "__main__":
    unittest.main()
