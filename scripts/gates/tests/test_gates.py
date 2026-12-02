"""Self-tests for the static gates: each planted bypass from the T-000 reviews must fail its gate.

Run: python3 -m unittest discover -s scripts/gates/tests   (scripts/gates/run_all.sh does this)
Fake key material is assembled at runtime so this file holds no key-shaped literal.
"""
import contextlib
import io
import json
import pathlib
import shutil
import sys
import tempfile
import unittest

GATES = pathlib.Path(__file__).resolve().parents[1]
REPO = GATES.parents[1]
sys.path.insert(0, str(GATES))

import check_imports  # noqa: E402
import check_kws_tokens  # noqa: E402
import check_runners  # noqa: E402
import check_scripts  # noqa: E402
import check_secrets  # noqa: E402
import spec_trace  # noqa: E402

FAKE = "Q7" + "x9Lm2" * 5          # 27 chars, mixed case + digits: looks like a key, is not one
FAKE_GOOGLE = "AIza" + "B" * 35


class Tree:
    """A scratch repo root with the files a gate needs."""

    def __init__(self) -> None:
        self.root = pathlib.Path(tempfile.mkdtemp())
        services = REPO / "Packages/NovaCore/Sources/NovaPorts/Services.swift"
        self.write("Packages/NovaCore/Sources/NovaPorts/Services.swift", services.read_text(encoding="utf-8"))

    def write(self, rel: str, text: str) -> pathlib.Path:
        path = self.root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
        return path

    def close(self) -> None:
        shutil.rmtree(self.root)


def run(main, *argv) -> int:
    with contextlib.redirect_stdout(io.StringIO()):
        return main(list(argv))


class ScriptsGateTests(unittest.TestCase):
    """F-09b §13 item 8 (T-031l: report only until T-031n): a planted script phrase is found; strict fails it."""

    def setUp(self) -> None:
        self.tree = Tree()

    def tearDown(self) -> None:
        self.tree.close()

    def test_planted_phrase_is_reported_and_fails_strict(self) -> None:
        self.tree.write("Packages/NovaCore/Sources/NovaNav/X.swift", 'let next = "只说一句：好了"\n')
        self.assertEqual(len(check_scripts.findings(self.tree.root)), 1)
        self.assertEqual(run(check_scripts.main, "--root", str(self.tree.root)), 0)
        self.assertEqual(run(check_scripts.main, "--root", str(self.tree.root), "--strict"), 1)

    def test_clean_tree_passes_strict(self) -> None:
        self.tree.write("App/NovaDrive/Y.swift", 'let next = "用自己的话简短地说。"\n')
        self.assertEqual(run(check_scripts.main, "--root", str(self.tree.root), "--strict"), 0)

    def test_repository_tree_has_no_findings_after_stage_3(self) -> None:
        # F-09b §13 row 8 (T-031n): the real tree is clean outside the item 7 allow-list.
        self.assertEqual(check_scripts.findings(REPO), [])

    def test_allow_list_is_per_line_not_per_file(self) -> None:
        # Row 8: an allowed file still fails on a planted 「只说一句：」 elsewhere in it.
        rel, allowed = check_scripts.ALLOW[0]
        self.tree.write(rel, f'{allowed}\nlet next = "只说一句：好的。"\n')
        self.assertEqual(len(check_scripts.findings(self.tree.root)), 1)
        self.assertEqual(run(check_scripts.main, "--root", str(self.tree.root), "--strict"), 1)


class SecretsGateTests(unittest.TestCase):
    PLANTED = {
        "App/Config.swift": f'let geminiApiKey: String = "{FAKE}"',
        "App/Config2.swift": f'static let amap_web_key: String? = "{FAKE}"',
        "App/Raw.swift": f'let qianfanKey = #"{FAKE}"#',
        ".env": f"AZURE_SPEECH_KEY={FAKE}",
        ".env.local": f"export GEMINI_API_KEY={FAKE}  # local only",
        "App/App.xcodeproj/project.pbxproj": f'AMAP_SDK_KEY = "{FAKE}";',
        "App/App.xcodeproj/xcshareddata/xcschemes/App.xcscheme":
            f'<EnvironmentVariable\n   key = "GEMINI_API_KEY"\n   value = "{FAKE}"\n   isEnabled = "YES">',
        ".github/workflows/x.yml": f"env:\n  AMAP_WEB_KEY: {FAKE}\n",
        "App/Secrets.xcconfig": f"AMAP_SDK_KEY[sdk=iphoneos*] = {FAKE} // device",
        "App/Other.xcconfig": f"IFLYTEK_APP_ID = {FAKE}",
        "App/Commented.xcconfig": f"AMAP_SDK_KEY = {FAKE} // see onboarding_doc_page",
        ".env.prod": f"GEMINI_API_KEY={FAKE} # rotate_every_quarter",
        "ci/x.yml": f"  AMAP_WEB_KEY: {FAKE} # from_the_amap_console",
        "App/B.xcodeproj/project.pbxproj": f"AMAP_SDK_KEY = {FAKE};",
        "App/C.xcodeproj/project.pbxproj": f"\t\t\t\tINFOPLIST_KEY_AMapApiKey = {FAKE};",
        "fixtures/capture.har": '{"headers": [{"name": "x-goog-api-key", "value": "' + FAKE + '"}]}',
        "fixtures/capture2.har": '{"headers": [{"value": "Bearer ' + FAKE + '", "name": "Authorization"}]}',
        "fixtures/url.jsonl": '{"url": "wss://host/ws?key=' + FAKE + '"}',
        "App/Google.swift": f'let k = "{FAKE_GOOGLE}"',
        "App/Long.plist": f"<key>AZURE_SPEECH_KEY</key>\n<string>{FAKE}</string>",
        "App/L.xcodeproj/xcshareddata/xcschemes/L.xcscheme":
            f'<EnvironmentVariable key = "AZURE_SPEECH_KEY" value = "{FAKE}">',
        "fixtures/long.har": '{"name": "azure_speech_key", "value": "' + FAKE + '"}',
        "App/Info.plist": f"<key>ZhipuKey</key>\n<string>{FAKE}</string>",
    }
    CLEAN = {
        "App/Keys.swift": 'enum K: String { case amapWebKey = "amap_web_key"; case gemini = "GEMINI_API_KEY_MISSING" }',
        "App/Ref.xcconfig": "AMAP_SDK_KEY = $(AMAP_SDK_KEY)",
        ".github/workflows/ok.yml": "env:\n  GEMINI_API_KEY: ${{ secrets.GEMINI_API_KEY }}\n",
        "App/Short.swift": 'let token = "abc"',
    }

    def test_each_planted_secret_fails(self) -> None:
        for rel, text in self.PLANTED.items():
            with self.subTest(rel=rel):
                tree = Tree()
                try:
                    tree.write(rel, text)
                    self.assertEqual(run(check_secrets.main, str(tree.root)), 1, rel)
                finally:
                    tree.close()

    def test_clean_references_pass(self) -> None:
        tree = Tree()
        try:
            for rel, text in self.CLEAN.items():
                tree.write(rel, text)
            self.assertEqual(check_secrets.scan(tree.root), [])
        finally:
            tree.close()

    def test_credential_key_names_are_scanned(self) -> None:
        self.assertIn("qianfan_key", check_secrets.NAME)
        self.assertIn("iflytek_app_id", check_secrets.NAME)

    def test_repository_is_clean(self) -> None:
        self.assertEqual(check_secrets.scan(REPO), [])


class ImportsGateTests(unittest.TestCase):
    PLANTED = {
        "access level": "public import UIKit",
        "backticks": "import `UIKit`",
        "attribute and access level": "@preconcurrency internal import AVFoundation",
        "after a URL string": 'let u = "https://example.com"; import UIKit',
        "after a string with a comment opener": 'let s = "/*"\nimport UIKit\nlet t = "*/"',
        "websocket factory call": "let t = session.webSocketTask(with: url)",
        "websocket implicit self": "extension URLSession { func f(u: URL) { _ = webSocketTask(with: u) } }",
        "websocket method reference": "let f = session.webSocketTask",
        "websocket backticked": "let t = session.`webSocketTask`(with: url)",
        "websocket type": "var t: URLSessionWebSocketTask?",
        "spi": "@_spi(Private) import UIKit",
    }
    CLEAN = {
        "import in a comment": "// import UIKit",
        "import in a nested block comment": "/* outer /* inner */ import UIKit */",
        "import in a string": 'let s = "import UIKit"',
        "import in a multiline string": 'let s = """\nimport UIKit\n"""',
        "import in a raw string": 'let s = #"import "UIKit" "#',
        "allowed": "public import Foundation\nimport NovaKit",
    }

    def check(self, code: str) -> int:
        tree = Tree()
        try:
            tree.write("Packages/NovaCore/Sources/NovaVoice/X.swift", code)
            return run(check_imports.main, str(tree.root))
        finally:
            tree.close()

    def test_each_bypass_fails(self) -> None:
        for name, code in self.PLANTED.items():
            with self.subTest(name=name):
                self.assertEqual(self.check(code), 1, name)

    def test_comments_and_strings_pass(self) -> None:
        for name, code in self.CLEAN.items():
            with self.subTest(name=name):
                self.assertEqual(self.check(code), 0, name)


class SenseVoiceRemovedGateTests(unittest.TestCase):
    """F-05a §16 row 7 (T-016n): no OfflineSenseVoice, MultilingualModelStore or 多语言识别 in Swift sources."""
    def check(self, code: str) -> int:
        tree = Tree()
        try:
            tree.write("App/NovaDrive/X.swift", code)
            return run(check_imports.main, str(tree.root))
        finally:
            tree.close()

    def test_each_planted_fails(self) -> None:
        for code in ("var c = SherpaOnnxOfflineSenseVoiceModelConfig()", "MultilingualModelStore.shared.start()",
                     'Toggle("多语言识别（中文 / English / 日本語）", isOn: $on)'):
            with self.subTest(code=code):
                self.assertEqual(self.check(code), 1, code)

    def test_removal_code_passes(self) -> None:
        self.assertEqual(self.check('enum SenseVoiceRemoval { static let folder = "sensevoice-2024-07-17" }'), 0)


class VoiceSourceRemovedGateTests(unittest.TestCase):
    """F-07 §18 row 26 (T-020e): no QwenSpeechClient, Revoicer, qwen_tts_host or VoiceSourceKind under App/ or
    Packages/, except the item 4 cleanup file and its test."""
    def check(self, path: str, text: str) -> int:
        tree = Tree()
        try:
            tree.write(path, text)
            return run(check_imports.main, str(tree.root))
        finally:
            tree.close()

    def test_each_planted_fails(self) -> None:
        for path, text in (("App/NovaDrive/X.swift", "let c = QwenSpeechClient(config: c)"),
                           ("Packages/NovaCore/Sources/NovaVoice/X.swift", "// the Revoicer speaks clauses"),
                           ("Packages/NovaCore/Sources/NovaVoice/X.swift", "var q = RevoicerQueue()"),
                           ("App/NovaDrive/X.swift", 'let h = "qwen_tts_host"'),
                           ("Packages/NovaCore/Tests/NovaVoiceTests/X.swift", "let k: VoiceSourceKind = .gemini"),
                           ("App/project.yml", "QWEN: qwen_tts_host")):
            with self.subTest(path=path, text=text):
                self.assertEqual(self.check(path, text), 1)

    def test_cleanup_and_clean_files_pass(self) -> None:
        self.assertEqual(self.check("Packages/NovaCore/Sources/NovaAgent/Settings/VoiceSourceRemoval.swift",
                                    'let keys = ["voice_source", "qwen_tts_host", "qwen_voice"]'), 0)
        self.assertEqual(self.check("Packages/NovaServices/Tests/NovaServicesTests/VoiceSourceRemovalTests.swift",
                                    'settings.set("h", for: "qwen_tts_host")'), 0)
        self.assertEqual(self.check("App/NovaDrive/X.swift", "let p = QwenRealtimeProvider() // revoicing off"), 0)

    def test_allowed_name_elsewhere_fails(self) -> None:
        self.assertEqual(self.check("App/NovaDrive/VoiceSourceRemoval.swift", 'let k = "qwen_tts_host"'), 1)


class AzureRemovedGateTests(unittest.TestCase):
    """F-07 §17 row 19 (T-020d): no `azure` in any case under App/ or Packages/, except the cleanup file and its test."""
    def check(self, path: str, text: str) -> int:
        tree = Tree()
        try:
            tree.write(path, text)
            return run(check_imports.main, str(tree.root))
        finally:
            tree.close()

    def test_each_planted_fails(self) -> None:
        for path, text in (("App/NovaDrive/X.swift", "let c = AzureSpeechClient()"),
                           ("Packages/NovaCore/Sources/NovaKit/X.swift", 'let k = "AZURE_TTS_AUTH"'),
                           ("App/NovaDrive/X.swift", "// in a comment: azure"),
                           ("App/project.yml", "AZURE_REGION: japaneast"),
                           ("Packages/NovaServices/Sources/NovaServices/Azure/Client.swift", "struct Client {}")):
            with self.subTest(path=path, text=text):
                self.assertEqual(self.check(path, text), 1)

    def test_cleanup_and_clean_files_pass(self) -> None:
        self.assertEqual(self.check("Packages/NovaCore/Sources/NovaAgent/Settings/RetiredVoiceSettings.swift",
                                    'enum RetiredVoiceSettings { static let doneKey = "azure_removed_done" }'), 0)
        self.assertEqual(self.check("Packages/NovaServices/Tests/NovaServicesTests/RetiredVoiceSettingsTests.swift",
                                    'let a = "azure_speech_key"'), 0)
        self.assertEqual(self.check("App/NovaDrive/X.swift", 'let q = QwenRealtimeProvider()'), 0)

    def test_build_output_is_skipped(self) -> None:
        self.assertEqual(self.check("Packages/NovaCore/.build/debug/x.swiftdeps", "AzureSpeechTuning"), 0)
        self.assertEqual(self.check("App/NovaDrive/SherpaModels/tokens.txt", "azure"), 0)

    def test_allowed_name_elsewhere_fails(self) -> None:
        for path in ("App/NovaDrive/RetiredVoiceSettings.swift",
                     "Packages/NovaServices/Sources/NovaServices/X/RetiredVoiceSettings.swift",
                     "Packages/NovaCore/Tests/NovaAgentTests/RetiredVoiceSettingsTests.swift"):
            with self.subTest(path=path):
                self.assertEqual(self.check(path, "let c = AzureSpeechClient()"), 1)


class PreviewLaneGateTests(unittest.TestCase):
    """F-13 §18 item 10 (T-032f): no scheduleBuffer, player node or node stop for the preview in NovaAudio."""
    PLANTED = {
        "scheduleBuffer on the preview": "preview.scheduleBuffer(b, at: nil, options: [])",
        "scheduleBuffer on an unknown node": "node?.scheduleBuffer(b)",
        "preview player node": "private let preview = AVAudioPlayerNode()",
        "typed preview node": "var previewNode: AVAudioPlayerNode",
        "new player node": "let song = AVAudioPlayerNode()",
        "preview stop": "preview.stop()",
        "preview reset": "previewNode?.reset()",
    }
    CLEAN = {
        "allowed nodes": "reply.scheduleBuffer(b)\nmedia.scheduleBuffer(b, at: nil, options: .loops)\nmedia.stop()\nreply.stop()",
        "allowed declarations": "private let cue = AVAudioPlayerNode()\nlet player = AVAudioPlayerNode()",
        "source node": "private let preview: AVAudioSourceNode\nengine.stop()",
        "in a comment": "// preview.stop() and preview.scheduleBuffer are gone",
    }

    def check(self, code: str, package: str = "NovaAudio") -> int:
        tree = Tree()
        try:
            tree.write(f"Packages/{package}/Sources/{package}/X.swift", code)
            return run(check_imports.main, str(tree.root))
        finally:
            tree.close()

    def test_each_planted_fails(self) -> None:
        for name, code in self.PLANTED.items():
            with self.subTest(name=name):
                self.assertEqual(self.check(code), 1, name)

    def test_clean_passes(self) -> None:
        for name, code in self.CLEAN.items():
            with self.subTest(name=name):
                self.assertEqual(self.check(code), 0, name)

    def test_other_packages_are_not_checked(self) -> None:
        self.assertEqual(self.check("preview.stop()", package="NovaServices"), 0)

    def test_repository_is_clean(self) -> None:
        self.assertEqual(run(check_imports.main), 0)


class SpecTraceGateTests(unittest.TestCase):
    def check(self, test_source: str, *ids: str) -> int:
        tree = Tree()
        try:
            tree.write("Packages/NovaCore/Tests/XTests/X.swift", test_source)
            return run(spec_trace.main, "--root", str(tree.root), *ids)
        finally:
            tree.close()

    def test_enabled_test_counts(self) -> None:
        self.assertEqual(self.check('@Test("F-04 gate opens") func a() {}', "F-04"), 0)
        self.assertEqual(self.check('@Test("F-04 x", .tags(.gate)) func a() {}', "F-04"), 0)

    def test_whole_tokens_only(self) -> None:
        self.assertEqual(self.check('@Test("F-10 x") func a() {}', "F-1"), 1)

    def test_commented_out_test_does_not_count(self) -> None:
        self.assertEqual(self.check('// @Test("F-04 gate opens") func a() {}', "F-04"), 1)
        self.assertEqual(self.check('/* @Test("F-04 gate opens") */ func a() {}', "F-04"), 1)

    def test_test_in_string_does_not_count(self) -> None:
        self.assertEqual(self.check('let s = """\n@Test("F-04 x")\n"""', "F-04"), 1)

    def test_disabled_test_does_not_count(self) -> None:
        self.assertEqual(self.check('@Test("F-04 x", .disabled()) func a() {}', "F-04"), 1)
        self.assertEqual(self.check('@Test("F-04 x", .disabled("flaky")) func a() {}', "F-04"), 1)


class KwsTokensGateTests(unittest.TestCase):
    """F-01 §14 row 1: the wake token lines and the stop phrases against the bundled KWS token list."""

    # F-27 §4 item 1 (T-096f): the lines live in the packs' phrases.json.
    WAKE = "specs/contracts/languages/zh/phrases.json"
    WAKE_EN = "specs/contracts/languages/en/phrases.json"
    VOCAB = "scripts/sherpa/kws-tokens.txt"
    VOCAB_EN = "scripts/sherpa/kws-en-tokens.txt"

    def check(self, wake: str | None = None, wake_en: str | None = None) -> int:
        tree = Tree()
        try:
            for rel in (self.WAKE, self.VOCAB, self.WAKE_EN, self.VOCAB_EN):
                tree.write(rel, (REPO / rel).read_text(encoding="utf-8"))
            if wake is not None:
                tree.write(self.WAKE, wake)
            if wake_en is not None:
                tree.write(self.WAKE_EN, wake_en)
            return run(check_kws_tokens.main, "--root", str(tree.root))
        finally:
            tree.close()

    def test_repository_wake_lines_pass(self) -> None:
        self.assertEqual(self.check(), 0)
        wake = json.loads((REPO / self.WAKE).read_text(encoding="utf-8"))
        self.assertEqual(len(wake["wake.kwsTokens"]), 2)
        self.assertEqual(len(wake["stop.kwsTokens"]), 7)

    def test_wake_token_not_in_list_fails(self) -> None:
        wake = (REPO / self.WAKE).read_text(encoding="utf-8").replace("n uò", "n nuo3", 1)
        self.assertEqual(self.check(wake), 1)

    def test_missing_wake_lines_fail(self) -> None:
        self.assertEqual(self.check("{}\n"), 1)

    def test_lines_and_texts_differ_in_count_fail(self) -> None:
        wake = json.loads((REPO / self.WAKE).read_text(encoding="utf-8"))
        wake["wake.forms"] = wake["wake.forms"][:1]
        self.assertEqual(self.check(json.dumps(wake, ensure_ascii=False)), 1)

    def test_t095d_row9_english_lines(self) -> None:
        """T-095d F-26 row 9: every token of the English wake and stop lines is in kws-en-tokens.txt."""
        wake_en = (REPO / self.WAKE_EN).read_text(encoding="utf-8")
        self.assertEqual(len(json.loads(wake_en)["stop.kwsTokens"]), 5)
        self.assertEqual(self.check(wake_en=wake_en.replace("▁NO V", "▁NOVA V", 1)), 1)
        # A Chinese token in an English line is not in the English vocabulary.
        self.assertEqual(self.check(wake_en=wake_en.replace("▁NO V", "uò V", 1)), 1)


if __name__ == "__main__":
    unittest.main()


GOOD_CI = (REPO / ".github" / "workflows" / "ci.yml").read_text(encoding="utf-8")
DISPATCH_LINUX = """name: x
on:
  workflow_dispatch:
jobs:
  a:
    runs-on: ubuntu-24.04
    steps:
      - run: true
"""


class RunnersGateTests(unittest.TestCase):
    """specs/ci-linux.md §6 rows 2-5."""

    def fails(self, text: str) -> bool:
        return bool(check_runners.check_text("w.yml", text))

    def test_macos_fails_dispatch_and_push(self) -> None:
        self.assertTrue(self.fails(DISPATCH_LINUX.replace("ubuntu-24.04", "macos-15")))
        self.assertTrue(self.fails(GOOD_CI.replace("runs-on: ubuntu-24.04", "runs-on: macos-15", 1)))

    def test_push_job_rules(self) -> None:
        cases = {
            "no timeout": GOOD_CI.replace("    timeout-minutes: 5\n", "", 1),
            "timeout 45": GOOD_CI.replace("timeout-minutes: 25", "timeout-minutes: 45"),
            "larger runner": GOOD_CI.replace("runs-on: ubuntu-24.04", "runs-on: ubuntu-latest-4-cores", 1),
            "no guard": GOOD_CI.replace("    if: github.event_name == 'workflow_dispatch' || github.event.repository.private == false\n", "", 1),
            "matrix": GOOD_CI.replace("    timeout-minutes: 5\n", "    timeout-minutes: 5\n    strategy:\n      matrix:\n        os: [a]\n", 1),
        }
        for name, text in cases.items():
            self.assertNotEqual(text, GOOD_CI, name)
            self.assertTrue(self.fails(text), name)

    def test_forbidden_everywhere(self) -> None:
        self.assertTrue(self.fails(DISPATCH_LINUX.replace("  workflow_dispatch:", "  schedule:\n    - cron: '0 0 * * *'")))
        self.assertTrue(self.fails(DISPATCH_LINUX.replace("  workflow_dispatch:", "  pull_request_target:")))
        self.assertTrue(self.fails(GOOD_CI.replace("permissions:\n  contents: read\n", "")))
        self.assertTrue(self.fails(DISPATCH_LINUX.replace("run: true", "run: echo ${{ secrets.X }}")))

    def test_trigger_forms_cannot_hide_a_push(self) -> None:
        windows = DISPATCH_LINUX.replace("ubuntu-24.04", "windows-latest")
        for on in ("on: push", "on: [push]", "on:\n  - pull_request", "'on':\n  'push':", "on: workflow_run",
                   "on:\n  issues:"):
            text = DISPATCH_LINUX.replace("on:\n  workflow_dispatch:", on)
            self.assertTrue(self.fails(text), on)
            self.assertTrue(self.fails(windows.replace("on:\n  workflow_dispatch:", on)), on)
        self.assertTrue(self.fails(DISPATCH_LINUX.replace("on:\n  workflow_dispatch:\n", "")))
        self.assertTrue(self.fails(DISPATCH_LINUX.replace("on:\n  workflow_dispatch:", "on: [workflow_dispatch,\n  push]")))
        self.assertTrue(self.fails(DISPATCH_LINUX + "on: push\n"))
        self.assertTrue(self.fails(DISPATCH_LINUX + "---\non: push\n"))

    def test_runner_must_be_plain_ubuntu_everywhere(self) -> None:
        for runner in ("${{ vars.R }}", "[self-hosted]", "windows-latest"):
            self.assertTrue(self.fails(DISPATCH_LINUX.replace("ubuntu-24.04", runner)), runner)

    def test_any_secrets_reference_fails(self) -> None:
        self.assertTrue(self.fails(DISPATCH_LINUX.replace("run: true", "run: echo ${{ secrets['T'] }}")))
        self.assertTrue(self.fails(DISPATCH_LINUX.replace("run: true", "run: echo ${{ toJSON(secrets) }}")))
        self.assertTrue(self.fails(DISPATCH_LINUX.replace("run: true", 'run: echo "#${{ secrets.T }}"')))

    def test_ci_and_dispatch_linux_pass(self) -> None:
        self.assertEqual(check_runners.check_text("ci.yml", GOOD_CI), [])
        self.assertEqual(check_runners.check_text("w.yml", DISPATCH_LINUX), [])
        self.assertEqual(check_runners.check(REPO), [])


class RunStaticTests(unittest.TestCase):
    """specs/ci-linux.md §6 row 1: run_static.sh holds the Python gates and run_all.sh calls it first."""

    def test_split(self) -> None:
        static = (GATES / "run_static.sh").read_text(encoding="utf-8")
        for gate in ("unittest discover", "check_runners.py", "check_imports.py", "check_secrets.py",
                     "check_kws_tokens.py", "ios_spec_check.py", "spec_trace.py"):
            self.assertIn(gate, static)
        self.assertNotIn("swift ", static)
        run_all = (GATES / "run_all.sh").read_text(encoding="utf-8")
        self.assertIn("run_static.sh", run_all)
        self.assertTrue(run_all.rstrip().endswith('echo "gates: PASS"'))
