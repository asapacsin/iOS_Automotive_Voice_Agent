# NovaDrive (小诺) for iPhone

A Mandarin voice assistant for the car. The phone sits on the dashboard; the driver talks, keeps both hands on the
wheel, and 小诺 navigates, answers live questions, plans trips and controls the cabin (simulated). This repository is
the iOS app, ported from an Android version, and the AI engineering system that builds and tests it.

## What it does for the driver

| Say | What happens |
|---|---|
| 「你好小诺」 | Wakes her up offline, no account needed |
| 「导航去珠海站」 | Finds the place on 高德 (Amap), offers routes, starts real turn-by-turn guidance |
| 「还要多久？」「附近有加油站吗？」 | Answers during navigation without losing the route |
| 「帮我规划一天澳门行程」 | Builds a multi-stop trip (mainland, Macau, Hong Kong), times each leg, then navigates stop by stop |
| 「现在天气怎么样？」 | Looks it up from a real source, or says it cannot; never invents |
| 「有点热」「再凉一点」 | Changes the (simulated) air-con and says what it actually did |
| 「放周杰伦的歌」 | Plays music, and only says so if it really plays |
| 「前面那是什么车？」 | Looks through the camera and answers |
| 「别说了」 | Stops her at once; other noise never does |

## Why it is different

- **Honest by construction.** She only says 「空调开了」 after the action really happened. Claims are checked in code
  against tool results before you hear them; a false claim is cut (product rules I-1 to I-14 in
  `specs/product-spec.md`, all enforced in code, never by prompt alone).
- **Only your voice.** A voiceprint lock (声纹锁定) means passengers or the radio cannot drive her.
- **Mandarin only, short answers.** She always replies in Mandarin and keeps it short: the driver's eyes are on the road.
- **Private.** Wake word, voiceprint, stop phrase and a local transcript run on the phone. Logs carry no addresses,
  coordinates or transcripts.
- **Choice of brain.** The voice model is Gemini Live or Qwen-Audio realtime (Alibaba, Beijing, no VPN; Flash or
  Plus), switched in 设置.

## How 小诺 works (the in-car agent)

```
 microphone ─▶ on-phone gate ─────────▶ voice model ─────────▶ checks ─────────▶ speaker + screen
               speech? (Apple            Gemini Live or         Mandarin?         her own voice,
               SoundAnalysis)            Qwen-Audio realtime    claim proven       map, cards
               your voice? (CAM++)       understands, talks,    by a tool result?
               finished? (1.2 s quiet)   calls tools
                                              │
                                              ▼
                                  tools: navigation, places, trip plan,
                                  weather / traffic, web search, music,
                                  volume, climate, camera, phone call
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

```
 owner request ─▶ spec ─▶ work registry ─▶ build agent ─▶ gates ─▶ independent ─▶ cloud ─▶ phone test ─▶ records
                  specs/   specs/work.json  (Claude,       green?   reviewer      build    on the       and speed
                  features                  cloud or PC)            (read-only)   (Code-   owner's      sheet
                                                                                  magic)   iPhone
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

## Future improvements

What a production in-car assistant does that NovaDrive does not yet do. The comparison is with 豆包 (ByteDance) as of
November 2026. At the April 2026 Beijing auto show, 火山引擎 described its in-car AI as one 「汽车大脑」 made of three
engines ([极客公园](https://www.geekpark.net/news/363166), [21经济网](https://www.21jingji.com/article/20260424/herald/5b5c42ac4383e5bfd5e6c3125f0a6fc2.html),
[知乎](https://zhuanlan.zhihu.com/p/2031012864845149254)), replacing the older 「意图分域 + 多Agent协同」 design
([投资界](https://news.pedaily.cn/20260424/128466.shtml)). These are vendor statements; ByteDance has not published how the
engines work inside, so anything without a public source is left out.

### The three engines

| Engine | 豆包 | NovaDrive now |
|---|---|---|
| **对话推理引擎** (conversation) | Talks like a person: no wake word, several people in one conversation, interrupt at any time; on-device rejection of speech not meant for it; full-duplex Seeduplex voice model that listens while talking ([Seed](https://zhuanlan.zhihu.com/p/2025601158207521490), [API launch](https://news.10jqka.com.cn/20260618/c677581210.shtml)) | Turn-taking Gemini Live or Qwen-Audio realtime; our own interruption handling; a voiceprint lock (one driver only); wake word and stop phrase on the phone. The reply language can still drift (Russian or Japanese replies seen on Qwen Plus) |
| **目标驱动引擎** (goals) | Takes a goal, works out the steps, calls any car tool, uses each result and carries a multi-step, cross-scene task to the end (their example: seeing a child cry in the back and choosing to sing, play a cartoon or tell a story) | The voice model calls one tool per request. Only trips have a goal loop: a planner model writes the plan, code checks places and drive times, the planner revises |
| **学习成长引擎** (learning) | Remembers preferences and topics, learns from finished tasks and keeps what worked as reusable skills | Almost none: the last 6 exchanges (memory only, gone when the app closes), the saved trip, 家/公司 and the speaking style |

### Around the brain

| Area | 豆包 | NovaDrive now |
|---|---|---|
| Where the voice runs | ByteDance's model, served in China | Gemini (needs a VPN in China) or Qwen (quota-limited) |
| Trip planning | Plan mode: an outline first, continues after the user confirms; adds tickets, weather and transport ([测评](https://www.sohu.com/a/1080360250_121345914), [专业版测评](https://m.sohu.com/a/1041236965_122014422/)) | Plans at once; the planner knows map results and drive times only |
| Lookups | Trains, flights and hotels looked up in parallel ([实测](https://www.sohu.com/a/966760794_122073250)) | 高德 places and drive times; events from web search |
| Services | 百度地图, 高德 navigation, 曹操出行, 航班管家 / 高铁管家 / 携程, 抖音酒旅, booking in the app ([每经](https://finance.eastmoney.com/a/202609303887982827.html), [虎嗅](https://www.huxiu.com/article/4894480.html)) | 高德 and OSRM, our own navigation screen, no booking |
| Phone and car | The in-car assistant is linked with the 豆包 phone app | Phone app only |

### Planned direction, by engine

The three engines are built on what exists, not as a rewrite. The product rules stay: only a tool result proves an
action (I-1), buttons and voice share one executor (I-6), code enforces, not the prompt (I-11).

**Conversation**

1. **A voice model that connects in China**, with a connection check and a fallback instead of silence.
2. **Reply language enforced in code**, not only asked for in the prompt.

**Goals**

3. **Confirm before planning:** she reads back the dates, days, cities and chosen event in one line and plans after the
   driver's yes.
4. **Fewer handoffs between models:** what the driver chose travels as data, never as retold text.
5. **One goal loop for every task,** not only trips: the voice model hands over a goal, a planner splits it into steps on
   the same tools, code checks each result and the planner continues. First targets: cross-area routines such as
   「回家」 (route, air-con, music).
6. **Place facts for the planner:** opening hours, closing days, tickets and weather next to the map results.

**Learning**

7. **Preferences the driver states** (「我喜欢 24 度」「别放摇滚」), saved by a tool, listed in 设置, deletable.
8. **Habits worked out by code** from finished tool results (usual destinations, temperatures, times), not from
   transcripts.
9. **Skills:** a multi-step task that worked can be kept as a named routine after the driver says yes, and the goal loop
   reuses it.
10. **Long-term memory stays on the phone** and the driver can see and delete all of it. This needs a change to the
    privacy rules first (I-7, I-8 keep the driver's words off disk today).

## License

Released under the [MIT License](LICENSE). You may use, copy, modify and publish this software, provided the
copyright notice and the license text are kept in every copy, so the source is always named.

本项目采用 [MIT 许可证](LICENSE)：可自由使用、复制、修改和发布，但所有副本须保留版权声明与许可证全文，以注明出处。
