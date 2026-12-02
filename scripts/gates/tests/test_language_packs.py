"""T-096a F-27 rows 1, 2, 12: scripts/codegen/language_packs.py and scripts/gates/check_language_packs.py."""
import json
import pathlib
import shutil
import sys
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "gates"))
sys.path.insert(0, str(ROOT / "scripts" / "codegen"))
import check_language_packs as gate  # noqa: E402
import language_packs as gen  # noqa: E402


class LanguagePackTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self.tmp.name)
        shutil.copytree(ROOT / gen.PACKS, self.root / gen.PACKS)

    def tearDown(self):
        self.tmp.cleanup()

    def edit(self, code: str, file: str, change):
        path = self.root / gen.PACKS / code / file
        data = json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}
        change(data)
        path.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")

    def problems(self):
        return gen.check(gen.load_all(self.root))

    def test_t096a_repository_packs_pass(self):
        self.assertEqual(gen.check(gen.load_all(ROOT)), [])
        self.assertEqual(gate.problems(ROOT), [])

    def test_t096a_row1_missing_id_fails(self):
        self.edit("en", "spoken.json", lambda d: d.pop("spoken.didNotCatch"))
        self.assertTrue(any("'spoken.didNotCatch' missing" in p for p in self.problems()), self.problems())

    def test_t096a_row1_placeholder_differs_fails(self):
        self.edit("en", "screen.json", lambda d: d.update({"progress.tripFinding": "Finding {place}"}))
        self.assertTrue(any("placeholders differ" in p for p in self.problems()))

    def test_t096a_empty_and_han_rules(self):
        self.edit("en", "spoken.json", lambda d: d.update({"spoken.didNotCatch": " "}))
        self.edit("en", "agent.json", lambda d: d.update({"agent.name": "小诺"}))
        found = self.problems()
        self.assertTrue(any("empty" in p for p in found))
        self.assertTrue(any("without \"han\"" in p for p in found))
        self.edit("en", "spoken.json", lambda d: d.update({"spoken.didNotCatch": "Again?"}))
        self.edit("en", "agent.json", lambda d: d.update({"agent.name": {"text": "Nova (小诺)", "han": "test"}}))
        self.assertEqual(self.problems(), [])

    def test_t096a_id_in_two_files_fails(self):
        self.edit("en", "results.json", lambda d: d.update({"agent.name": "Nova"}))
        with self.assertRaises(gen.PackError):
            gen.load_all(self.root)

    def test_t096a_row12_third_pack_needs_no_code(self):
        shutil.copytree(self.root / gen.PACKS / "en", self.root / gen.PACKS / "fr")
        self.edit("fr", "pack.json", lambda d: d.update({"code": "fr", "name": "Français", "bcp47": "fr-FR",
                                                          "replyLanguage": "fr"}))
        packs = gen.load_all(self.root)
        self.assertEqual(gen.check(packs), [])
        swift = gen.generate(packs)
        self.assertIn("public static let fr = LanguagePack(", swift)
        self.assertIn('"fr": .fr', swift)

    def test_t096a_swift_escaping(self):
        self.assertEqual(gen.lit('a"b\\c\n\\(x)'), '"a\\"b\\\\c\\n\\\\(x)"')
        self.assertEqual(gen.swift_path("result.navigation.selection_cancelled.next"),
                         ("result", "navigationSelectionCancelledNext"))
        self.assertEqual(gen.ident("default"), "`default`")

    def test_t096a_row2_no_words_gate(self):
        root = self.root
        src = root / "Packages" / "NovaCore" / "Sources" / "NovaKit"
        src.mkdir(parents=True)
        (root / "scripts" / "gates").mkdir(parents=True)
        (root / gen.OUT).write_text(gen.generate(gen.load_all(root)), encoding="utf-8")
        (src / "A.swift").write_text('let a = "导航"\n// 注释\nlet b = "ok"\n', encoding="utf-8")
        (src / "B+Generated.swift").write_text('let a = "生成"\n', encoding="utf-8")
        found = gate.problems(root)
        self.assertEqual(len(found), 1, found)
        self.assertIn("A.swift: 1 Swift literal", found[0])
        allow = root / gate.ALLOW
        allow.write_text("Packages/NovaCore/Sources/NovaKit/A.swift 1\n", encoding="utf-8")
        self.assertEqual(gate.problems(root), [])
        allow.write_text("Packages/NovaCore/Sources/NovaKit/A.swift 2\n", encoding="utf-8")
        self.assertTrue(any("lower its allow-list count" in p for p in gate.problems(root)))
        (src / "A.swift").write_text('let a = "导航" + "再说"\n', encoding="utf-8")
        allow.write_text("Packages/NovaCore/Sources/NovaKit/A.swift 1\n", encoding="utf-8")
        self.assertTrue(any("may only shrink" in p for p in gate.problems(root)))
        (src / "A.swift").write_text('let a = "go"\n', encoding="utf-8")
        self.assertTrue(any("remove it from the list" in p for p in gate.problems(root)))

    def test_t096a_stale_generated_file_fails(self):
        (self.root / "Packages/NovaCore/Sources/NovaKit").mkdir(parents=True)
        (self.root / gen.OUT).write_text("// old\n", encoding="utf-8")
        self.assertTrue(any("stale" in p for p in gate.problems(self.root)))


if __name__ == "__main__":
    unittest.main()
