"""T-095a F-26 rows 2 and 21, T-095g row 29: scripts/gates/check_app_language.py."""
import json
import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))
import check_app_language as gate  # noqa: E402


def catalog(entries: dict) -> str:
    return json.dumps({"sourceLanguage": "zh-Hans", "version": "1.0", "strings": {
        k: {"localizations": {lang: {"stringUnit": {"state": "translated", "value": v}}
                              for lang, v in langs.items()}} for k, langs in entries.items()}}, ensure_ascii=False)


class AppLanguageGateTests(unittest.TestCase):
    def tree(self, swift: str, keys: dict | None = None, plist: dict | None = None, project: str = "",
             allow: str = "") -> pathlib.Path:
        project = project or self.PROJECT
        root = pathlib.Path(self.tmp.name)
        app = root / "App" / "NovaDrive"
        app.mkdir(parents=True, exist_ok=True)
        (app / "V.swift").write_text(swift, encoding="utf-8")
        (app / "Localizable.xcstrings").write_text(catalog(keys or {}), encoding="utf-8")
        full = {k: {"zh-Hans": "中", "en": "e"} for k in gate.USAGE}
        (app / "InfoPlist.xcstrings").write_text(catalog(full if plist is None else plist), encoding="utf-8")
        (root / "App" / "project.yml").write_text(project, encoding="utf-8")
        (root / "scripts" / "gates").mkdir(parents=True, exist_ok=True)
        (root / gate.ALLOW).write_text(allow, encoding="utf-8")
        return root

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()

    def tearDown(self):
        self.tmp.cleanup()

    DEV = "developmentLanguage: en\nCFBundleDevelopmentRegion: en\n"
    PROJECT = DEV + "".join(f"INFOPLIST_KEY_{k}: e\n" for k in gate.USAGE)

    def test_t095a_row2_keys_and_literals(self):
        keys = {"设置": {"zh-Hans": "设置", "en": "Settings"}, "%lld 分钟": {"zh-Hans": "%lld 分钟", "en": "%lld min"}}
        swift = 'Text("设置", bundle: .app)\nText("\\(m) 分钟", bundle: .app)\n// 注释里的中文\n/* 也是注释 */\nlet x = "Hello"\n'
        self.assertEqual(gate.problems(self.tree(swift, keys)), [])
        bad = gate.problems(self.tree(swift + 'Button("开始") {}\n', keys))
        self.assertEqual(len(bad), 1)
        self.assertIn("开始", bad[0])
        allowed = gate.problems(self.tree(swift + 'note("[系统] 屏幕")\n', keys,
                                          allow="App/NovaDrive/V.swift: [系统] 屏幕  # model text\n"))
        self.assertEqual(allowed, [])
        whole = gate.problems(self.tree('Text(verbatim: "调试")\n', {}, allow="App/NovaDrive/V.swift  # debug view\n"))
        self.assertEqual(whole, [])

    def test_t095a_review_hud_and_caption_files_checked(self):
        """Review of T-095a: the HUD panel and the background-work caption were Chinese in English mode; their files are
        now in CORE_SCREEN, so a Chinese literal there fails the gate."""
        for rel in ["Packages/NovaCore/Sources/NovaNav/HUD/HUDPanelModel.swift",
                    "Packages/NovaCore/Sources/NovaKit/BackgroundWork.swift"]:
            self.assertIn(rel, gate.CORE_SCREEN)
            root = self.tree("", {})
            path = root / rel
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('let title = "导航中 → \\(name)"\n', encoding="utf-8")
            bad = gate.problems(root)
            self.assertTrue(any(rel in p and "导航中" in p for p in bad), bad)

    def test_t095a_row2_missing_english(self):
        bad = gate.problems(self.tree('Text("设置", bundle: .app)\n', {"设置": {"zh-Hans": "设置", "en": ""}}))
        self.assertTrue(any("no en value" in p for p in bad))

    def test_t095a_row21_usage_descriptions(self):
        """Row 21 as amended by §9 item 5: catalog has both languages; project.yml keeps each key with the en text."""
        good = self.DEV + "".join(f"        INFOPLIST_KEY_{k}: e\n" for k in gate.USAGE)
        self.assertEqual(gate.problems(self.tree("", project=good)), [])
        bad = gate.problems(self.tree("", plist={}, project="INFOPLIST_KEY_NSCameraUsageDescription: 摄像头\n"))
        self.assertTrue(any("no NSMicrophoneUsageDescription" in p for p in bad))
        self.assertTrue(any("no INFOPLIST_KEY_NSMicrophoneUsageDescription" in p for p in bad))
        differs = gate.problems(self.tree("", project=good.replace(": e\n", ": 中\n", 1)))
        self.assertTrue(any("differs from the en value" in p for p in differs))

    def test_t095g_row29_development_language(self):
        """T-095g F-26 row 29: project.yml's development language and region are en."""
        zh = self.PROJECT.replace("developmentLanguage: en", "developmentLanguage: zh-Hans")
        self.assertTrue(any("developmentLanguage is not en" in p for p in gate.problems(self.tree("", project=zh))))
        region = self.PROJECT.replace("CFBundleDevelopmentRegion: en", "CFBundleDevelopmentRegion: zh-Hans")
        self.assertTrue(any("CFBundleDevelopmentRegion" in p for p in gate.problems(self.tree("", project=region))))

    def test_t095g_row29_lookup_without_bundle(self):
        """T-095g F-26 row 29 (§9 item 8): a catalog lookup without `bundle:` fails; with it, or a non-key, passes."""
        keys = {"设置": {"zh-Hans": "设置", "en": "Settings"}, "保存": {"zh-Hans": "保存", "en": "Save"},
                "%lld 分钟": {"zh-Hans": "%lld 分钟", "en": "%lld min"}}
        good = ('Text("设置", bundle: .app).font(.headline)\nButton("保存", bundle: .app, role: nil) { go() }\n'
                '.navigationTitle(Text("设置", bundle: .app))\nString(localized: "\\(n) 分钟", bundle: b)\n'
                'NavigationLink { V() } label: { Text("设置", bundle: .app) }\n'
                'Text("\\(n)")\n// Text("设置") in a comment\nToggle(isOn: $x) { Text("保存", bundle: .app) }\n')
        self.assertEqual(gate.problems(self.tree(good, keys)), [])
        for line in ['Text("设置")', 'Button("保存") { go() }', 'Label("设置", systemImage: "key")',
                     'Toggle("保存", isOn: $x)', '.navigationTitle("设置")', '.alert("设置", isPresented: $x) {}',
                     'String(localized: "\\(n) 分钟")', 'Section("设置") {}', 'Picker("设置", selection: $x) {}',
                     'LabeledContent("设置", value: v)', '.confirmationDialog("设置", isPresented: $x) {}',
                     '.accessibilityLabel("保存")', 'Text(\n  "设置"\n)',
                     'NavigationLink("设置") { V() }', 'Menu("设置") {}', 'TextField("设置", text: $t)',
                     'SecureField("设置", text: $t)', 'DatePicker("设置", selection: $d)',
                     'Stepper("设置", value: $v)', 'ProgressView("设置")', 'Link("设置", destination: u)',
                     'ContentUnavailableView("设置", systemImage: "x")']:
            bad = gate.problems(self.tree(line + "\n", keys))
            self.assertEqual(len(bad), 1, (line, bad))
            self.assertIn("without bundle", bad[0])

    def test_t095g_row29_repository(self):
        """T-095g F-26 row 29: the repository's App/NovaDrive passes the gate."""
        self.assertEqual(gate.problems(), [])

    def test_literals_scanner(self):
        src = 'a = "x\\"中" + #"原"# + """\n多行\n""" + "\\(f("中")) 尾"'
        texts = gate.literals(src)
        self.assertIn('x\\"中', texts)
        self.assertIn("原", texts)
        self.assertTrue(any("多行" in t for t in texts))
        self.assertTrue(any(t.endswith(" 尾") for t in texts))


if __name__ == "__main__":
    unittest.main()
