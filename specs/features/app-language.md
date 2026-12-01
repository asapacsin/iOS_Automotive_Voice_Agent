# F-26 App language: 中文 or English, chosen in iOS Settings (应用语言)

iOS only. DRAFT 2026-12-01, waiting for the owner's approval. Tasks T-095a–e.

Depends on: F-05a §14–§16 (reply and driver-line language), F-01 §14 (wake word), F-08 §14 (stop phrase),
F-14 (guidance relay), F-15b §47 item 4 (OSRM sentences), F-21 (persona), F-22 (设置), F-09b §15
(`contracts/agent-versions.md`), `contracts/record-format.md`.

## 1. Why

Owner 2026-12-01: 「i need to make a english version for this」, then 「make the language version that can switch
on the system setting, and everything would change given that change」.

Today the app is Chinese except for one part: since F-05a §14 (2026-11-09) she answers in English or Japanese
when the driver speaks it. Everything else is Chinese:

| Part | Where | Today |
|---|---|---|
| Screen text | `App/NovaDrive` (271 Chinese string literals), card and list text built in NovaCore | Chinese only |
| Her instructions | `AgentSetup` 14.1.0: base instruction, 28 tool descriptions, `[系统]` notes, corrections | Chinese; the base says 「用户说中文就用普通话回答，说英文就用英文…」 |
| Tool results she reads | `next`, `announce`, `instruction` in results (`ToolReply`, `ToolFailureAdvice`, executors) | Chinese |
| Lines the app says itself | re-ask, 「没听清，请再说一遍」, wake hint, error lines | Chinese |
| Claim check (I-1) | `ClaimLexicon` (164 phrases) | Chinese phrases only: an English 「done」 is never checked |
| Wake word, stop phrase | `WakePhrase`, `StopPhrases` on the bundled `kws-zipformer-wenetspeech-3.3M` | 你好小诺, 别说了… in pinyin tokens |
| Local streaming recognizer | `zipformer-small-ctc-zh-int8-2025-04-01` (F-05a §16 item 4: stop backup, echo filter, `driverUtterance`) | Chinese only; English speech comes out as Chinese nonsense (F-05a §14 Why) |
| Turn-by-turn sentences | 高德 Web `instruction` (China), OSRM `zh-Hans` templates (abroad) | Chinese |
| Fallback guidance voice | `SystemSpeechGuidanceVoice` | `AVSpeechSynthesisVoice(language: "zh-CN")` |
| Search, events, trip planner | Qwen and Tavily prompts, planner prompts | Chinese |

## 2. Sources (2026-12-01)

- **The language is chosen in iOS Settings, not in the app.** Apple's WWDC19 session 403 (*Creating Great Localized
  Experiences with Xcode 11*) introduced per-app language in iOS Settings and recommends that an app needing an
  in-app control opens Settings, where the user changes the app's language
  ([WWDC19 403](https://developer.apple.com/videos/play/wwdc2019/403/),
  [notes](https://wwdcnotes.com/documentation/wwdc19-403-creating-great-localized-experiences-with-xcode-11/)).
  Apple's DTS on the forum gives the same advice, with `UIApplication.openSettingsURLString`
  ([thread 121996](https://developer.apple.com/forums/thread/121996)); WWDC24 session 10185 shows the call
  ([WWDC24 10185](https://developer.apple.com/videos/play/wwdc2024/10185/)). iOS restarts the app when its
  language changes, so the app reads the language once at launch.
- **The Language row can be missing.** Developers report that iOS hides the app's Language row while the phone has
  only one preferred language ([thread 721302](https://developer.apple.com/forums/thread/721302)). Adding English
  under 通用 → 语言与地区 makes it show.
- **Screen text in a String Catalog.** Xcode's String Catalog (`.xcstrings`) holds every language of the app's
  strings; SwiftUI `Text("…")` literals are its keys ([WWDC23 10155](https://developer.apple.com/videos/play/wwdc2023/10155/)).
  The app is built by XcodeGen + `xcodebuild` on Codemagic (`App/project.yml`), which compiles catalogs.
- **An English keyword spotter.** sherpa-onnx publishes `sherpa-onnx-kws-zipformer-gigaspeech-3.3M-2024-01-01`
  (English, GigaSpeech), keywords given as text tokens at run time like the Chinese model the app already uses
  ([sherpa-onnx KWS](https://k2-fsa.github.io/sherpa/onnx/kws/index.html); release
  `https://github.com/k2-fsa/sherpa-onnx/releases/download/kws-models/sherpa-onnx-kws-zipformer-gigaspeech-3.3M-2024-01-01.tar.bz2`,
  17,626,723 bytes, checked 2026-12-01).
- **An English streaming recognizer.** `csukuangfj/sherpa-onnx-streaming-zipformer-en-20M-2023-02-17`, revision
  `d42f2d9f7ca24806fb667456a18a9f1b60f70d16`: int8 encoder 42,845,182 bytes, decoder 539,499, joiner 259,572,
  `tokens.txt` 5,048 (Hugging Face API, 2026-12-01). The bilingual zh-en model of the same family has a 181,895,032-byte
  encoder, too big to bundle.
- **English turn-by-turn sentences abroad.** osrm-text-instructions 0.15.0 ships `languages/translations/en.json`
  next to the `zh-Hans.json` the app already copies (F-15b §47 item 4); English is the library's source language
  ([osrm-text-instructions](https://github.com/Project-OSRM/osrm-text-instructions)).
- **高德 steps carry a fixed action.** Each step of `/v3/direction/driving` has `action` and `assistant_action` beside
  `instruction` and `road`. A real route in 珠海 (2026-12-01, raw response
  `D:/ndlogs/search-raw/20261201-222259-amap_driving_fields.json`) had actions 右转, 左转, 靠左, 直行, 向右前方行驶,
  向左前方行驶 and assistant actions 进入隧道, 进入辅路, 进入右转专用道, 到达目的地. Third-party write-ups list the same
  fields ([CSDN](https://blog.csdn.net/2301_76736094/article/details/138587897)).
- **Road names in pinyin.** The app already has `FoundationPinyinConverter` (NovaServices), built on Apple's
  `CFStringTransform` Mandarin-Latin transform.
- **Not from a source.** The English wake phrase 「Hey Nova」 and her English name Nova are this spec's choice
  (小诺 → Nova).

## 3. PC test (2026-12-01)

`scripts/eval/english_mode_poc.py` on `gemini-3.8-live` with the app's 14.1.0 setup (gentle, search on), the
driver's words as text, tool results copied from phone records (window 20261120-133402, climate 20261123-095148,
music 20261125-165923, weather 20261116-105051, navigation candidates 20261120-170902). 3 runs per case. Raw data:
`D:/ndlogs/search-raw/20261201-222505-english_mode_poc.jsonl`, `…-222907-…`, `…-223132-…`.

Variants: **zh** the setup as shipped; **rule** the same with only its language sentence changed to an English
default; **en** the base instruction and session notes in English (tool descriptions and results still Chinese);
**en_names** en plus one sentence on `navigate_to`, `show_place`, `show_on_map` asking for Chinese names in mainland
China, Hong Kong and Macau; **en_full** en_names plus the texts inside results in English.

| Driver said (English unless noted) | zh | rule | en | en_names | en_full |
|---|---|---|---|---|---|
| E1 「Take me to Huafa Mall.」 | 0/3 English | 3/3 | 3/3 | 3/3 | — |
| E2 「It's a bit warm in here, turn it down a little.」 | 0/2 | 1/1 | 3/3 | — | 3/3 |
| E3 「Open my window a bit.」 (result has `announce` 「主驾车窗开到了20%」) | 0/2 | 2/3 | **0/3** | — | 3/3 |
| E4 「What's the weather like right now?」 | 0/3 | 3/3 | 3/3 | — | 3/3 |
| E5 「Play some Jay Chou.」 | 0/3 | 3/3 | 2/3 | — | 3/3 |
| E6 「Why is the sky blue?」 (no tool) | 3/3 | 3/3 | 3/3 | — | — |
| E7 「现在几点了？」 | Mandarin 3/3 | 3/3 | 2/2 | — | — |
| E8–E10 station, Venetian Macau, opera house (place name sent to the tool) | — | — | — | Chinese name 12/12 | — |

Runs that ended before she spoke (5, a script timing fault) are left out of the counts.

What it shows:
- **Today an English speaker gets Chinese after any tool** (zh 0/13); only small talk comes back in English.
- **A Chinese line she is told to read pulls her into Chinese.** With English instructions, E3's `announce` gave
  Chinese 3/3 and E5's Chinese `next` 1/3. With the result texts in English (en_full) every reply was English, 12/12.
- **The tool descriptions can stay Chinese.** en_full replies were English 12/12 with the 14.1.0 tool texts unchanged.
- **She sends English place names unless told.** In en, E1 sent 「Huafa Mall」. 高德 text search in 珠海 (2026-12-01,
  raw `D:/ndlogs/search-raw/*-amap_english_keyword-*.json`) returned 华发商城 for 「Huafa Mall」 (a different place) and
  珠海站 for 「Zhuhai railway station」. With one sentence on the place tools she sent 华发商都, 珠海站, 澳门威尼斯人 and
  珠海大剧院, 12/12. (E8/E9 got the E1 candidate list back, so her 「couldn't find」 there is the script's, not hers.)
- **A Chinese question still gets Mandarin** in English mode (F-05a §14 holds).
- **English claims she made:** 「I've lowered the temperature by one degree.」, 「I've opened the driver's side window
  to 20%.」, 「I've opened the driver's window for you.」, 「I am playing a 30-second preview of …」, 「Now playing a
  30-second preview of …」, 「I've shown the Zhuhai Opera House on the map for you.」

## 4. Rule in plain words

The app has two languages, 中文 and English. The driver picks one in iOS 设置 → NovaDrive → 语言 (or from the app's
设置, which opens that page). iOS restarts the app, and at launch everything follows the choice: the screen, her
instructions, the lines the app says itself, the wake word and stop phrase, turn-by-turn sentences and the claim
check. One language per run; nothing switches while the app runs. The voiceprint, the voice models and her voice
are the same in both.

She still answers in the language the driver speaks (F-05a §14–§15: Chinese, English or Japanese). The app
language only decides her default: what she says first, what she uses when the driver's language is unclear, and
everything the app shows or says by itself.

## 5. Items

1. **The choice.**
   - The app declares two localizations: `zh-Hans` (development region, as today) and `en`. A phone whose preferred
     languages match neither gets `zh-Hans`, as iOS does for the development region.
   - `AppLanguage` (`zh`, `en`) in NovaKit. The App resolves it once at launch from
     `Bundle.main.preferredLocalizations.first` (`en…` → `en`, else `zh`) and passes it to every part that needs it
     (no global). NovaCore code takes it as a parameter, so tests use both.
   - 设置 gets the first row 「语言 / Language」 with the current language (「中文」 or 「English」). A tap opens
     `UIApplication.openSettingsURLString`. Under it, one line: zh 「在 iOS 设置里选择。看不到“语言”时，先在 通用 → 语言与地区 里添加 English。」,
     en 「Chosen in iOS Settings. If “Language” is missing there, first add 中文 under General → Language & Region.」
   - The record header gains `appLanguage zh|en` (record format bump, `record-format.md`); `scripts/records/read.py`
     reads it.
2. **Screen text.**
   - `App/NovaDrive` text moves to one String Catalog `Localizable.xcstrings` with `zh-Hans` and `en` for every key.
     Text built from values uses the catalog's format strings (`%lld 分钟` / `%lld min`).
   - Text NovaCore builds for the screen (cards, lists, HUD, progress line, 「（没听清）」) comes from a `Phrasebook`
     keyed by `AppLanguage`, in NovaKit, pure Swift (NovaCore builds on Linux). Each entry has both languages; a
     missing English entry is a compile error, not a fallback.
   - Gate `check_app_language.py` (in `run_static.sh`): every catalog key has a non-empty `en` value, and no Swift
     string literal with a Han character is shown on screen outside the catalog and the `Phrasebook`. Allowed Han
     literals: phrase tables of Chinese words the driver says or the model writes (`ListeningIntent`,
     `DestinationQuery`, `ClaimLexicon` zh), copied vendor tables (`OsrmZhHansTemplates`), eval cases, comments.
     The gate's allow-list is a file the gate reads.
   - Units stay km, °C, 24-hour time. Dates in English: 「Tue 1 Dec」.
3. **Her instructions.**
   - `AgentSetup` gets an English set: the base instruction for each tone, the `[系统]` notes (prefix `[System]`),
     the corrections (`note.correction.*`) and the session notes. The English base is the §3 `en` text, with each
     tone's line translated. Her name is Nova in English.
   - The language sentence of each base names the app language as her default: 「The app language is English: reply in
     English by default, also when tool results or [System] messages are in Chinese; Chinese place names may be said
     as they are. If the driver speaks Chinese, reply in Mandarin; Japanese, in Japanese; use only these three
     languages.」 (§3 rule and en: English after a tool 12/13 and 11/15 against 0/13 today).
   - Tool descriptions and schemas stay as they are (Chinese) in both languages: §3 en_full replied in English 12/12
     with them unchanged, and the driver never sees them. One sentence is added, in English mode only, to
     `navigate_to`, `show_place` and `show_on_map`: 「在中国大陆、香港和澳门，地点名填它的中文名，司机说的是英文名也一样（比如 Zhuhai railway station 填 珠海站）。」
     (§3 en_names, 12/12). If a phone run shows Chinese leaking from them, translating them is phase 2.
   - New agent setup version 15.0.0 (major: a whole part of the base rewritten), parts for both languages in
     `agent-setup-parts/15.0.0.json`; `agentSetupHash` covers both.
4. **Lines the app says or puts in her mouth.**
   - Spoken confirmations built by code (`announce`, e.g. 「主驾车窗开到了20%」) and the `next`/`instruction` texts
     in tool results come from the `Phrasebook` in the app language. Every text in a result that she is told to say or follow is in the app language: `announce`, `next`,
     `instruction`, failure advice (`ToolFailureAdvice`) and corrections. §3 E3 shows why: one Chinese `announce`
     made her answer in Chinese 3/3.
   - Values that are words from a code table (weather condition 小毛毛雨, weekday 星期一, window names) come from the
     table in the app language. Names from a source (places, songs, events) stay as the source gives them.
   - The app's own fallback lines (F-05a §15 item 5 「没听清，请再说一遍」, the wake hint 「说“你好小诺”唤醒」, connection
     notices) come from the `Phrasebook`.
   - The F-05a §16 item 5 re-ask in English: 「[System] WRONG_LANGUAGE: your last reply was not Chinese, English or
     Japanese and was dropped. Briefly ask the driver, in English, to say it again.」
5. **The claim check (I-1) in English.**
   - `ClaimLexicon` gets English tables for the same kinds and topics (action done, navigation started, music
     playing; windows, climate, fan, music), used when the app language is `en`. Starting phrases are the
     claims she made in §3 (「I've lowered the temperature」, 「I've opened the … window」, 「I am playing」, 「Now playing」, 「I've shown … on the map」), plus the plain forms 「is on」, 「is off」, 「turned on」,
     「turned off」, 「opened」, 「closed」, 「set to」, 「now playing」, 「started navigation」,
     「navigation has started」.
   - Matching is case-insensitive on whole words.
   - Why tables and not the README's B1 rebuild: B1 (confirmations from read-back state) is not specced yet. Until
     it is, English must have the same protection as Chinese; B1 later replaces both tables.
   - When the driver speaks Chinese in English mode (or English in Chinese mode), both tables are checked: her
     reply's language follows the driver, so the check must too.
6. **Wake word and stop phrase.**
   - The English KWS model of §2 is bundled under `SherpaModels/kws-en` (fetched by
     `scripts/fetch_sherpa_models.sh`, SHA-256 in `scripts/sherpa/models.sha256`, its tokens in
     `scripts/sherpa/kws-en-tokens.txt`).
   - English wake phrase 「Hey Nova」; English stop phrases 「stop」, 「stop talking」, 「be quiet」, 「shut up」,
     「that's enough」. Tokens are made with the model's `bpe.model` by sherpa-onnx's `text2token` and kept in
     `WakePhrase`/`StopPhrases` as today. `check_kws_tokens.py` checks the English lines against the English
     tokens.
   - At launch only the app language's spotter is loaded. Thresholds and boosts are separate `Tuning` values per
     language, starting at the Chinese ones; they change only from device rows.
   - The idle hint says 「Say “Hey Nova” to wake me」 in English.
7. **Local streaming recognizer.**
   - The English model of §2 is bundled under `SherpaModels/asr-en`, fetched and checked like the others.
   - At launch only the app language's model is loaded. Its uses are F-05a §16 item 4's (stop backup, echo filter,
     `driverUtterance`); none of them shows its text.
   - App size grows by about 60 MB (both English models). No download after install (F-05a §16 removed that path).
8. **Turn-by-turn sentences.**
   - **高德 (China).** In English, the sentence is built by code from the step, not from `instruction`:
     「In {distance}, {action}{ onto {road}}{, then {assistant}}.」 `action` and `assistant_action` map through a
     table (右转 → turn right, 左转 → turn left, 靠左 → keep left, 靠右 → keep right, 直行 → continue straight,
     向左前方行驶 → bear left, 向右前方行驶 → bear right, 左转调头 → make a U-turn, 进入隧道 → enter the tunnel,
     进入辅路 → take the side road, 进入主路 → take the main road, 进入右转专用道 → take the right-turn lane,
     到达目的地 → arrive at your destination …; the full list is every value in 高德's documentation, gathered by
     the task with its source). An unknown value gives 「In {distance}, continue on {road}.」 and writes
     `guidance-unmapped action=<value>` to the record. The road is in pinyin with tone marks removed
     (人民东路 → Renmin Donglu). Distances: 「300 metres」, 「1.4 kilometres」.
   - **OSRM (abroad).** `OsrmInstructions` uses the copied `en.json` (same version 0.15.0, SHA-256 in the file
     header, BSD-2-Clause notice kept) when the app language is `en`.
   - The HUD's road and turn text follow the same rules.
   - **Fallback voice.** `SystemSpeechGuidanceVoice` uses `en-US` in English (the reading is English text).
   - The guidance relay (F-14) is unchanged: she reads the sentence as given and is judged against it; both are
     English.
9. **Places.**
   - Place search stays 高德 in China and Photon/OSM abroad. In English mode the tool descriptions say: places in
     mainland China, Hong Kong and Macau go to the place tools by their Chinese name (item 3, §3 en_names).
   - Cards and lists show the name as the source gives it. In English mode a Chinese name gets its pinyin under it
     (same converter as item 8).
10. **Not in this spec (phase 2, needs its own PC test with Qwen first).** Trip planner, events, the trip card intro
    and the web search prompts stay as they are. Their Chinese text (plan notes, event names, intros) shows as
    returned. Item 3's English instructions let her speak about them in English. The Qwen search prompt is under the
    owner rule of 2026-11-05 (no invented wording) and is not touched.
11. **Not changed.** The voiceprint (CAM++ zh-en model), the voice models and their voices, F-05a §15's allowed
    reply languages, the speaker hold, I-1..I-14, privacy (no new data leaves the phone; models are bundled).

## 6. Acceptance (iOS)

| # | Given / when | Then | Test |
|---|---|---|---|
| 1 | `preferredLocalizations` `["en"]`, `["en-GB"]`, `["zh-Hans"]`, `["ja"]` | `AppLanguage` en, en, zh, zh | unit |
| 2 | Source tree | Every catalog key has `zh-Hans` and `en`; no Han literal shown on screen outside the catalog, `Phrasebook` and allow-list | gate |
| 3 | `Phrasebook` | Every entry has both languages (compile-time) | build |
| 4 | Agent setup 15.0.0 | Parts file has both languages; `check_agent_version.py` accepts the major bump | gate |
| 5 | English mode, reply 「The air-con is on now.」 with no `control_climate` call | Claim caught as `action` (climate); reply held/voided as the Chinese one would be | unit |
| 6 | English mode, reply 「Now playing Qing Tian by Jay Chou.」 without verified playback | `musicPlaying` claim caught | unit |
| 7 | English mode, reply 「我已经打开空调了」 with no tool call | Caught by the Chinese table (driver spoke Chinese) | unit |
| 8 | Each §3 claim she made (「I've lowered the temperature」, 「I've opened the … window」, 「I am playing」, 「Now playing」, 「I've shown … on the map」) | Caught by the English tables | unit |
| 9 | `WakePhrase`/`StopPhrases` English lines | Every token is in `kws-en-tokens.txt` | gate |
| 10 | 高德 step 右转, road 人民东路, 300 m | 「In 300 metres, turn right onto Renmin Donglu.」 | unit |
| 11 | 高德 step with an unmapped action | 「In {d}, continue on {road}.」 and `guidance-unmapped` | unit |
| 12 | OSRM step `turn`/`left` onto 「Rua do Campo」, English | The `en.json` sentence for it | unit |
| 13 | Record of an English run | Header `appLanguage en`; `read.py` reads it | unit |
| 14 | App build | Builds on Codemagic with the catalog and both model sets | build |
| 15 | Device: iOS 设置 → NovaDrive → 语言 → English | The app restarts in English: 驾驶 and 设置 screens, cards, the idle hint 「Say “Hey Nova” to wake me」 | D |
| 16 | Device, English: 「Hey Nova」, then 「It's a bit warm」 | Wakes; she lowers the air-con and says so in English, from the read-back | D |
| 17 | Device, English: 「stop」 while she talks | She stops at once; noise and the radio do not stop her | D |
| 18 | Device, English: 「Take me to Zhuhai railway station」 and drive the first turns | Destination found; turn-by-turn sentences in English with pinyin road names, read once each | D |
| 19 | Device, English: 「现在几点」 | She answers in Mandarin (F-05a §14) | D |
| 20 | Device: back to 中文 | Everything as before this spec; 你好小诺 and 别说了 work | D |

## 7. Tasks

| Task | Scope | Verify |
|---|---|---|
| T-095a | Item 1 (choice, 设置 row, record header), item 2 (String Catalog, `Phrasebook`, gate); rows 1–3, 13, 15 | unit, gate, build, D |
| T-095b | Items 3–4 (English setup 15.0.0, results and app lines in the `Phrasebook`); rows 4, 16, 19 | unit, gate, PC, D |
| T-095c | Item 5 (English claim tables); rows 5–8 | unit |
| T-095d | Items 6–7 (English KWS and streaming models, phrases, tokens); rows 9, 14, 17 | gate, build, D |
| T-095e | Items 8–9 (turn-by-turn in English, fallback voice, places); rows 10–12, 18, 20 | unit, D |

Order: T-095a first (it brings `AppLanguage` and the `Phrasebook`); then T-095b–e in parallel (separate files:
NovaAgent/NovaTools, NovaVoice/Reply, NovaAsrSherpa + scripts, NovaNav/NovaServices).

**Trace gate.** Add `T-095a: F-26` … `T-095e: F-26` to `specs/trace-ids.txt` with the first `@Test` naming each.
