# Future improvements (not scheduled)

Ideas for later, not authorised work: nothing here is in `specs/work.json`. An item becomes work only when the owner
picks it, it gets a PoC on the PC first, and then a spec section with acceptance rows.

## From the comparison with 豆包 (2026-11-29)

Sources are launch coverage and press tests; ByteDance has not published how the agent works inside. Claims without a
public source are left out.

| Area | 豆包 (sourced) | NovaDrive now | Why it matters for us |
|---|---|---|---|
| Overall design | The in-car assistant replaced 「意图分域 + 多Agent协同」 with one AI brain (dialogue reasoning, goal-driven and learning engines) covering car control, navigation and driving ([投资界](https://news.pedaily.cn/20260424/128466.shtml), [新浪财经](https://finance.sina.com.cn/jjxw/2026-04-27/doc-inhvxatq7928204.shtml)) | A chain of models: voice model → `plan_trip` → planner model (plus search and extraction models) → code | Each handoff lost a fact in 2026-11 phone runs: the venue, the date, the day count (F-15b §74, §76) |
| Memory | A 「感知—推理—执行—记忆—学习」 loop with a learning engine (same sources) | The last exchanges within 30 minutes (F-09b §6) and the saved trip; nothing long-term about the driver | No preferences or past trips across days |
| Voice model | Seeduplex (实时语音模型3.0): native full duplex, tool calls mid-conversation; officially about 250 ms faster end-of-turn detection and 40% less talking over the user ([Seed](https://zhuanlan.zhihu.com/p/2025601158207521490), [API launch](https://news.10jqka.com.cn/20260618/c677581210.shtml)) | Turn-taking Gemini Live or Qwen realtime, with our own speaker check and echo gate for interruptions | Interruption handling is our code on top instead of inside the model |
| Where the voice runs | ByteDance's model, served by 火山引擎 in China (API launch above) | Gemini (needs a VPN in China) or Qwen (free quota) | 2026-11-29: no answer at all, 5 failed connections (build 8ef9eb9) |
| Trip planning flow | 「豆包工作」 plan mode shows an outline and continues only after the user confirms; loads a travel Skill; adds tickets, weather and transport; queues new instructions ([测评](https://www.sohu.com/a/1080360250_121345914), [专业版测评](https://m.sohu.com/a/1041236965_122014422/)) | Plans at once with no confirmation; the planner knows only map results and drive times; a newer request replaces a running one (F-15b §69) | A confirmation step would have caught the wrong event, the lost date and the third day before planning |
| Looking things up | A trip task on ByteDance's Trae agent framework looked up 12306 trains, 飞常准 flights and 高德 hotels in parallel ([实测](https://www.sohu.com/a/966760794_122073250)) | 高德 places and drive times only, one round at a time; events from separate web searches | Plans carry no ticket, weather or opening-hours facts |
| Services behind it | 百度地图 map cards, navigation opens 高德, taxis 曹操出行, flights and trains 航班管家 / 高铁管家 / 携程, hotels 抖音酒旅, booking inside the app ([每经](https://finance.eastmoney.com/a/202609303887982827.html), [虎嗅](https://www.huxiu.com/article/4894480.html)) | 高德 Web API, OSRM for Macau driving, our own navigation screen; no booking | Partner data versus search results and our own checks |
| Phone and car | The in-car assistant is linked with the 豆包 phone app (投资界 above) | Phone app only | — |
| Still missing in 豆包 (press tests) | No ordering or paying by itself; preset prompts not personalised (专业版测评, 每经 above) | — | They are not ahead everywhere |

Not found in public sources: how 豆包 checks its plans (closing days, day counts), so we cannot compare our code checks
(F-15b §66, §74, §76) with theirs.

### Candidate improvements, most useful first

1. **Confirm before planning (plan mode).** Code builds a one-line summary from `plan_trip.asked` (dates, days,
   cities, the chosen event and venue) and she reads it back; planning starts after the driver's yes.
2. **A voice model that connects in China**, with a connection check and a fallback (another model, or a message on
   screen) instead of silence. Candidates: Gemini Live with an always-on VPN, paid Qwen realtime, 豆包实时语音模型3.0
   (API by invitation).
3. **Fewer model handoffs.** Facts the driver chose go as data, never as retold text (started in F-15b §74, §76);
   later, fewer separate models between the driver and the plan.
4. **Place facts for the planner:** opening hours, closing days, ticket needs and weather next to the map results.
5. **Long-term memory of the driver:** preferences and past trips, with the driver able to see and delete them.
