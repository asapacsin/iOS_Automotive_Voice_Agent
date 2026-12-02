# F-27 Language packs: every word the app uses comes from the pack of the chosen language

iOS only. APPROVED 2026-12-02 (owner: "let's try then push that to remote"); tasks T-096a–h. Builds on F-26 §9
(one app language, English by default, chosen in the app). Replaces how F-26 §5 items 2–5 and 10 add English (an
`if language == .en` next to each Chinese sentence).

## 1. Why

Owner 2026-12-02, after the English phone test: 「your app so call english version is not actually english version
… if you using the english version you use the word that spec on those english path … your current architecture just
hard core rather than already plan for multi language」.

Today every sentence is a Chinese string literal written where it is used, and English was added by a branch next to
some of them. A scan of the Swift sources (tests excluded, main `d2185d8`) finds 2,289 literals with Chinese
characters in 97 files; nothing reports the ones with no English branch. On the phone (records
`6c4ce26/20261202-135609`, `-153712`) that gave: tool texts naming her 小诺 sent to the English session, her first
reply in Chinese, a weather failure handed to her as `{"what":"天气"}`.

## 2. The design in plain words

- **One switch.** The app language (F-26 §9) is read once at launch. Nothing else decides the language.
- **One pack per language.** A pack is one folder that holds every word the app uses in that language: what the
  driver sees and hears, everything the voice model reads, every prompt sent to another model, the words the driver
  says, and the language settings of the services (speech models, voice, map options).
- **Code has no words.** Code asks the active pack for a text by its id. A sentence cannot be written in code, so it
  cannot be left in one language.
- **Every pack has the same ids.** A pack missing an id, or with a different set of `{placeholders}`, fails the
  build. A new language is a new folder.

## 3. The pack

1. **Where.** `specs/contracts/languages/<code>/` with `<code>` = `en` or `zh`. Specs own the wording, as they own
   the agent setup today.

   | File | Holds | Example id → en |
   |---|---|---|
   | `pack.json` | Code, name, BCP-47 tag, reply language, languages also understood (en: `["zh"]`, zh: `["en", "ja"]`) | — |
   | `screen.json` | Every text on screen: buttons, titles, settings rows, alerts, cards, HUD, lists | `settings.language` → 「Language」 |
   | `agent.json` | Her base instruction for each tone, her name, `[System]` notes, corrections | `note.tripState` → 「[System] Saved trip: {days} days from {start}. … No reply needed.」 |
   | `tools.json` | Each tool's description and each schema field description | `tool.endConversation.description` → 「End the conversation; Nova goes on standby ("Hey Nova" wakes her).」 |
   | `results.json` | Every text inside a tool result: `next`, failure advice, `facts` labels, `what` | `result.navigation.cancelled.next` → 「Say: OK, cancelled.」; `fact.what.weather` → 「weather」 |
   | `spoken.json` | Lines the app speaks itself: wait cues, fallback lines, permission lines | `spoken.didNotCatch` → 「Sorry, I didn't catch that. Please say it again.」 |
   | `prompts/<name>.txt` | Whole prompts to other models: trip planner, event search, event extraction, vision question, card intro, web search | `prompts/trip-planner.txt` |
   | `phrases.json` | Words the driver says, matched by code: wake, stop, listening intents, claim words, place-query fillers, dates. Written for that language, not translated | `phrase.stop` → `["stop", "stop talking", "be quiet", …]` |
   | `services.json` | Speech models (KWS, streaming ASR), her voice, map and search options, route sentence templates, date and number formats | `amap.language` → `en`; `photon.lang` → `en`; `osrm.templates` → `en.json` |

2. **Ids** are dotted names, the same in every pack. Placeholders are `{name}`; each id has the same set in every pack.
3. **Chinese in the English pack** is allowed only in an entry marked `"han": "<reason>"` (for example a tool text
   telling the model to search 高德 by the Chinese map name, with one example name). The build check lists them.

## 4. How the app uses it

1. **Generated, not parsed at run time.** `scripts/codegen/language_packs.py` reads all packs and writes
   `Packages/NovaCore/Sources/NovaKit/LanguagePack+Generated.swift`: one `LanguagePack` value per language with a
   typed property or function per id (`pack.result.navigationCancelled.next`,
   `pack.note.tripState(days:start:…)`). Pure Swift, so NovaCore still builds on Linux. It also writes
   `App/NovaDrive/Localizable.xcstrings` and `InfoPlist.xcstrings` from `screen.json` (they are no longer edited by
   hand), the agent setup parts file, and the KWS token lines from `phrases.json`.
2. **One pack per run.** At launch the app picks `LanguagePack.en` or `.zh` (F-26 §9) and passes it to every part that
   makes text: executors, note builders, prompt builders, the agent setup, the screens. A part that needs a word takes
   the pack in its initialiser; there is no global.
3. **Understanding stays wider than speaking.** The phrase lists of every language in `alsoUnderstands` are loaded
   too, so in English mode 「别说了」 still stops her and a Chinese request is still understood. She answers in the pack's
   reply language unless the driver spoke another allowed language.
4. **Place names carry two forms.** `PlaceName { display, search }`. `display` comes from the source in the pack's
   language (高德 `language=en`, Photon `lang=en`, pinyin as the last resort). `search` is what the map needs (the
   Chinese map name in mainland China, Hong Kong and Macau). Results and screens show `display`; lookups use `search`;
   a `display` sent back by the model maps to its place. `search` is data, not a pack text.
5. **Model output is checked against the pack's reply language.** Her reply with Chinese characters in English mode,
   when the driver's words had none, is blocked and re-asked in English. Shown fields from the planner, events and
   vision models with Chinese characters in English mode go back to that model once with the reason.
   *Implementation note (T-096d fix, 2026-12-02): event fields are exempt from the re-ask.* An event's title stays as
   the source gives it (F-26 §5 item 10: the planner writes 「event 的 title 照活动表原样写」; F-15b §66 links a trip stop
   to its event by that title), so asking for it in English would break the link. The other shown event fields are
   the venue and its city (F-18 §46 item 6: quoted word for word from a source, and code checks the quote) and the
   source's dates text (code checks it against the start and end dates); a model rewrite would fail those checks, so they are exempt for the
   same reason. The event prompts (`prompt.eventsExtract`, `eventsExtractShape`, `eventsTavilyShape`, `eventsFacts`,
   `eventsPoster`) are in `prompts/` and are the same English text in both packs. **Open question for the owner:**
   in English mode, should event titles and venues get an English display form (e.g. a second `name_en` field next
   to the source title, used only for showing), or stay as the source gives them?

## 5. Build checks (code, not prompt; I-11)

1. **Pack check** (in the generator, run by `run_static.sh`): same ids in every pack, same placeholders per id, no
   empty entry, Chinese in `en` only in entries marked `"han"`.
2. **No words in code:** `check_language_packs.py` fails on a Swift string literal with a Chinese character outside
   generated files, `Eval/` and developer screens. Until the move (§6) is done it reads an allow-list of files that
   may only shrink.
3. **English sweep test:** builds every tool result, note, prompt and spoken line with fixtures using
   `LanguagePack.en`; fails on any Chinese character outside `"han"` entries and `PlaceName.search`.
4. **Record line** `han-out kind=<screen|model|prompt> id=<id>` when English mode still sends Chinese (from a dynamic
   value); `scripts/records/read.py` counts them.
5. **PC replay before an English build:** the English agent setup on Gemini with fixed driver turns (greeting,
   navigate, weather, trip, events, a failed tool), 5 runs each, 0 Chinese replies. About 150 Gemini calls.

**Implementation notes (T-096a, 2026-12-02): the pack contract T-096b-g follow.**
1. **Files.** `specs/contracts/languages/<code>/pack.json` plus one JSON file per area (`screen.json`, `agent.json`,
   `tools.json`, `results.json`, `spoken.json`, `phrases.json`, `services.json`) and `prompts/<name>.txt`. An area file
   is an object id → entry; an entry is a text, a list of texts (phrases), or `{"text": …, "han": "<reason>"}`. Each
   task adds its own area file to both packs; the generator merges every file it finds. A prompt text file has no
   room for a `"han"` mark, so `prompts/han.json` (optional, T-096d) holds them: `{"<file name without .txt>":
   "<reason>"}`; a name with no `prompts/<name>.txt` fails the pack check. In `en` it marks the trip-planner prompts
   (F-26 §5 item 10: the planner is prompted in Chinese until the §3b PC test).
2. **Ids.** Dotted lowerCamel, two segments or more. The first segment is the namespace and belongs to one area file
   (two files using one namespace fail), so parallel areas cannot collide; an id lives in one file. A prompt's id is
   `prompt.<file name in lowerCamel>` (`trip-planner.txt` → `prompt.tripPlanner`; one trailing line feed dropped).
   `en` is the reference pack: every other pack has exactly its ids, the same shape (text or list) and placeholders.
3. **Swift.** `scripts/codegen/language_packs.py` writes one file, `LanguagePack+Generated.swift` (sorted, so two areas
   added in parallel merge; on a conflict in it, regenerate). `pack.<namespace>.<member>`; three or more segments put
   the middle ones in a nested group (`result.navigation.cancelled.next` → `pack.result.navigationCancelled.next`). A
   text with `{placeholders}` is a function with `String` parameters in alphabetical order
   (`pack.note.tripState(days:start:)`); a list is `[String]`. Values are filled in one pass. `LanguagePack.of(_:)`
   maps `AppLanguage` to its pack; `LanguagePack.all`, `.named(code)` list the folders (row 12).
4. **Checks.** `run_static.sh` runs `language_packs.py --check` (§5 item 1, and the generated file must be current)
   and `check_language_packs.py` (§5 item 2). Its allow-list `scripts/gates/language_packs_allow.txt` holds
   `<path>  <count>`: a listed file may keep at most that many Chinese literals (a cap, not an exact count, so parallel
   moves need not edit one line); `--tighten` lowers the caps. Tests, `Eval/`, `*Generated.swift` and the four
   developer screens (AudioSpike, ComfortEval, Recorder, UITestDrive) are out of scope. Han in a pack is checked for
   every pack whose `replyLanguage` is not `zh`.
5. **Sweep.** `LanguagePackTests.row3` renders every text and list of `LanguagePack.en` with fixture values; a moved
   area is swept with no test change. Builders that take the pack (T-096b-d) sweep their fixture outputs in their own
   module's tests with `LanguagePack.hasHan` (NovaKitTests cannot import the other modules).
6. **han-out.** `LanguagePack.leaksHan(_:)` and `RecordEvent.hanOut(kind:id:)` (record format 22) exist; each area
   records it where it sends a dynamic value.

## 6. Moving today's code into the packs

Each task moves one kind of text into the packs and removes those files from the allow-list.

| Task | Moves | Today |
|---|---|---|
| T-096a | Pack format, both packs started, generator, pack check, no-words gate with allow-list, sweep test, `han-out` | new |
| T-096b | `agent.json`, `tools.json`: base instructions, notes, corrections, tool texts (`SpeakingStyle`, `ToolCatalog`, `ToolCatalog+Generated`, `ContextNote`, `TripPlanJSON`, `DriverTurnPipeline`); agent setup 16.0.0 from the packs | about 6,500 Chinese characters |
| T-096c | `results.json`, `spoken.json`: tool results, failure advice, spoken lines (`ToolFailureAdvice+Generated`, `ToolReply`, executors' `next`, `NavigationController`, `VehicleToolHandlers`, `ForecastWeather`, `TripChecks`, `WaitCues`, `PermissionCoordinator`) | about 5,200 |
| T-096d | `prompts/`: trip planner, event search and extraction, vision, card intro, with the output check (§4 item 5) | about 1,300 |
| T-096e | `screen.json`: the String Catalog and the `Phrasebook` become generated (`SettingsView`, `DriveView`, `TripCardsView`, `SpeakerProfile`, `SpeakerLock`…) | about 4,100 |
| T-096f | `phrases.json`, `services.json`: wake/stop/intent/claim lists, speech models, voice, map options, route templates, formats | about 1,500 |
| T-096g | `PlaceName` display/search through the search, trip and show tools | — |
| T-096h | Reply-language block (§4 item 5) and the PC replay set | — |

Order: T-096a, then T-096b and T-096c (what she reads and says), then T-096d to T-096h in any order. When T-096f is done the
allow-list is empty and the gate is strict.

## 7. Acceptance (iOS)

| # | Given / when | Then | Test |
|---|---|---|---|
| 1 | An id in `zh` and not in `en`, or a different placeholder | Generator fails, build fails | gate |
| 2 | A Swift literal with a Chinese character outside generated, eval and dev files | `check_language_packs.py` fails | gate |
| 3 | English sweep: every tool result, note, prompt and spoken line | No Chinese character outside `"han"` entries and `PlaceName.search` | unit |
| 4 | Agent setup English parts | Built from the `en` pack; Chinese only in `"han"` entries | gate |
| 5 | PC replay, English setup, greeting / navigate / weather / trip / events / failed tool, 5 runs each | 0 replies with Chinese characters | PC |
| 6 | English mode, 「Hello Nova」, her reply in Chinese | Blocked; she asks again in English | unit |
| 7 | English mode, 「别说了」 while she talks; 「现在几点」 | She stops; she answers in Mandarin | unit, D |
| 8 | English mode, weather lookup fails | Result `"what": "weather"`, English advice; she says it in English | unit, D |
| 9 | English mode, 「Plan a day in Macau」 | English planner prompt; English card titles and notes; places found by their Chinese map names | PC, D |
| 10 | Device, English, a full drive: wake, navigate, weather, trip, events, stop | No Chinese on screen or in her voice; 0 `han-out` lines | D |
| 11 | Device, 中文 | Everything as before | D |
| 12 | A third pack folder copied from `en` with every entry filled | Builds; the app can run in it (adding a language needs no code change) | build |

## 8. Owner decisions

1. Texts move out of Swift into `specs/contracts/languages/`; the String Catalog becomes generated. Every future
   feature adds its sentences to both packs.
2. Agent setup 16.0.0 (major: the English session reads English tool texts).
3. The Qwen PC test for T-096d's planner and event prompts: about 25,000 tokens of the 1M quota.

**Open question for the owner:** row 12 says "the app can run in it", but F-26 §9's `AppLanguage` knows only `en` and
`zh`, so running in a third pack needs a new `AppLanguage` case (the generator and the Swift build need no change).
Should `AppLanguage` be derived from the pack folders, or is a new case per language accepted?
