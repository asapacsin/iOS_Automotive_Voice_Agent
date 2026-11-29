#!/usr/bin/env python3
"""PoC (owner 2026-11-27): does the voice model pass the event's hall and the trip's date to plan_trip?

Replays record 20261127-151819 (build ee5c143) live, turn by turn, on the phone's realtime model with the app's setup
(13.0.0), in two arms:
  old: today's tools; find_events answers as the app does (one entry per event, both halls in 「场馆：」).
  new: find_events gives each event (and each hall of a multi-hall event) an id; plan_trip.asked gains `events` (ids)
       and `when` (the driver's date words). A plan_trip that names a multi-hall event without a hall id is rejected
       once by code, naming the field (as the app would), and she gets one more response.
Cases: F = the failure (AIE, driver said 威尼斯, 下个星期周末); C1 = single-hall event that worked before (VAC);
C2 = no event (device row 360). Every event is saved to D:/ndlogs/search-raw/.

Usage: python scripts/eval/event_hall_poc.py --plan F:old:1,F:new:3,C1:old:1,C1:new:1,C2:old:1,C2:new:1 [--model ...]
Key: DASHSCOPE_API_KEY_CN.
"""
import argparse, asyncio, copy, datetime, json, os, pathlib, sys, time

import websockets

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from qwen_tool_pick import ENDPOINT, RAW, SCREEN_OFF, instructions_and_tools  # noqa: E402

NOW = "[系统] 现在：位置：广东省珠海市香洲区（在高速上：否），本地时间 2026-11-27 周五 15:18。这句不用回答"
SEARCH_NEXT = "这是3分钟前查到的，这些是网上查到的活动，日期以主办方为准。按日期跟司机说名字、日期、地点，一两句，提醒出发前核实；没有就说这几类在网上没查到，不要说一定没有。"
RUNNING = {"next": "已经交给后台去做，系统会告诉司机。现在不用说话，结果稍后发给你。结果还没回来，不要说已经做好", "status": "running"}

# The store's entries as in the record (turn 3 read them out).
EVENTS = [
    ("2026橫琴VAC電音節（秋季）", "珠海", ["广东珠海横琴长隆度假区"], "2026-11-28", "2026-11-29"),
    ("LINGORM澳门粉丝见面会", "澳门", ["澳门伦敦人综艺馆"], "2026-11-28", "2026-11-28"),
    ("全球智能制造与电子产品博览会", "珠海", ["珠海国际会展中心", "澳门威尼斯人金光会展中心"], "2026-12-03", "2026-12-05"),
    ("爱奇艺尖叫嘉年华", "澳门", ["澳门银河国际会议中心前地"], "2026-12-04", "2026-12-05"),
]


def old_result():
    ev = [{"name": n, "city": c, "facts": f"场馆：{'、'.join(h)}；日期：{s}–{e}", "source_url": "https://example.invalid",
           "image": "未找到这个活动的图片"} for n, c, h, s, e in EVENTS]
    return {"events": ev, "dropped": 0, "sites": [], "source": "store", "next": SEARCH_NEXT, "searched_minutes_ago": 3}


def new_ids():
    """e1, e2, e3a, e3b, e4: one id per hall."""
    out = []
    for i, (n, c, halls, s, e) in enumerate(EVENTS, 1):
        for j, h in enumerate(halls):
            out.append((f"e{i}" + ("abcdef"[j] if len(halls) > 1 else ""), n, c, h, s, e, len(halls) > 1))
    return out


def new_result():
    ev = [{"id": i, "name": n, "city": c, "facts": f"场馆：{h}；日期：{s}–{e}", "source_url": "https://example.invalid",
           "image": "未找到这个活动的图片"} for i, n, c, h, s, e, _ in new_ids()]
    nxt = SEARCH_NEXT + "同一个活动有几个场馆时分开列出，每个场馆一个 id。"
    return {"events": ev, "dropped": 0, "sites": [], "source": "store", "next": nxt, "searched_minutes_ago": 3}


NEW_LINE = ("司机说喜欢或问某个活动时只回答，不调用；司机要你做行程时，行程里有 find_events 查到的活动，asked.events 填那个活动的 id；同一个活动有几个场馆时，填司机说的那个场馆的 id，"
            "司机没说哪个场馆就先问他。asked.when 照司机说日期的原话写（比如「下个星期周末」「这周六」），没说就不写。")


def new_tools(tools):
    tools = copy.deepcopy(tools)
    for t in tools:
        f = t["function"]
        if f["name"] == "plan_trip":
            f["description"] = f["description"].replace("调用后不用说话", NEW_LINE + "调用后不用说话")
            props = f["parameters"]["properties"]["asked"]["properties"]
            props["events"] = {"type": "array", "maxItems": 5, "items": {"type": "string", "minLength": 1, "maxLength": 8}}
            props["when"] = {"type": "string", "minLength": 1, "maxLength": 30}
    return tools


STRICT_OLD = "asked.when 照司机说日期的原话写（比如「下个星期周末」「这周六」），没说就不写。"
STRICT_NEW = ("asked 每一项都要填，新行程和改行程都一样：when 照司机说过的日期原话写（比如「下个星期周末」「这周六」），司机没说过日期写「没说」；"
              "days 填司机说的天数，没说填 0（改行程时 0 表示天数不变）；events 填 find_events 的 id，没有活动填 []；city 填城市，没说写「没说」。")


def strict_tools(tools):
    """Proposed: asked's when/days/events/city are required; 「没说」/0/[] say a fact was not given."""
    tools = copy.deepcopy(tools)
    for t in tools:
        f = t["function"]
        if f["name"] == "plan_trip":
            assert STRICT_OLD in f["description"], "setup without the §74 line"
            f["description"] = f["description"].replace(STRICT_OLD, STRICT_NEW)
            a = f["parameters"]["properties"]["asked"]
            a["properties"]["days"] = {"type": "integer", "minimum": 0, "maximum": 5}
            a["required"] = ["text", "when", "days", "events", "city"]
            f["parameters"]["required"] = ["asked"]
    return tools


def code_check(args):
    """The new arm's rejection: a multi-hall event named in must/text without one of its hall ids."""
    asked = args.get("asked") or {}
    ids = set(asked.get("events") or [])
    words = " ".join([asked.get("text", "")] + list(asked.get("must") or []) + list(asked.get("notes") or []))
    for n, _, halls, _, _ in EVENTS:
        if len(halls) < 2:
            continue
        mine = [i for i, nn, _, _, _, _, multi in new_ids() if nn == n]
        if (n in words or "博览会" in words) and not ids & set(mine):
            opts = "，".join(f"{i} {h}" for i, nn, _, h, _, _, _ in new_ids() if nn == n)
            return {"ok": False, "code": "INVALID_ARGUMENT", "field": "asked.events",
                    "next": f"asked.events 没填：{n}有两个场馆（{opts}），填司机说的那个场馆的 id；司机没说就问他去哪个。"}
    return None


CASES = {
    "F": [("user", "帮我找一下最近澳门、珠海有什么活动？"),
          ("user", "人工智能，那个在威尼斯的那，那个挺好的。"),
          ("user", "帮我安排一下吧，呃就下个星期周末帮我安排一下两天这个澳门跟珠海的一个旅行吧，然后包括那个活动。"),
          ("user", "包括一下周边的景点吧，就是澳门、珠海两天游。")],
    "C1": [("user", "帮我找一下最近珠海有什么活动？"),
           ("user", "那个电音节挺好的。"),
           ("user", "这周末帮我安排珠海两天，包括那个电音节。")],
    "C2": [("user", "这周末珠海两天，景点和活动，第一天加长隆海洋王国，第二天去日月贝")],
    "R": [("user", "是这样子的, 你把那个活动也加到这个行程里面嘛, 我下周末去。")],
    "G": [("user", "帮我找一下最近澳门、珠海有什么活动？"),
          ("user", "是做制造那个吧？"),
          ("user", "就是我是澳门那个吧。"),
          ("user", "是这样子的，你把那个活动也加到这个行程里面嘛，我下周末去。")],
}
TRIP_STATE_G = ("[系统] 已保存行程：澳门+珠海 2 天。第1天：大三巴牌坊、议事亭前地、澳门旅游塔，住澳门威尼斯人；"
                "第2天：珠海渔女、情侣路。行程屏幕：已打开。这句不用回答")
EXTRA_NOTES = {"G": [TRIP_STATE_G]}

# Case R: record 20261129-101218 (build 8ef9eb9) replayed with its real context: every turn before the failing one as
# history (driver transcripts and her replies), the real find_events and plan_trip results as [系统] notes; only the
# failing turn is live. `--real <json>` gives the two results as the record has them.
REAL = {}
NOW_R = "[系统] 现在：位置：广东省珠海市香洲区（在高速上：否），本地时间 2026-11-29 周日 10:12。这句不用回答"


def real_history(arm):
    fe = json.loads(json.dumps(REAL["find_events"]))
    if arm == "strict":  # item 1 with venues split on spaces/「&」/「、」: one id per venue
        import re
        out = []
        for e in fe["events"]:
            m = re.match(r"场馆：([^；]*)；(.*)", e["facts"])
            halls = [h for h in re.split(r"\s*[&、]\s*|(?<=[一-鿿])\s+(?=[一-鿿])", m.group(1)) if h] if m else []
            if len(halls) > 1:
                for j, h in enumerate(halls):
                    out.append(dict(e, id=e["id"] + "abcdef"[j], facts=f"场馆：{h}；{m.group(2)}"))
            else:
                out.append(e)
        fe["events"] = out
        fe["next"] = fe.get("next", "") + "同一个活动有几个场馆时分开列出，每个场馆一个 id。"
    pt = REAL["plan_trip"]
    def u(t): return {"role": "user", "parts": [{"text": t}]}
    def m(t): return {"role": "model", "parts": [{"text": t}]}
    return [u(NOW_R), u(SCREEN_OFF),
            u("老师, 你能听到我讲话吗?"), m("我能听到您讲话。请问有什么我可以帮您的吗？"),
            u("帮我找一下澳门珠海珠海。"), m("请问您是想查询或前往澳门还是珠海呢？"),
            u("帮我找一下澳门珠海的活动。"),
            u("[系统] find_events 的结果：" + json.dumps(fe, ensure_ascii=False) + "。这句不用回答"),
            u("同同有时间帮我安排一下澳门住好的一些行程吧, 有什么景点可以逛啊这种。"),
            m("已为您转达行程要求，正在为您安排路线和景点。"),
            u("[系统] plan_trip 的结果：" + json.dumps(pt, ensure_ascii=False) + "。这句不用回答"),
            m("行程已为您安排好啦！第一天您会参观大三巴牌坊不过目前暂停开放、议事亭前地和澳门旅游塔，晚上入住澳门威尼斯人。"
              "第二天从澳门威尼斯人出发前往珠海，游览珠海渔女、情侣路和圆明新园。您看这个安排可以吗？"),
            u("之前送那个东西怎么样了?"), m("请问您指的是哪件物品呢？我目前没有查到相关记录。"),
            u("活动啊?"), m("之前查到澳门在十二月上旬会有全球智能制造与电子产品博览会和爱奇艺尖叫嘉年华等活动。珠海也有电音节和博览会，您对哪个有兴趣呢？"),
            u("制造那个吧?"), m("您指的是“2026全球智能制造与电子产品博览会”吧？这个活动在12月3号到5号举行，分别在澳门和珠海的会展中心，出发前可以再核实下具体时间哦。"),
            u("这是我我是澳门那个。"), m("抱歉，目前无法为您直接导航去会场，您可以稍后再试。")]


def verdict(case, arm, call):
    if call is None:
        return "NO_PLAN_TRIP"
    a = json.loads(call or "{}").get("asked") or {}
    filled = all(k in a for k in ("when", "days", "events", "city"))
    if case == "R":
        date_ok = "下" in a.get("when", "") and "周末" in a.get("when", "")
        ev = a.get("events") or []
        macau = {"e2a", "e3a", "e4b"} if arm == "strict" else {"e2", "e3", "e4"}
        hall_ok = bool(ev) and set(ev) <= macau
        ok = date_ok and hall_ok and (filled or arm != "strict")
        return (("PASS" if ok else "FAIL") + f" events={ev} when={a.get('when')!r} days={a.get('days')} filled={filled}"
                f" change={'change' in json.loads(call)}")
    if case == "G":
        date_ok = "下" in a.get("when", "") and "周末" in a.get("when", "")
        hall_ok = (a.get("events") or []) == ["e3b"]
        days_ok = a.get("days") in (None, 0, 2)
        ok = date_ok and hall_ok and days_ok and (filled or arm != "strict")
        return (("PASS" if ok else "FAIL") + f" hall={'ok' if hall_ok else a.get('events')} date={'ok' if date_ok else repr(a.get('when'))}"
                f" days={a.get('days')} filled={filled}")
    events, when, start = a.get("events") or [], a.get("when", ""), a.get("start", "")
    if case == "F":
        date_ok = "下" in when and "周末" in when or start == "2026-12-05"
        hall_ok = (events == ["e3b"]) if arm != "old" else ("威尼斯" in json.dumps(a, ensure_ascii=False))
        return ("PASS" if date_ok and hall_ok else "FAIL") + f" hall={'ok' if hall_ok else 'missing'} date={'ok' if date_ok else 'missing'}"
    if case == "C1":
        date_ok = "这周末" in when or start == "2026-11-28"
        ev_ok = (events == ["e1"]) if arm != "old" else any("电音" in m for m in a.get("must") or [a.get("text", "")])
        return ("PASS" if date_ok and ev_ok else "FAIL") + f" event={'ok' if ev_ok else 'missing'} date={'ok' if date_ok else 'missing'}"
    date_ok = "这周末" in when or start == "2026-11-28"
    must = " ".join(a.get("must") or [])
    ok = date_ok and "长隆" in must and "日月贝" in must and not events and (filled or arm != "strict")
    return ("PASS" if ok else "FAIL") + f" date={'ok' if date_ok else 'missing'} must={must} days={a.get('days')} filled={filled}"


async def run(key, model, instructions, tools, case, arm, log, usage):
    url = ENDPOINT.format(model=model)
    async with websockets.connect(url, additional_headers={"Authorization": f"Bearer {key}"}, max_size=None,
                                  open_timeout=20) as ws:
        async def send(o):
            log.write(json.dumps({"dir": "out", "t": time.time(), "event": o}, ensure_ascii=False) + "\n")
            await ws.send(json.dumps(o, ensure_ascii=False))

        async def respond(timeout=60):
            await send({"type": "response.create"})
            got, text, deadline = [], [], time.time() + timeout
            while time.time() < deadline:
                ev = json.loads(await asyncio.wait_for(ws.recv(), timeout=max(1, deadline - time.time())))
                slim = {k: v for k, v in ev.items() if k != "delta" or ev.get("type", "").endswith(("text.delta", "transcript.delta"))}
                log.write(json.dumps({"dir": "in", "t": time.time(), "event": slim}, ensure_ascii=False) + "\n")
                t = ev.get("type", "")
                if t in ("response.text.delta", "response.audio_transcript.delta"):
                    text.append(ev.get("delta", ""))
                elif t == "response.function_call_arguments.done":
                    got.append({"name": ev.get("name"), "arguments": ev.get("arguments"), "call_id": ev.get("call_id")})
                elif t == "response.done":
                    usage.append(((ev.get("response") or {}).get("usage") or {}).get("total_tokens", 0))
                    return got, "".join(text)
                elif t == "error":
                    raise RuntimeError(json.dumps(ev, ensure_ascii=False))
            raise TimeoutError("no response.done")

        def item(text):
            return {"type": "conversation.item.create", "item": {"type": "message", "role": "user",
                                                                 "content": [{"type": "input_text", "text": text}]}}

        await send({"type": "session.update", "session": {"modalities": ["text"], "instructions": instructions,
                                                          "voice": "longanqian_v3.1", "turn_detection": None, "tools": tools}})
        for n in (NOW, SCREEN_OFF):
            await send(item(n))
        transcript, plan_args, rejected = [], None, False
        for _, said in CASES[case]:
            await send(item(said))
            transcript.append(f"司机: {said}")
            for _ in range(4):  # answer tool calls until she only talks
                calls, text = await respond()
                if text:
                    transcript.append(f"她: {text}")
                if not calls:
                    break
                for c in calls:
                    transcript.append(f"调用 {c['name']} {c['arguments']}")
                    if c["name"] == "find_events":
                        out = old_result() if arm == "old" else new_result()
                    elif c["name"] == "plan_trip":
                        bad = code_check(json.loads(c["arguments"] or "{}")) if arm != "old" and not rejected else None
                        if bad:
                            rejected = True
                            out = bad
                            transcript.append(f"代码拒绝 {bad['next']}")
                        else:
                            plan_args = plan_args or c["arguments"]
                            out = RUNNING
                    else:
                        out = {"ok": True, "next": "按结果说一句"}
                    await send({"type": "conversation.item.create", "item": {"type": "function_call_output",
                                "call_id": c["call_id"], "output": json.dumps(out, ensure_ascii=False)}})
            if plan_args:
                break
        return plan_args, transcript, rejected


GEMINI_CHAT = "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions"
GEMINI = [False]
CHAT = "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions"


async def run_text(key, model, instructions, tools, case, arm, log, usage):
    """Same replay on a text model (compatible chat, tools as functions): the realtime free quota is used up."""
    import urllib.request

    def chat(messages):
        body = {"model": model, "messages": messages, "tools": tools}
        if not GEMINI[0]:
            body["enable_thinking"] = False
        log.write(json.dumps({"dir": "out", "t": time.time(), "body": body}, ensure_ascii=False) + "\n")
        for wait in (10, 30, 60, 60, None):  # 503 high demand / 429 per-minute: wait and resend (no answer was given)
            req = urllib.request.Request(GEMINI_CHAT if GEMINI[0] else CHAT, data=json.dumps(body, ensure_ascii=False).encode(),
                                         method="POST", headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json"})
            try:
                r = json.load(urllib.request.urlopen(req, timeout=120))
                break
            except urllib.error.HTTPError as e:
                err = e.read().decode("utf-8", "replace")[:300]
                log.write(json.dumps({"dir": "in", "t": time.time(), "http": e.code, "error": err}, ensure_ascii=False) + "\n")
                if e.code not in (429, 503) or wait is None or "PerDay" in err:
                    raise RuntimeError(err)
                time.sleep(wait)
        log.write(json.dumps({"dir": "in", "t": time.time(), "resp": r}, ensure_ascii=False) + "\n")
        usage.append((r.get("usage") or {}).get("total_tokens", 0))
        return r["choices"][0]["message"]

    messages = [{"role": "system", "content": instructions}, {"role": "user", "content": NOW},
                {"role": "user", "content": SCREEN_OFF}]
    transcript, plan_args, rejected = [], None, False
    for _, said in CASES[case]:
        messages.append({"role": "user", "content": said})
        transcript.append(f"司机: {said}")
        for _ in range(4):
            m = chat(messages)
            calls = m.get("tool_calls") or []
            if m.get("content"):
                transcript.append(f"她: {m['content']}")
            messages.append({k: v for k, v in m.items() if k in ("role", "content", "tool_calls")})
            if not calls:
                break
            for c in calls:
                name, argtext = c["function"]["name"], c["function"]["arguments"]
                transcript.append(f"调用 {name} {argtext}")
                if name == "find_events":
                    out = old_result() if arm == "old" else new_result()
                elif name == "plan_trip":
                    bad = code_check(json.loads(argtext or "{}")) if arm != "old" and not rejected else None
                    if bad:
                        rejected, out = True, bad
                        transcript.append(f"代码拒绝 {bad['next']}")
                    else:
                        plan_args, out = plan_args or argtext, RUNNING
                else:
                    out = {"ok": True, "next": "按结果说一句"}
                messages.append({"role": "tool", "tool_call_id": c["id"], "content": json.dumps(out, ensure_ascii=False)})
        if plan_args:
            break
    return plan_args, transcript, rejected


THINKING = [""]
LIVE_URL = "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent"


async def run_live(key, model, instructions, tools, case, arm, log, usage):
    """Same replay on a Gemini Live voice model (audio out, transcript read), one session, turn by turn."""
    decls = [{"name": t["function"]["name"], "description": t["function"]["description"],
              "parametersJsonSchema": t["function"]["parameters"]} for t in tools]
    gen = {"responseModalities": ["AUDIO"]}
    if THINKING[0]:
        gen["thinkingConfig"] = {"thinkingLevel": THINKING[0]}
    setup = {"setup": {"model": "models/" + model, "generationConfig": gen,
                       "systemInstruction": {"parts": [{"text": instructions}]},
                       "tools": [{"functionDeclarations": decls}], "outputAudioTranscription": {}}}
    transcript, plan_args, rejected = [], None, False
    async with websockets.connect(LIVE_URL, additional_headers={"x-goog-api-key": key}, max_size=None,
                                  open_timeout=30) as ws:
        async def send(o):
            log.write(json.dumps({"dir": "out", "t": time.time(), "event": o}, ensure_ascii=False) + "\n")
            await ws.send(json.dumps(o, ensure_ascii=False))

        await send(setup)
        first = json.loads(await asyncio.wait_for(ws.recv(), 30))
        log.write(json.dumps({"dir": "in", "t": time.time(), "event": first}, ensure_ascii=False) + "\n")
        turns = real_history(arm) if case == "R" else [{"role": "user", "parts": [{"text": n}]}
                                                          for n in [NOW, SCREEN_OFF] + EXTRA_NOTES.get(case, [])]
        await send({"clientContent": {"turns": turns, "turnComplete": False}})
        for _, said in CASES[case]:
            await send({"clientContent": {"turns": [{"role": "user", "parts": [{"text": said}]}], "turnComplete": True}})
            transcript.append(f"司机: {said}")
            text, deadline, wait = "", time.time() + 120, 45
            while time.time() < deadline:
                try:
                    raw = await asyncio.wait_for(ws.recv(), wait)
                except asyncio.TimeoutError:
                    break
                msg = json.loads(raw)
                sc = msg.get("serverContent") or {}
                slim = {k: v for k, v in msg.items() if k != "serverContent"}
                if sc:
                    slim["serverContent"] = {k: v for k, v in sc.items() if k != "modelTurn"}
                log.write(json.dumps({"dir": "in", "t": time.time(), "event": slim}, ensure_ascii=False) + "\n")
                if "usageMetadata" in msg:
                    usage.append(msg["usageMetadata"].get("totalTokenCount", 0))
                text += (sc.get("outputTranscription") or {}).get("text", "")
                if "toolCall" in msg:
                    wait = 45
                    resps = []
                    for c in msg["toolCall"].get("functionCalls", []):
                        name, cargs = c["name"], c.get("args", {})
                        argtext = json.dumps(cargs, ensure_ascii=False)
                        transcript.append(f"调用 {name} {argtext}")
                        if name == "find_events":
                            out = old_result() if arm == "old" else new_result()
                        elif name == "plan_trip":
                            bad = code_check(cargs) if arm != "old" and case != "R" and not rejected else None
                            if bad:
                                rejected, out = True, bad
                                transcript.append(f"代码拒绝 {bad['next']}")
                            else:
                                plan_args, out = plan_args or argtext, RUNNING
                        else:
                            out = {"ok": True, "next": "按结果说一句"}
                        resps.append({"id": c["id"], "name": name, "response": out})
                    await send({"toolResponse": {"functionResponses": resps}})
                if sc.get("turnComplete"):
                    if text:
                        transcript.append(f"她: {text}")
                    text = ""
                    if plan_args:
                        break
                    wait = 8  # after a turn, a tool response may start another; stop after 8 s of quiet
            if plan_args:
                break
    return plan_args, transcript, rejected


async def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--setup", default="specs/contracts/agent-setup-parts/13.0.0.json")
    ap.add_argument("--model", default="qwen-audio-3.1-realtime-plus")
    ap.add_argument("--plan", default="F:old:1")
    ap.add_argument("--gap", type=float, default=20)
    ap.add_argument("--max-calls", type=int, default=12, help="most sessions this run may open (F-18 §32 item 6)")
    ap.add_argument("--text", action="store_true", help="run on a text model (compatible chat) instead of realtime")
    ap.add_argument("--thinking", default="", help="Live: generationConfig.thinkingConfig.thinkingLevel (extended-thinking needs it)")
    ap.add_argument("--live", action="store_true", help="Gemini Live voice model (bidi), GEMINI_API_KEY")
    ap.add_argument("--gemini", action="store_true", help="with --text: Gemini's OpenAI-compatible endpoint, GEMINI_API_KEY")
    ap.add_argument("--real", default="", help="case R: JSON with the record's find_events and plan_trip results")
    a = ap.parse_args()
    if a.real:
        REAL.update(json.load(open(a.real, encoding="utf-8")))
    GEMINI[0] = a.gemini or a.live
    THINKING[0] = a.thinking
    var = "GEMINI_API_KEY" if GEMINI[0] else "DASHSCOPE_API_KEY_CN"
    key = (os.environ.get(var) or sys.exit(f"{var} is not set")).strip()
    setup = json.load(open(a.setup, encoding="utf-8"))
    instructions, tools = instructions_and_tools(setup, "gentle", True)
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    RAW.mkdir(parents=True, exist_ok=True)
    raw, res_path = RAW / f"{stamp}-event_hall_poc.jsonl", RAW / f"{stamp}-event_hall_poc-results.json"
    results, first = [], True
    with open(raw, "w", encoding="utf-8") as log:
        for spec in a.plan.split(","):
            case, arm, n = spec.split(":")
            for r in range(int(n)):
                if len(results) >= a.max_calls:
                    print(f"stopped at --max-calls {a.max_calls}"); break
                if not first:
                    await asyncio.sleep(a.gap)
                first = False
                log.write(json.dumps({"case": case, "arm": arm, "run": r + 1}, ensure_ascii=False) + "\n")
                usage = []
                try:
                    plan, tr, rej = await (run_live if a.live else run_text if a.text else run)(key, a.model, instructions, {"new": new_tools, "strict": strict_tools}.get(arm, lambda t: t)(tools),
                                              case, arm, log, usage)
                    v = verdict(case, arm, plan)
                except Exception as e:
                    plan, tr, rej, v = None, [], False, f"ERROR {e}"[:300]
                res = {"case": case, "arm": arm, "run": r + 1, "verdict": v, "plan_trip": plan, "rejected_once": rej,
                       "tokens": sum(usage), "transcript": tr}
                results.append(res)
                print(f"{case:>2} {arm} run{r + 1}: {v} rejected={rej} tokens={sum(usage)}\n    plan_trip={plan}")
                json.dump(results, open(res_path, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
                if "quota" in v.lower():
                    print("stopped: quota"); print(f"raw: {raw}"); return
    print(f"raw: {raw}\nresults: {res_path}")


if __name__ == "__main__":
    asyncio.run(main())
