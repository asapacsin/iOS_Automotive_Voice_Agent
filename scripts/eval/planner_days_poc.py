#!/usr/bin/env python3
"""PoC (owner 2026-11-29): a change to a saved trip keeps its number of days only if the planner is told it may not.

Replays two real planner moments from build 8ef9eb9's records on the app's planner (qwen3.8-max-0902, compatible
chat, json_object, the app's system text read from TripPlannerShape.swift):
  C (record 20261129-101218): a saved 2-day plan + 「在行程中加入澳门的2026全球智能制造与电子产品博览会。」 -> round 1 gave 3 days.
  B (record 20261129-102412): the planner's own 2-day round 1 for 「取消第三天，把珠海渔女、情侣路和圆明新园移到第二天」 and the
    real counts (day 2 577 of 480 min) -> round 2 gave 3 days.
Arms: base (the app's messages as built) / lock (the day count stated as fixed in the request and in the counts).
PASS: the answer has the saved plan's day count. Every request and answer is saved to D:/ndlogs/search-raw/.

Usage: python scripts/eval/planner_days_poc.py --runs 3 [--max-calls 12]   Key: DASHSCOPE_API_KEY_CN (free quota).
"""
import argparse, datetime, json, os, pathlib, re, sys, time, urllib.error, urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[2]
REC = pathlib.Path("D:/ndrecords/8ef9eb9")
RAW = pathlib.Path("D:/ndlogs/search-raw")
URL = "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions"
MODEL = "qwen3.8-max-0902"

src = (ROOT / "Packages/NovaCore/Sources/NovaNav/Trip/TripPlannerShape.swift").read_text(encoding="utf-8")
SYSTEM = "\n".join(l[4:] if l.startswith("    ") else l for l in
                   re.search(r'public static let system = """\n(.*?)\n    """', src, re.S).group(1).split("\n"))
CLOSE = re.search(r'countsClose = "(.*?)"', src).group(1)


def rec_line(name, ts, kind):
    for l in (REC / name).read_text(encoding="utf-8").splitlines():
        if l.startswith(f"{ts} trip planner text {kind}="):
            return l.split(f"{kind}=", 1)[1]
    raise KeyError((name, ts, kind))


def events_line():
    """The events line (§64 item 3) from the record's find_events result."""
    r = (REC / "20261129-101218.txt").read_text(encoding="utf-8").splitlines()
    l = next(x for x in r if x.startswith("52866 tool-result find_events"))
    ev = json.loads(l[l.index("{"):])["events"]
    out = []
    for e in ev:
        m = re.match(r"场馆：([^；]*)；日期：([0-9-]+)–([0-9-]+)", e["facts"])
        out.append({"name": e["name"], "venue": m.group(1) if m else "未找到", "city": e["city"],
                    "start": m.group(2) if m else "未找到", "end": m.group(3) if m else "未找到"})
    return "\n这几天开放的活动（只能排在开放的日子）：" + json.dumps(out, ensure_ascii=False, separators=(",", ":"))


def lock_line(n):
    return f"\n天数：{n}天（司机定的，不能加减天；排不下就去掉或缩短景点，在 note 里说）"


def case_c(arm):
    plan = rec_line("20261129-101218.txt", "66228", "plan")  # the saved 2-day plan
    asked = {"events": ["e2"], "text": "把澳门的2026全球智能制造与电子产品博览会加到行程里，我下周末去。"}
    first = ("现在的行程：" + plan + "\nasked: " + json.dumps(asked, ensure_ascii=False, separators=(",", ":"))
             + "\n司机要改：「在行程中加入澳门的2026全球智能制造与电子产品博览会。」" + events_line())
    if arm == "lock":
        first += lock_line(2)
    return [{"role": "user", "content": first}], 2


def case_b(arm):
    before = rec_line("20261129-102412.txt", "57889", "plan")  # the saved plan before the change (3 days)
    r1 = rec_line("20261129-102412.txt", "91977", "plan")      # planner round 1: 2 days
    counts = rec_line("20261129-102412.txt", "91977", "counts")
    first = "现在的行程：" + before + "\n司机要改：「取消第三天，把珠海渔女、情侣路和圆明新园移到第二天」"
    if counts.endswith(CLOSE):
        counts = counts[: -len(CLOSE)]
    if arm == "lock":
        first += lock_line(2)
        counts += "天数必须是2天；超出预算就去掉或缩短景点，不能加天。"
    return [{"role": "user", "content": first}, {"role": "assistant", "content": r1},
            {"role": "user", "content": counts + CLOSE}], 2


def ask(key, messages, log):
    body = {"model": MODEL, "messages": [{"role": "system", "content": SYSTEM}] + messages,
            "response_format": {"type": "json_object"}, "enable_thinking": False}
    log.write(json.dumps({"dir": "out", "t": time.time(), "body": body}, ensure_ascii=False) + "\n")
    req = urllib.request.Request(URL, data=json.dumps(body, ensure_ascii=False).encode(), method="POST",
                                 headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json"})
    try:
        r = json.load(urllib.request.urlopen(req, timeout=120))
    except urllib.error.HTTPError as e:
        err = e.read().decode("utf-8", "replace")
        log.write(json.dumps({"dir": "in", "t": time.time(), "http": e.code, "error": err}, ensure_ascii=False) + "\n")
        raise RuntimeError(err[:300])
    log.write(json.dumps({"dir": "in", "t": time.time(), "resp": r}, ensure_ascii=False) + "\n")
    return r["choices"][0]["message"]["content"], (r.get("usage") or {}).get("total_tokens", 0)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--runs", type=int, default=3)
    ap.add_argument("--max-calls", type=int, default=12, help="most planner calls this run may make (F-18 §32 item 6)")
    ap.add_argument("--only", default="C,B")
    ap.add_argument("--reject", action="store_true", help="§76 item 3: reject another day count and ask again")
    ap.add_argument("--arms", default="base,lock")
    ap.add_argument("--rounds", type=int, default=3, help="most answers per case with --reject")
    a = ap.parse_args()
    key = (os.environ.get("DASHSCOPE_API_KEY_CN") or sys.exit("DASHSCOPE_API_KEY_CN is not set")).strip()
    RAW.mkdir(parents=True, exist_ok=True)
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    calls, results = 0, []
    with open(RAW / f"{stamp}-planner_days_poc.jsonl", "w", encoding="utf-8") as log:
        for cid, build in (("C", case_c), ("B", case_b)):
            if cid not in a.only.split(","):
                continue
            for arm in a.arms.split(","):
                for run in range(a.runs):
                    if calls >= a.max_calls:
                        print(f"stopped at --max-calls {a.max_calls}"); break
                    calls += 1
                    msgs, want = build(arm)
                    log.write(json.dumps({"case": cid, "arm": arm, "run": run + 1}) + "\n")
                    try:
                        text, tok = ask(key, msgs, log)
                        plan = json.loads(text)
                        days = len(plan.get("days") or [])
                        got = [days]
                        # §76 item 3: code rejects another count; the next round is told (up to --rounds answers)
                        while a.reject and days != want and len(got) < a.rounds and calls < a.max_calls:
                            calls += 1
                            msgs = msgs + [{"role": "assistant", "content": text},
                                           {"role": "user", "content": f"天数要{want}天，你写了{days}天。" + CLOSE}]
                            text, t2 = ask(key, msgs, log)
                            tok += t2
                            plan = json.loads(text)
                            days = len(plan.get("days") or [])
                            got.append(days)
                        v = ("PASS" if days == want else "FAIL") + (f" rounds={got}" if a.reject else "")
                        names = [[s.get("name") for s in d.get("sights", [])] for d in plan.get("days", [])]
                        note = plan.get("note", "")
                    except Exception as e:  # keep going; the error is in the raw log
                        v, days, tok, names, note = f"ERROR {e}"[:200], None, 0, [], ""
                        if "quota" in str(e).lower() or "FreeTierOnly" in str(e):
                            print("stopped: quota"); return
                    results.append({"case": cid, "arm": arm, "run": run + 1, "verdict": v, "days": days, "tokens": tok,
                                    "sights": names, "note": note})
                    print(f"{cid} {arm} run{run + 1}: {v} days={days} tokens={tok} | {names} | note={note[:80]}")
    json.dump(results, open(RAW / f"{stamp}-planner_days_poc-results.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main()
