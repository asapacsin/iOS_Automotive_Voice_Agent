#!/usr/bin/env python3
"""PoC for F-26 §5 item 10 (trip planning in English): with one added line, does the app's trip planner write the
shown texts (`name`, `stay.name`, `note`) in English while the map texts (`location`, `query`) stay the Chinese names
高德 finds?

Arms: base (the app's system text from TripPlannerShape.swift, the driver's words in English) / en (the same plus
EN_LINE). One planner round per run (the first answer; code counts are not modelled). Checks per answer: valid JSON,
the asked number of days, every shown text without Han characters, every place in mainland China/HK/Macau with a
`location` or `query` in Chinese.
Every request and answer is saved to D:/ndlogs/search-raw/<time>-planner_english_poc.jsonl.

Usage: python -X utf8 scripts/eval/planner_english_poc.py [--runs 3] [--max-calls 12] [--model deepseek-v4.1-flash]
Key: DASHSCOPE_API_KEY_CN (Beijing free quota; check Stop-on-Exhaust is on first).
"""
import argparse, json, os, pathlib, re, time, urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[2]
URL = "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions"
p = argparse.ArgumentParser()
p.add_argument("--runs", type=int, default=3)
p.add_argument("--max-calls", type=int, default=12)
p.add_argument("--model", default="deepseek-v4.1-flash")
p.add_argument("--arms", default="base,en")
a = p.parse_args()

# F-27: the planner prompt moved from TripPlannerShape.swift into the zh language pack (comment lines start with #).
src = (ROOT / "specs/contracts/languages/zh/prompts/trip-planner.txt").read_text(encoding="utf-8")
SYSTEM = "\n".join(l for l in src.replace("\r\n", "\n").split("\n") if not l.startswith("#")).strip("\n")
EN_LINE = ("- 应用语言是英文：name、stay 的 name 和 note 用英文写（司机看的）；location 每个都要写，location 和 query 照旧用地图上的"
           "简体中文名（只用来搜地图）；event 的 title 照活动表原样写。")
KEY = os.environ["DASHSCOPE_API_KEY_CN"].strip()
STAMP = time.strftime("%Y%m%d-%H%M%S")
RAW = open(f"D:/ndlogs/search-raw/{STAMP}-planner_english_poc.jsonl", "a", encoding="utf-8")

def asked(text, days, city, must=()):
    return {"text": text, "must": list(must), "days": days, "city": city, "notes": []}
CASES = {
    "P1 Macau one day": asked("Plan a one-day trip in Macau for me.", 1, "澳门"),
    "P2 Zhuhai+Macau two days": asked("Two days in Zhuhai and Macau this weekend, I want to see the Ruins of St. Paul's.",
                                      2, "珠海", ["Ruins of St. Paul's"]),
}
HAN = re.compile(r"[\u3400-\u9fff]")

def check(answer, want_days):
    try:
        plan = json.loads(answer)
    except Exception:
        return {"json": False}
    days = plan.get("days") or []
    shown, mapped, places = [], 0, 0
    for d in days:
        for s in d.get("sights") or []:
            places += 1
            shown.append(s.get("name") or "")
            if HAN.search((s.get("location") or "") + (s.get("query") or "")): mapped += 1
        st = d.get("stay")
        if st:
            places += 1
            shown.append(st.get("name") or "")
            if HAN.search((st.get("location") or "") + (st.get("query") or "")): mapped += 1
    shown.append(plan.get("note") or "")
    return {"json": True, "days_ok": len(days) == want_days,
            "shown_english": sum(1 for x in shown if x and not HAN.search(x)), "shown": sum(1 for x in shown if x),
            "map_chinese": mapped, "places": places, "names": [x for x in shown if x][:8]}

calls = 0
for case, ask in CASES.items():
    for arm in a.arms.split(","):
        for run in range(a.runs):
            if calls >= a.max_calls: raise SystemExit(f"stopped at --max-calls {a.max_calls}")
            calls += 1
            system = SYSTEM + ("\n" + EN_LINE if arm == "en" else "")
            user = f"司机说：「{ask['text']}」\nasked: " + json.dumps(ask, ensure_ascii=False)
            body = {"model": a.model, "messages": [{"role": "system", "content": system}, {"role": "user", "content": user}],
                    "response_format": {"type": "json_object"}, "enable_thinking": False, "stream": False}
            req = urllib.request.Request(URL, json.dumps(body).encode(), {"Content-Type": "application/json",
                                                                          "Authorization": f"Bearer {KEY}"})
            t0 = time.time()
            try:
                resp = json.loads(urllib.request.urlopen(req, timeout=60).read())
            except urllib.error.HTTPError as e:  # show the service's reason (no key in it), then stop
                raise SystemExit(f"HTTP {e.code}: {e.read().decode('utf-8', 'replace')[:300]}")
            answer = resp["choices"][0]["message"]["content"]
            res = check(answer, ask["days"])
            RAW.write(json.dumps({"case": case, "arm": arm, "run": run + 1, "request": body, "response": resp,
                                  "ms": int((time.time() - t0) * 1000), "check": res}, ensure_ascii=False) + "\n"); RAW.flush()
            print(f"[{case}] {arm} {run+1}: {res} tokens={resp.get('usage', {}).get('total_tokens')}", flush=True)
print(f"raw: D:/ndlogs/search-raw/{STAMP}-planner_english_poc.jsonl")
