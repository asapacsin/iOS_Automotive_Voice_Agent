# NovaDrive (小诺) for iPhone

A voice assistant for the car, in Mandarin or English. The phone sits on the dashboard; the driver talks, keeps both hands on the
wheel, and 小诺 navigates, answers live questions, plans trips and controls the cabin (simulated). This repository is
the iOS app, ported from an Android version, and the AI engineering system that builds and tests it.



https://github.com/user-attachments/assets/533853cf-27c5-4f5d-8d60-0044a4d7f64d



## What NovaDrive can do

Everything is done by voice, hands on the wheel; the screen shows what she did.

```mermaid
mindmap
  root((NovaDrive 小诺))
    Talk to her
      Offline wake word 你好小诺
      Stop phrase 别说了
      Voiceprint lock, only the driver
      Interrupt by speaking
      Speaking style and volume
      中文 or English app language
    Navigation 高德
      Find a place by name or description
      Pick by voice 第二个
      Real turn-by-turn guidance
      HUD and overspeed alert
      Show places on the map
      Saved places, home and work
      Where am I now
    Trips and events
      Plan one or more days
      Mainland, Macau, Hong Kong
      Stop cards with introductions
      Edit by voice, check the times
      Drive it stop by stop, 下一站
      Saved trips
      Find events and add them
    Live information
      Weather now, by day, by hour
      Traffic on the route
      Places along the route
      Web search for anything else
    Car and phone
      Air-con, windows, seat, simulated
      Comfort scenes, 有点热
      Undo the last change
      Music by song or singer
      Phone call with confirmation
      Camera, front and rear
```

| Area | What she does | Her tools |
|---|---|---|
| **Talk to her** | Wakes offline on 「你好小诺」; answers only the enrolled driver's voice (声纹锁定); stops at once on 「别说了」 and keeps listening, back on 「继续说」; can be interrupted by speaking (noise never interrupts); speaking style and volume by voice; ends the conversation by voice. App language 中文 or English, chosen in iOS Settings (new, being tested on the phone). | `set_speaking_style` `set_volume` `set_speech_output` `end_conversation` |
| **Navigation** | Finds a place on 高德 (Amap) by name or description, nearby or in another city; you pick from the list by voice; route choice; real turn-by-turn guidance read in her voice; HUD with speed and overspeed alert; shows places on the map without navigating; saves home, work and other places; tells you where you are. A simulation mode for testing at home. | `navigate_to` `choose_navigation_option` `exit_navigation_mode` `show_place` `show_places` `show_on_map` `save_place` `open_app` |
| **Trips and events** | Plans a trip of one or more days (mainland China, Macau, Hong Kong) with stops, hotel and drive times, shown as cards with an introduction each; edits it by voice and checks the times still fit; drives it stop by stop with 「下一站」; keeps saved trips; finds concerts, exhibitions and markets for a place and date and adds them to the trip. | `plan_trip` `check_trip_plan` `trip_next` `trip_plans` `find_events` |
| **Live information** | Weather now, by day or by hour, here or anywhere (和风天气, Open-Meteo as backup); traffic on the route; places along the route; place details; anything else from the web. If she cannot find it she says so, never guesses. | `query_live_info` `web_search` |
| **Car and phone** | Air-con, windows and seat (simulated, no real car bus yet) and comfort scenes like 「有点热」; undoes the last change; plays music by song or singer; calls a contact after a spoken confirmation; looks through the front or rear camera and answers 「前面那是什么车？」. | `control_climate` `control_window` `control_seat` `get_vehicle_state` `undo_last_change` `play_music` `control_music` `place_call` `describe_camera_view` |

### Try saying

| Say | What happens |
|---|---|
| 「你好小诺」 | Wakes her up offline, no account needed |
| 「导航去珠海站」 | Finds the place on 高德, offers routes, starts real turn-by-turn guidance |
| 「还要多久？」「附近有加油站吗？」 | Answers during navigation without losing the route |
| 「帮我规划一天澳门行程」 | Builds a multi-stop trip, times each leg, then navigates stop by stop |
| 「这周末有什么活动？」 | Finds events and puts the one you pick into the trip |
| 「现在天气怎么样？」 | Looks it up from a real source, or says it cannot; never invents |
| 「有点热」「再凉一点」 | Changes the (simulated) air-con and says what it actually did |
| 「放周杰伦的歌」 | Plays music, and only says so if it really plays |
| 「前面那是什么车？」 | Looks through the camera and answers |
| 「别说了」 | Stops her at once; other noise never does |

## Traditional navigation vs. an agent

A traditional car navigation system (or a phone map app) is a set of fixed menus: it does exactly what is tapped, one
function at a time. NovaDrive puts a voice model in front of the same map and car functions: it works out what the
driver means, calls the tools, and code checks the result before she speaks.

**Use case 1: a day out, 「帮我规划一天澳门行程，九点出发，六点前回来」**

```mermaid
flowchart LR
  subgraph T["Traditional navigation: the driver does the planning"]
    direction TB
    t1["Look up sights in another app"] --> t2["Type the first place"] --> t3["Scroll the list, pick"]
    t3 --> t4["Add as waypoint"] --> t5["Repeat for every stop"] --> t6["Guess visit times"]
    t6 --> t7["Find a lunch place"] --> t8["Start the route"]
  end
  subgraph A["NovaDrive: one sentence"]
    direction TB
    a1["Driver says it once"] --> a2["plan_trip: stops, lunch, drive times"]
    a2 --> a3["check_trip_plan: does it fit 9 to 6?"] --> a4["Cards on screen, she reads the plan"]
    a4 --> a5["「下一站」 at each stop: trip_next"]
  end
  T ~~~ A
```

**Use case 2: a question while driving, 「前面有加油站吗？还要多久？」**

```mermaid
sequenceDiagram
  actor D as Driver
  participant N as 小诺 (voice model)
  participant T as Tools (高德, live info)
  participant C as Code checks
  D->>N: 「前面有加油站吗？还要多久？」
  Note over D,N: Route guidance keeps running
  N->>T: query_live_info: along the route, time left
  T-->>N: 2 stations, 18 min left
  N->>C: reply text
  C-->>N: every number comes from a tool result
  N->>D: 「前面 3 公里有中石化，还有 18 分钟到」
```

With a traditional system the same question means taking the eyes off the road: open the search, type, compare,
then go back to the route.

| Situation | Traditional navigation | NovaDrive (agent) |
|---|---|---|
| Going somewhere you only describe: "a quiet café near the hotel with parking" | Type a keyword, scroll a list, compare entries yourself | Say it once; she searches, reads out the best few, you answer 「第二个」 |
| A question while driving: "how long still?", "a petrol station on the way?" | Tap through menus while the car moves, or stop | Ask out loud; she answers and the route stays on |
| A day out | Search each place, add waypoints one by one, guess the times | One sentence: a timed plan with cards, then 「下一站」 at each stop |
| Changing the plan: "skip the museum, add lunch somewhere" | Delete and re-add waypoints by hand | Say it; she edits the plan and checks the times still fit |
| "Anything on this weekend?" | Not a navigation function; another app | Searches events and puts the one you pick into the trip |
| Weather or opening hours at the destination | Another app, on the phone, while driving | Ask; she answers from a real source or says she can't |
| Cabin: "I'm a bit hot" | Find the right knob or screen | She turns the air-con down and says what she actually changed |
| Something went wrong | Read an error code or menu | She says what failed in one sentence and what you can do |
| Who can control it | Anyone who can reach the screen | Only the enrolled driver's voice |

Where the traditional system still wins, and how NovaDrive handles it:

| Traditional strength | The agent's risk | How NovaDrive handles it |
|---|---|---|
| Never makes things up | A language model can claim what did not happen | Every claim (「已经开始导航」, 「空调开到 22 度」) is checked in code against a tool result before it is spoken; a claim with no proof is cut (I-1 to I-14) |
| Works offline, answers at once | Needs the network; a reply takes a second or two | Wake word, voiceprint and stop phrase run on the phone; turn-by-turn comes from 高德's SDK, not the model, so turns are read on time |
| Predictable | The model may pick the wrong action | Car actions go through narrow fixed tools with checked arguments; only information requests are open-ended |

## Why it is different

- **Honest by construction.** She only says 「空调开了」 after the action really happened. Claims are checked in code
  against tool results before you hear them; a false claim is cut (product rules I-1 to I-14 in
  `specs/product-spec.md`, all enforced in code, never by prompt alone).
- **Only your voice.** A voiceprint lock (声纹锁定) means passengers or the radio cannot drive her.
- **Mandarin or English, short answers.** She replies in the app language and keeps it short: the driver's eyes are
  on the road.
- **Private.** Wake word, voiceprint, stop phrase and a local transcript run on the phone. Logs carry no addresses,
  coordinates or transcripts.
- **Choice of brain.** The voice model is Gemini Live or Qwen-Audio realtime (Alibaba, Beijing, no VPN; Flash or
  Plus), switched in 设置.

## How 小诺 works (the in-car agent)

```mermaid
flowchart LR
  mic(["Microphone"]) --> gate
  subgraph gate["On the phone, offline"]
    g1["Speech? Apple SoundAnalysis"] --> g2["Your voice? CAM++ voiceprint"] --> g3["Finished? 1.2 s quiet"]
  end
  gate --> model["Voice model: Gemini Live or Qwen-Audio realtime. Understands, talks, calls tools"]
  model <--> tools["28 tools: navigation, places, trip plan, events, weather and traffic, web search, music, volume, climate, camera, phone call"]
  model --> checks{"Code checks: right language? every claim proven by a tool result?"}
  checks -- yes --> out(["Speaker and screen: her voice, map, cards"])
  checks -- no --> fix["Reply cut, she says it again correctly"] --> model
```

- **The model understands; code checks.** The model decides what you meant and which tool to call. Narrow, fixed
  tools exist only for car functions; for information she searches herself.
- **On-phone models** (sherpa-onnx, offline): CAM++ voiceprint, a streaming Zipformer Mandarin recognizer, a stop-phrase
  spotter and the wake word. Apple's SoundAnalysis tells a human voice from noise.
- **Code layout.** Pure logic lives in `Packages/NovaCore` (no UIKit or AVFoundation, fully unit-tested). Each vendor
  SDK sits in its own adapter package: `NovaRealtime` (Gemini, Qwen), `NovaNavAmap` (高德), `NovaAsrSherpa`,
  `NovaWakeIflytek`, `NovaAudio`, `NovaServices`, `NovaPlatform`. The app shell is `App/NovaDrive`. A gate script
  enforces the boundaries.

## How it is built (the engineering agent system)

The owner writes what the product should do; AI agents do the rest, and nothing counts as done without evidence.

```mermaid
flowchart LR
  o(["Owner request"]) --> s["Spec: specs/features"] --> w["Work registry: specs/work.json"]
  w --> b["Build agent: Claude, cloud or PC"] --> g{"Gates green?"}
  g -- no --> b
  g -- yes --> r{"Independent read-only reviewer: PASS?"}
  r -- no --> b
  r -- yes --> c["Cloud build: Codemagic"] --> p["Phone test on the owner's iPhone"] --> rec["Records and speed sheet"]
  rec -- "a failure traced to a cause" --> s
```

1. **Specs first.** Every feature has a file in `specs/features/` (about 40 features, F-01 to F-25 with sub-features):
   the owner's request, the evidence behind it, numbered rules and an acceptance table. Agents read only the section a
   task names (`scripts/spec_section.py`), which keeps cost down.
2. **A work registry.** `specs/work.json` lists every authorised task (258 so far, 210 passed). Only recorded work may
   be done. A stop hook keeps an agent going through the next ready task.
3. **Gates.** `scripts/gates/run_all.sh` runs the unit tests and static checks: import boundaries, no secrets, record
   format, agent-version hash, spec-to-test tracing, CI runner rules.
4. **Independent review.** A separate read-only reviewer agent (`.claude/agents/spec-reviewer.md`) checks the change
   against the spec at high effort. A task passes only with green gates and a PASS review; a review never overrides a
   failed gate.
5. **Build and install.** No Mac is needed: Codemagic builds the app in the cloud, and the IPA installs on the owner's
   iPhone from a Windows PC as an update that keeps data and keys (`.claude/skills/phone-test`).
6. **Proof on the phone.** Each conversation leaves a local record (with build sha and agent version). Records are
   pulled after a test, failures are traced to a cause, and reply speed (time to first sound) is tracked per build.
   Rows that need a real device stay NOT_VERIFIED until a phone run.

The workflow tooling comes from [ai-native-engineering](tools/ai-native/README.md) (executor plus end-state
reviewer). Results are logged in `specs/STATUS.md`.

## Installing the app on your iPhone

NovaDrive is not on the App Store or TestFlight. You build the app file (an IPA) in the cloud and install it on your
iPhone with your own Apple ID. A Windows PC or a Mac and a USB cable are enough; you do not need your own Mac.

**1. Build the IPA (Codemagic)**
1. Fork this repository on GitHub.
2. Sign in to [Codemagic](https://codemagic.io/) with GitHub and add your fork as an app. Codemagic reads
   `codemagic.yaml` from the repository.
3. Start a build of the workflow **NovaDrive iOS Build** (`novadrive-ios`) on the branch you want (`main`). It runs on
   a cloud Mac, downloads the on-phone voice models, and takes about 5–10 minutes. Personal accounts get free build
   minutes each month.
4. When it finishes, download **`NovaDrive-unsigned.ipa`** from the build's artifacts. It is unsigned on purpose: you
   sign it in the next step.

**2. Sign and install it with your Apple ID**
1. Install a sideloading tool on the computer: [Sideloadly](https://sideloadly.io/) (Windows or Mac, simplest),
   [AltStore](https://altstore.io/), or [xtool](https://github.com/xtool-org/xtool) (command line; what the
   maintainers use).
2. Connect the iPhone by USB, tap 「信任」 on the phone, choose `NovaDrive-unsigned.ipa` in the tool, sign in with your
   Apple ID and start. A free Apple ID works; using a separate Apple ID for this is a good idea.
3. On the iPhone:
   - 设置 → 隐私与安全性 → **开发者模式** → on, then restart the phone when asked.
   - 设置 → 通用 → **VPN与设备管理** → your Apple ID → **信任**.
4. Open NovaDrive and allow the microphone, location, camera and speech recognition.

**Good to know**
- **7-day limit.** With a free Apple ID the app stops opening after 7 days. Install the same IPA again (Sideloadly and
  AltStore can refresh it automatically while the phone is on the same Wi-Fi as the computer). Installing over the
  old app keeps your keys and settings; deleting the app first loses them. A paid Apple Developer account (US$99 a
  year) lasts a year.
- **Your bundle id is different.** When you sign with your own Apple ID, the tool usually changes the bundle id (for
  example xtool makes it `XTL-<your team id>.com.asapacsin.novadrive`). The tool shows the final id in its log. Use
  **that exact id** when you create the 高德 iOS SDK key below, or the map stays blank.
- **Updating.** Build again on Codemagic and install the new IPA over the old app, signed with the same Apple ID.

**Sharing with other people.** The easiest way to give the app to others is TestFlight: with a paid Apple Developer
account, upload one signed build and send testers a link; they install it from Apple's TestFlight app, with no
sideloading, no 7-day limit and one fixed bundle id, so one 高德 iOS key works for everyone. Each tester still enters
their own API keys, unless you hand out shared ones.

## Getting the API keys (the main setup step)

小诺 talks to several online services, and each needs your own key. No key is built into the app. Open
设置 on the phone, paste each key into its row, and it is stored in the iPhone Keychain (write-only: the app never
shows it again, and keys never appear in logs). Start with the two **required** rows; add the others for the features
you want.

| Row in 设置 | Needed for | Where to get it | Notes |
|---|---|---|---|
| **Gemini API key** | **Required.** The voice conversation (Gemini Live) | [Google AI Studio](https://aistudio.google.com/apikey) → Create API key | Free tier available. Google blocks mainland China: the phone needs a VPN for Gemini |
| **高德 iOS SDK key** | **Required for the map and navigation** | [高德开放平台 console](https://console.amap.com/dev/key/app) → 应用管理 → 创建应用 → 添加 Key, platform **iOS SDK** | The Bundle ID you enter must match the installed app's bundle id exactly, or the map stays blank |
| 高德 Web 服务 key | Place search, routes and live info | Same console, add a second key with platform **Web服务** | Free daily quota for personal developers |
| 阿里云百炼 key | Web search, the Qwen voice model, trip planning | [阿里云百炼 console](https://bailian.console.aliyun.com/) → API-KEY | Use the **Beijing (华北2)** region. A key from the Singapore (international) site does not work with the Beijing services, and the reverse; this mismatch caused 出错 in testing |
| 和风天气 API Host + API KEY | Weather | [和风天气 console](https://console.qweather.com/) → 项目管理 → create a project and a credential | The API Host is personal to your account (设置 → 开发者信息); enter it without `https://` |
| 智谱 key（视觉，推荐） | Camera questions (「前面那是什么车？」) | [智谱开放平台](https://open.bigmodel.cn/usercenter/apikeys) → API keys | GLM-4.6V-Flash is free |
| Tavily key | Event and news search (`find_events`) | [Tavily](https://app.tavily.com/) → API keys | Optional; free monthly credits |
| 千帆 key（可选，视觉备用） | Backup for camera questions | [百度千帆 console](https://console.bce.baidu.com/qianfan/) | Optional |
| 讯飞 APPID + APIKey + APISecret | Wake word 「你好小诺」 | [讯飞开放平台](https://console.xfyun.cn/) → 创建应用 → AIKit 离线唤醒 | All three come from the same app page. Without them, tap the screen to talk |

Tips:
- Free quotas run out. When a feature suddenly says it cannot answer, check that service's console for quota or
  billing first.
- Keep each provider's keys in one region (all Beijing for 阿里云).
- The 高德 iOS SDK key must use the bundle id your signing tool gave the app (see "Installing the app on your iPhone").

## Setting up the features

On first launch, allow the microphone, location, camera and speech recognition when iOS asks; each feature needs its
permission. Everything else is in 设置.

| Feature | What to do | Good to know |
|---|---|---|
| **Music** | Nothing to sign up for. 设置 → 「音乐」 → 「曲库地区」 picks the catalogue: 香港 (default), 台湾, 日本, 美国 | 「放周杰伦的晴天」 plays a **30-second iTunes preview** inside the app, with a card and a 「在 Apple Music 中打开」 button for the full song. 「放首歌」 with no name plays a built-in track. The mainland China catalogue returns no results, so it is not offered |
| **Voiceprint lock (声纹锁定)** | 设置 → turn on 「声纹锁定」 and record your voice: park, close the windows, turn the music off, be the only one talking, and read the sentences shown in a normal voice | Only your voice can then talk to her or stop her. It is a convenience, not a security feature: it can be fooled |
| **Wake word 「你好小诺」** | Save the three 讯飞 rows (see the keys table), then 设置 → 「唤醒词」 on | Without it, tap the screen to talk |
| **Navigation mode** | 设置 → 「导航方式」: 「真实导航」 follows the car; 「模拟导航」 drives the route by itself | Use 模拟导航 to try guidance at a desk |
| **Location** | 设置 → 「位置来源」: the phone's real GPS, or 「演示位置」 for testing away from the car | 「我现在在哪？」 tells you which one is in use |
| **Noise filter and interrupting her** | Two switches in 设置: only a human voice opens the mic; and whether talking over her makes her stop and listen (otherwise only 「别说了」 stops her) | Navigation prompts are never cut off |
| **Air-con, seats, windows** | Nothing: these are simulated (「模拟车辆」 in 设置 shows their state) | No real car connection yet |

## Where to start

| You want to | Read |
|---|---|
| Understand the product | `specs/product-spec.md` |
| See every feature | `specs/features/README.md` |
| See the architecture | `specs/ios-architecture.md` |
| Know how agents must work here | `AGENTS.md`, `specs/ai-agent-workflow.md` |
| See what is done and what is next | `specs/STATUS.md`, `specs/work.json`, `specs/implementation-plan.md` |

## Device notes

- **Her voice.** Her voice is the voice model's own (设置 → 「她的声音」 → 「Gemini 原声（最快）」). The separate
  千问 TTS option is being removed (F-07 §18): its host is a Singapore workspace and does not work with a Beijing key.
- **VPN.** Gemini needs a VPN from mainland China; Qwen (Beijing) does not. With Clash in TUN mode, route
  `maas.aliyuncs.com` DIRECT (`DOMAIN-SUFFIX,maas.aliyuncs.com,DIRECT`): TUN mode catches the name lookup even when
  no proxy is set.

## Future improvements: the order

The sections below say what is missing. This is the order to build it in, and why.

| Track | Step | Why this order |
|---|---|---|
| A | **Memory and skill evolution** | Needs no change to the voice model or the tools, only a privacy-rule change (I-7, I-8) and a 设置 page to view and delete. It can start now |
| B1 | **Agent and tool coordination** | Every step must have a result code can check (the read-back state), not a word list. This is the ground goal-driven tasks stand on: without it, nothing can tell whether a step really worked |
| B2 | **Goal-driven tasks** | Takes the trip planner's loop (the model plans, code checks the numbers, the model revises) to every task: 「回家」 runs route, air-con and music, checks each result, and tries another way when one fails |

The thinking behind it: a production agent is not made goal-driven by its prompt. A PC test on 2026-11-30 gave the
voice model goal-style instructions instead of rules, and its tool use did not change. What makes multi-step work reliable is engineering: steps whose results code
can check, and a loop that hands those results back to the model.

## Missing: smaller gaps found in phone tests

| Gap | What happens now | Direction |
|---|---|---|
| A refused Tavily search does not fall back | Tavily quota or key refused (432, 433, 401): she says search is down, even when the 千问 search chain would work | On a refusal, move to the 千问 chain, as its models already fall back to each other; say search is down only when both are used up |
| Navigating to Macau outside a trip | 高德 counts Macau as abroad. Trips route those legs on OSRM, but 「导航去澳门威尼斯人」 on its own still goes to 高德 and fails | Use the trip planner's split (OSRM for legs touching Macau or Hong Kong, 高德 on the mainland) for every navigation |
| One place, several names | A venue keeps one name (日月贝 is also 珠海大剧院); a name 高德 does not know is not found | Keep a list of names per place and try them in turn |
| Event posters matched on a logo | A poster counts when a key name and a date are printed on it, so a side event with the AIE logo got AIE's poster | Require the full event name, not a logo word |

## Missing: memory and skill evolution

小诺 does not learn yet. Every conversation starts almost from zero: what the driver likes, and what worked last time,
is not kept. A production in-car assistant does this: 豆包's 「学习成长引擎」 remembers preferences and topics, learns from
finished tasks and keeps what worked as reusable skills ([极客公园](https://www.geekpark.net/news/363166),
[21经济网](https://www.21jingji.com/article/20260424/herald/5b5c42ac4383e5bfd5e6c3125f0a6fc2.html)).

What she keeps today:

| Kept | Where, how long |
|---|---|
| The last 6 exchanges | In memory only; gone when the app closes |
| The current trip and saved trips | On the phone |
| 家 and 公司 | On the phone |
| Settings (speaking style, voice model, voiceprint) | On the phone |

What is missing:

1. **Memory of the driver.**
   - Preferences the driver states (「我喜欢 24 度」「别放摇滚」), saved by a tool.
   - Habits worked out by code from finished tool results: usual destinations, temperatures, times of day.
   - Past trips and topics, so 「上次那家店」 or 「还是老样子」 has an answer.
   - A short line of this goes into each new conversation, the way the saved trip does now.
2. **Skill evolution.**
   - A multi-step task that worked can be kept as a named routine after the driver says yes (「回家模式」: route home,
     air-con 24 度, the usual playlist).
   - She reuses it next time, and it changes when the driver corrects it (「这次不要音乐」 → asked whether to keep that).
   - A routine that keeps failing or is never used is dropped.
3. **The driver stays in control.**
   - Everything is kept on the phone, listed in 设置 and deletable.
   - Code decides what is stored, not the prompt (I-11), and only from tool results, never guessed from a transcript.
   - This needs a change to the privacy rules first: I-7 and I-8 keep the driver's words off disk today.

## Missing: goal-driven tasks

A production in-car assistant takes a goal, works out the steps, calls any car tool, uses each result and carries a
multi-step task to the end. 豆包's 「目标驱动引擎」 example: seeing a child cry in the back and choosing to sing, play a
cartoon or tell a story ([极客公园](https://www.geekpark.net/news/363166),
[21经济网](https://www.21jingji.com/article/20260424/herald/5b5c42ac4383e5bfd5e6c3125f0a6fc2.html)).

What works today:

| Task | How |
|---|---|
| Trips (「帮我规划两天珠海澳门」) | The voice model hands the request to a planner model. Code finds every place on 高德 and times every drive; the planner sees those numbers and revises, then the plan is saved |
| Events (「最近有什么活动」) | Handed to a background job; code checks what it found before she says it |
| Everything else | One tool per request, chosen by the voice model |

What is missing:

1. **One goal, many steps, outside trips.** 「我要回家，开冷一点，放点歌」 works only if the voice model happens to call
   three tools. Nothing holds the goal, checks that every step was done, or goes back for a step that failed.
2. **Acting on what happens in the car.** Nothing watches the car's state and picks the next action by itself (a child
   crying, the driver sounding tired).
3. **Trying another way.** A failed step is reported honestly, but she does not try an alternative. Only the trip
   planner revises after a result.
4. **Learning from goals.** A goal that worked is not kept for next time (see memory and skill evolution above).

The same rules would apply as for trips: only a tool result proves a step happened (I-1), voice and buttons use one
executor (I-6), and code checks every step, not the prompt (I-11).

## Missing: agent and tool coordination

How her words are kept true to what the tools did is the weakest part of the design today, and it will be rebuilt.

How it works now:

| Step | What happens |
|---|---|
| She replies | The voice model speaks freely; nothing makes it read the tool state |
| Code spots a claim | Her transcript is matched against word lists (「已打开」「开好了」「导航已开始」…) |
| Code finds the topic | More word lists map the claim to windows, climate, fan or music |
| Code holds or drops | Her voice and subtitles wait until that tool's ok result; a claim with no proof is dropped and she is told why once |

What is wrong with it:

1. **It is a word gate.** A claim in words not on the lists goes out unchecked.
2. **It can check the wrong thing.** There are only four topics. 「座椅加热开好了」 after an ok air-con call passes, because
   seats are not a topic and any ok result counts. Values are not compared either: the tool read back 24 度, she says 22 度.
3. **It holds whole replies.** One claim holds every sentence of the reply, which adds seconds when a tool is slow.
4. **What it does catch matters.** Most corrections in the phone records (33 of 43) were 「done」 with no tool called at
   all (「音乐放起来了」, 「已经退出导航」, 「行程已经规划好了」), so dropping the check is not the answer.

Direction:

1. **Confirmations come from the tool's read-back state, not from her free text.** The result carries what was set
   (seat heat, level 2; air-con, 24 度); code builds the confirmation from it, and she relays it.
2. **The hold follows the tool call.** It starts with the call and ends with its result, ok or failed, with no word lists.
3. **Only the claiming sentence waits.** Other sentences play at once.
4. **A narrow check stays for 「done」 with no tool call.**

## License

Released under the [MIT License](LICENSE). You may use, copy, modify and publish this software, provided the
copyright notice and the license text are kept in every copy, so the source is always named.

本项目采用 [MIT 许可证](LICENSE)：可自由使用、复制、修改和发布，但所有副本须保留版权声明与许可证全文，以注明出处。
