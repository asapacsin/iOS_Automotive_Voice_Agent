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

    def test_t096a_han_in_phrases_and_services_fails(self):
        self.edit("en", "services.json", lambda d: d.update({"amap.language": "高德"}))
        self.edit("en", "phrases.json", lambda d: d.update({"phrase.stop": ["别说了"]}))
        found = self.problems()
        self.assertTrue(any("services.json: amap.language" in p for p in found), found)
        self.assertTrue(any("phrases.json: phrase.stop" in p for p in found), found)

    def test_t096a_bad_ids_and_codes_fail(self):
        for bad in ["agent.3d", "texts.x"]:
            with self.subTest(bad=bad):
                self.setUp()
                self.edit("en", "agent.json", lambda d: d.update({bad: "x"}))
                with self.assertRaises(gen.PackError):
                    gen.load_all(self.root)

    @unittest.skipUnless(shutil.which("swiftc"), "no Swift toolchain")
    def test_t096a_row12_third_pack_swift_typechecks(self):
        """Row 12: a copied third pack generates Swift that type-checks with NovaKit's pack code, no code change."""
        import subprocess
        shutil.copytree(self.root / gen.PACKS / "en", self.root / gen.PACKS / "fr")
        self.edit("fr", "pack.json", lambda d: d.update({"code": "fr", "name": "Français", "bcp47": "fr-FR",
                                                          "replyLanguage": "fr"}))
        out = self.root / "LanguagePack+Generated.swift"
        out.write_text(gen.generate(gen.load_all(self.root)), encoding="utf-8")
        kit = ROOT / "Packages/NovaCore/Sources/NovaKit"
        run = subprocess.run(["swiftc", "-typecheck", "-warnings-as-errors", str(out), str(kit / "LanguagePack.swift"),
                              str(kit / "AppLanguage.swift")], capture_output=True, text=True)
        self.assertEqual(run.returncode, 0, run.stderr)

    def test_t096a_swift_escaping(self):
        self.assertEqual(gen.lit('a"b\\c\n\\(x)'), '"a\\"b\\\\c\\n\\\\(x)"')
        self.assertEqual(gen.swift_path("result.navigation.selection_cancelled.next"),
                         ("result", "navigationSelectionCancelledNext"))
        self.assertEqual(gen.ident("default"), "`default`")

    def test_t096f_empty_phrase_list(self):
        """T-096f: a phrases.json list may be empty (a word list one language has and another has not); not a phrase."""
        self.edit("en", "phrases.json", lambda d: d.update({"claim.planDone": []}))
        self.edit("zh", "phrases.json", lambda d: d.update({"claim.planDone": ["规划好了"]}))
        self.assertEqual(self.problems(), [])
        self.assertIn('"claim.planDone": [],', gen.generate(gen.load_all(self.root)))
        self.edit("en", "phrases.json", lambda d: d.update({"claim.planDone": [" "]}))
        self.assertTrue(any("claim.planDone: empty phrase" in p for p in self.problems()), self.problems())

    def test_t096e_screen_outputs(self):
        """T-096e: screen.json → String Catalogs (id keys, ` %@` per placeholder, positional values, `%` escaped only
        in formats), InfoPlist keys, generated Phrasebook members, and the zh text → id table."""
        self.edit("en", "screen.json", lambda d: d.update({"trip.summary": "{stops} stops, {days} days · 100%",
                                                           "trip.done": "Done", "infoPlist.camera": "Uses the camera.",
                                                           "core.hudTitle": "Navigating → {destination}"}))
        self.edit("zh", "screen.json", lambda d: d.update({"trip.summary": "{days}天 · {stops}个地点 · 100%",
                                                           "trip.done": "完成", "infoPlist.camera": "用摄像头。",
                                                           "core.hudTitle": "导航中 → {destination}"}))
        root = str(self.root)
        self.assertEqual(gen.main(["--root", root]), 0)
        self.assertEqual(gen.main(["--root", root, "--check"]), 0)
        cat = json.loads((self.root / gen.LOCALIZABLE).read_text(encoding="utf-8"))
        self.assertEqual(cat["sourceLanguage"], "en")
        self.assertIn("trip.done", cat["strings"])
        loc = cat["strings"]["trip.summary %@ %@"]["localizations"]
        self.assertEqual(loc["en"]["stringUnit"]["value"], "%2$@ stops, %1$@ days · 100%%")
        self.assertEqual(loc["zh-Hans"]["stringUnit"]["value"], "%1$@天 · %2$@个地点 · 100%%")
        self.assertEqual(cat["strings"]["trip.done"]["localizations"]["zh-Hans"]["stringUnit"]["value"], "完成")
        self.assertNotIn("core.hudTitle %@", cat["strings"])
        plist = json.loads((self.root / gen.INFOPLIST).read_text(encoding="utf-8"))
        self.assertIn("NSCameraUsageDescription", plist["strings"])
        book = (self.root / gen.PHRASEBOOK).read_text(encoding="utf-8")
        self.assertIn('public static func hudTitle(destination: String) -> Phrase { Phrase(id: "core.hudTitle"', book)
        table = (self.root / gen.SCREEN_TEXT).read_text(encoding="utf-8")
        self.assertIn('("完成", "trip.done"),', table)
        self.assertNotIn('"core.', table)
        (self.root / gen.LOCALIZABLE).write_text("{}", encoding="utf-8")
        self.assertEqual(gen.main(["--root", root, "--check"]), 1)

    def test_t096e_repository_outputs_current(self):
        for rel, text in gen.outputs(gen.load_all(ROOT)).items():
            self.assertEqual((ROOT / rel).read_text(encoding="utf-8"), text, rel)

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
        # T-096f: strict; an allow-list file is no longer read.
        (root / "scripts" / "gates" / "language_packs_allow.txt").write_text(
            "Packages/NovaCore/Sources/NovaKit/A.swift 1\n", encoding="utf-8")
        self.assertEqual(len(gate.problems(root)), 1)
        (src / "A.swift").write_text('let a = "go"\n', encoding="utf-8")
        self.assertEqual(gate.problems(root), [])

    def test_t096f_source_services_same_in_every_pack(self):
        packs = gen.load_all(ROOT)
        self.assertEqual(gen.check(packs), [])
        en = packs["en"]
        en["services"]["source.china"] = "中华"
        self.assertTrue(any("source data, the same in every pack" in p for p in gen.check(packs)))

    def test_t096f_kws_tokens_in_model_token_list(self):
        packs = gen.load_all(ROOT)
        self.assertEqual(gen.kws_token_problems(packs), [])
        packs["zh"]["phrases"]["stop.kwsTokens"] = ["b ié sh uō l e", "zz ié"]
        self.assertTrue(any("'zz'" in p for p in gen.kws_token_problems(packs)))

    def test_t096c_fix_missing_kws_token_file_fails(self):
        packs = gen.load_all(ROOT)
        packs["en"]["services"]["speech.kwsModel"] = "kws-missing"
        self.assertTrue(any("token file" in p and "missing" in p for p in gen.kws_token_problems(packs)))

    def test_t096c_fix_record_services_same_in_every_pack(self):
        packs = gen.load_all(ROOT)
        packs["en"]["services"]["record.interruptible"] = "interruptible"
        self.assertTrue(any("record format, the same in every pack" in p for p in gen.check(packs)))

    def test_t096f_repository_has_no_words_in_code(self):
        self.assertEqual(gate.counts(ROOT), {})

    def test_t096a_stale_generated_file_fails(self):
        (self.root / "Packages/NovaCore/Sources/NovaKit").mkdir(parents=True)
        (self.root / gen.OUT).write_text("// old\n", encoding="utf-8")
        self.assertTrue(any("stale" in p for p in gate.problems(self.root)))


if __name__ == "__main__":
    unittest.main()
