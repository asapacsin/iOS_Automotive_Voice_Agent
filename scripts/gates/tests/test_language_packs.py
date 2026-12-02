"""T-096a F-27 rows 1, 2 and 12: scripts/codegen/language_packs.py and scripts/gates/check_language_packs.py."""
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = pathlib.Path(__file__).resolve()
sys.path.insert(0, str(HERE.parents[1]))
sys.path.insert(0, str(HERE.parents[2] / "codegen"))
import check_language_packs as gate  # noqa: E402
import language_packs as gen  # noqa: E402

META = {"en": {"code": "en", "name": "English", "bcp47": "en-US", "replyLanguage": "en", "alsoUnderstands": ["zh"]},
        "zh": {"code": "zh", "name": "中文", "bcp47": "zh-CN", "replyLanguage": "zh", "alsoUnderstands": ["en"]}}


class PackTree:
    def __init__(self, root: pathlib.Path):
        self.root = root

    def write(self, code: str, file: str, data) -> "PackTree":
        path = self.root / gen.LANGS / code / file
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(data if isinstance(data, str) else json.dumps(data, ensure_ascii=False), encoding="utf-8")
        return self

    def errors(self) -> list[str]:
        return gen.load(self.root)[1]


class LanguagePackGeneratorTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.tree = PackTree(pathlib.Path(self.tmp.name))
        for code, meta in META.items():
            self.tree.write(code, "pack.json", meta)
        self.tree.write("en", "agent.json", {"note.tripState": "[System] Saved trip: {days} days from {start}.",
                                             "her.name": "Nova"})
        self.tree.write("zh", "agent.json", {"note.tripState": "[系统] 已存行程：从 {start} 起 {days} 天。", "her.name": "小诺"})
        self.tree.write("en", "phrases.json", {"phrase.stop": ["stop", "be quiet"]})
        self.tree.write("zh", "phrases.json", {"phrase.stop": ["别说了"]})
        self.tree.write("en", "prompts/trip-planner.txt", "Plan {days} days. Answer as {\"days\": []}.\n")
        self.tree.write("zh", "prompts/trip-planner.txt", "规划 {days} 天。按 {\"days\": []} 回答。\n")

    def tearDown(self):
        self.tmp.cleanup()

    def test_good_tree(self):
        self.assertEqual(self.tree.errors(), [])
        swift = gen.render(gen.load(self.tree.root)[0])
        self.assertIn("public func tripState(days: Swift.String, start: Swift.String) -> Swift.String", swift)
        self.assertIn('public var stop: [Swift.String] { pack.list("phrase.stop") }', swift)
        self.assertIn('public func tripPlanner(days: Swift.String) -> Swift.String { pack.text("prompt.tripPlanner"', swift)
        self.assertIn('"prompt.tripPlanner": "Plan {days} days. Answer as {\\"days\\": []}."', swift)

    def test_t096a_row1_missing_id_fails(self):
        """T-096a F-27 row 1: an id in zh and not in en fails the generator."""
        self.tree.write("zh", "agent.json", {"note.tripState": "[系统] 从 {start} 起 {days} 天。", "her.name": "小诺",
                                             "note.extra": "多余"})
        errors = self.tree.errors()
        self.assertTrue(any("note.extra is not in the en pack" in e for e in errors), errors)
        self.assertEqual(gen.main(["--root", str(self.tree.root)]), 1)
        self.tree.write("zh", "agent.json", {"note.tripState": "[系统] 从 {start} 起 {days} 天。"})
        self.assertTrue(any("her.name is missing" in e for e in self.tree.errors()))

    def test_t096a_row1_placeholder_differs_fails(self):
        """T-096a F-27 row 1: a different set of placeholders fails the generator."""
        self.tree.write("zh", "agent.json", {"note.tripState": "[系统] 从 {from} 起 {days} 天。", "her.name": "小诺"})
        self.assertTrue(any("placeholders" in e for e in self.tree.errors()))

    def test_t096a_pack_check_rules(self):
        """F-27 §5 item 1: empty entries, Chinese in en without "han", one area per namespace, one file per id."""
        self.tree.write("en", "agent.json", {"note.tripState": "Trip {days} {start}", "her.name": "  "})
        self.assertTrue(any("her.name is empty" in e for e in self.tree.errors()))
        self.tree.write("en", "agent.json", {"note.tripState": "去 {days} {start}", "her.name": "Nova"})
        self.assertTrue(any("no \"han\" reason" in e for e in self.tree.errors()))
        self.tree.write("en", "agent.json", {"note.tripState": {"text": "Search 高德 {days} {start}", "han": "map name"},
                                             "her.name": "Nova"})
        self.assertEqual(self.tree.errors(), [])
        self.tree.write("en", "screen.json", {"note.other": "x"})
        self.tree.write("zh", "screen.json", {"note.other": "叉"})
        self.assertTrue(any("namespace 'note'" in e for e in self.tree.errors()))
        self.tree.write("en", "screen.json", {"her.name": "x"})
        self.tree.write("zh", "screen.json", {"her.name": "叉"})
        self.assertTrue(any("is also in" in e for e in self.tree.errors()))

    def test_t096a_swift_names_compile(self):
        """F-27 §4: ids whose Swift names would not compile (keywords, `pack`, type clashes) fail the pack check."""
        for en, zh, needle in [
            ({"her.pack": "x"}, {"her.pack": "叉"}, "'pack'"),
            ({"her.for": "x"}, {"her.for": "叉"}, "'for'"),
            ({"her.say": "x {pack}"}, {"her.say": "叉 {pack}"}, "'pack'"),
            ({"her.say": "x {in}"}, {"her.say": "叉 {in}"}, "'in'"),
            ({"her.string.a": "x"}, {"her.string.a": "叉"}, "'String'"),
            ({"her.set.a": "x"}, {"her.set.a": "叉"}, "'Set'"),
            ({"her.return.a": "x"}, {"her.return.a": "叉"}, "'return'"),
            ({"languagePack.a": "x"}, {"languagePack.a": "叉"}, "'LanguagePack'"),
            ({"string.a": "x"}, {"string.a": "叉"}, "'String'")]:
            self.tree.write("en", "extra.json", en)
            self.tree.write("zh", "extra.json", zh)
            errors = self.tree.errors()
            self.assertTrue(any(needle in e for e in errors), (en, errors))
        self.tree.write("en", "extra.json", {"say.it": "x {name}"})
        self.tree.write("zh", "extra.json", {"say.it": "叉 {name}"})
        self.assertEqual(self.tree.errors(), [])
        self.assertIn("public func it(name: Swift.String) -> Swift.String", gen.render(gen.load(self.tree.root)[0]))

    def test_t096a_check_mode_detects_stale_output(self):
        root = str(self.tree.root)
        self.assertEqual(gen.main(["--root", root, "--check"]), 1)
        self.assertEqual(gen.main(["--root", root]), 0)
        self.assertEqual(gen.main(["--root", root, "--check"]), 0)
        self.tree.write("en", "agent.json", {"note.tripState": "Trip: {days} days from {start}.", "her.name": "Nova"})
        self.assertEqual(gen.main(["--root", root, "--check"]), 1)

    def test_t096a_row12_third_pack(self):
        """T-096a F-27 row 12: a third pack copied from en with every entry filled generates `LanguagePack.fr` in
        `LanguagePack.all` with no code change; the generated file typechecks on its own when swiftc is there."""
        shutil.copytree(self.tree.root / gen.LANGS / "en", self.tree.root / gen.LANGS / "fr")
        meta = dict(META["en"], code="fr", name="Français", bcp47="fr-FR", replyLanguage="fr")
        self.tree.write("fr", "pack.json", meta)
        self.assertEqual(self.tree.errors(), [])
        swift = gen.render(gen.load(self.tree.root)[0])
        self.assertIn("public static let all: [LanguagePack] = [.en, .fr, .zh]", swift)
        self.assertIn("public static let fr = LanguagePack(", swift)
        swiftc = shutil.which("swiftc")
        if swiftc:
            src = self.tree.root / "LanguagePack+Generated.swift"
            src.write_text(swift, encoding="utf-8")
            run = subprocess.run([swiftc, "-typecheck", "-swift-version", "6", str(src)], capture_output=True, text=True)
            self.assertEqual(run.returncode, 0, run.stderr)

    def test_repository_packs_and_output_current(self):
        """The repository's packs pass the check and LanguagePack+Generated.swift is current."""
        self.assertEqual(gen.load(gen.ROOT)[1], [])
        self.assertEqual((gen.ROOT / gen.OUT).read_text(encoding="utf-8"), gen.render(gen.load(gen.ROOT)[0]))
        for rel, text in gen.outputs(gen.load(gen.ROOT)[0]).items():
            self.assertEqual((gen.ROOT / rel).read_text(encoding="utf-8"), text, rel)

    def test_t096e_screen_outputs(self):
        """T-096e: screen.json → String Catalogs (id keys, ` %@` per placeholder, positional values, `%` escaped only
        in formats), InfoPlist keys, generated Phrasebook members, and the zh text → id table."""
        self.tree.write("en", "screen.json", {"trip.summary": "{stops} stops, {days} days · 100%", "trip.done": "Done",
                                              "infoPlist.camera": "Uses the camera.", "core.hudTitle": "Navigating → {destination}"})
        self.tree.write("zh", "screen.json", {"trip.summary": "{days}天 · {stops}个地点 · 100%", "trip.done": "完成",
                                              "infoPlist.camera": "用摄像头。", "core.hudTitle": "导航中 → {destination}"})
        root = str(self.tree.root)
        self.assertEqual(gen.main(["--root", root]), 0)
        self.assertEqual(gen.main(["--root", root, "--check"]), 0)
        cat = json.loads((self.tree.root / gen.LOCALIZABLE).read_text(encoding="utf-8"))
        self.assertEqual(cat["sourceLanguage"], "en")
        self.assertEqual(set(cat["strings"]), {"trip.done", "trip.summary %@ %@"})
        loc = cat["strings"]["trip.summary %@ %@"]["localizations"]
        self.assertEqual(loc["en"]["stringUnit"]["value"], "%2$@ stops, %1$@ days · 100%%")
        self.assertEqual(loc["zh-Hans"]["stringUnit"]["value"], "%1$@天 · %2$@个地点 · 100%%")
        self.assertEqual(cat["strings"]["trip.done"]["localizations"]["zh-Hans"]["stringUnit"]["value"], "完成")
        plist = json.loads((self.tree.root / gen.INFOPLIST).read_text(encoding="utf-8"))
        self.assertEqual(list(plist["strings"]), ["NSCameraUsageDescription"])
        book = (self.tree.root / gen.PHRASEBOOK).read_text(encoding="utf-8")
        self.assertIn('public static func hudTitle(destination: String) -> Phrase { Phrase(id: "core.hudTitle"', book)
        table = (self.tree.root / gen.SCREEN_TEXT).read_text(encoding="utf-8")
        self.assertIn('("完成", "trip.done"),', table)
        self.assertNotIn("core.", table)
        (self.tree.root / gen.LOCALIZABLE).write_text("{}", encoding="utf-8")
        self.assertEqual(gen.main(["--root", root, "--check"]), 1)


class NoWordsInCodeTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def write(self, rel: str, text: str):
        path = self.root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def test_t096a_row2_chinese_literal_fails(self):
        """T-096a F-27 row 2: a Swift literal with a Chinese character outside generated, eval, test and dev files
        fails; the allow-list caps a listed file's count and may only shrink."""
        self.write("Packages/NovaCore/Sources/NovaKit/A.swift", 'let a = "你好"\n// 注释\nlet b = "hello"\n')
        self.write("Packages/NovaCore/Sources/NovaKit/LanguagePack+Generated.swift", 'let a = "你好"\n')
        self.write("Packages/NovaCore/Sources/NovaAgent/Eval/E.swift", 'let a = "你好"\n')
        self.write("Packages/NovaCore/Tests/NovaKitTests/T.swift", 'let a = "你好"\n')
        self.write("App/NovaDrive/AudioSpikeView.swift", 'Text("调试")\n')
        problems, _ = gate.check(self.root)
        self.assertEqual(len(problems), 1, problems)
        self.assertIn("Packages/NovaCore/Sources/NovaKit/A.swift: 1", problems[0])
        self.write(gate.ALLOW, "# header\nPackages/NovaCore/Sources/NovaKit/A.swift  1\n")
        self.assertEqual(gate.check(self.root)[0], [])
        self.write("Packages/NovaCore/Sources/NovaKit/A.swift", 'let a = "你好"\nlet c = "再见"\n')
        self.assertTrue(any("over the 1" in p for p in gate.check(self.root)[0]))
        self.write("Packages/NovaCore/Sources/NovaKit/A.swift", 'let b = "hello"\n')
        problems, notes = gate.check(self.root)
        self.assertEqual(problems, [])
        self.assertTrue(any("remove it" in n for n in notes))
        gate.main(["--tighten"], root=self.root)
        self.assertEqual((self.root / gate.ALLOW).read_text(encoding="utf-8"), "# header\n")

    def test_repository_passes(self):
        self.assertEqual(gate.check()[0], [])


if __name__ == "__main__":
    unittest.main()
