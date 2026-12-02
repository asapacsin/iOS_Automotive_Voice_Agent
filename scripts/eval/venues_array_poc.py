"""PoC 2026-11-30: does the event extraction write a multi-venue event as a `venues` array (each with its city)?
Input: the saved Tavily results about AIE电子展 (D:/ndlogs/search-raw/20261126-094923-tavily_recall.jsonl).
System text: TavilyEventRun.system with `venue`/`city` replaced by `venues: [{name, city}]`. qwen3.8-max-0902 on the
Beijing key (DASHSCOPE_API_KEY_CN), thinking off, json_object. Raw responses saved to D:/ndlogs/search-raw."""
import argparse, json, os, sys, time, urllib.request

RAW_IN = "D:/ndlogs/search-raw/20261126-094923-tavily_recall.jsonl"
URL = "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions"
MODEL = "qwen3.8-max-0902"
SHAPE = '{"events": [{"name": "", "start": "YYYY-MM-DD", "end": "YYYY-MM-DD", "start_time": "HH:MM or empty", "venues": [{"name": "", "city": ""}], "ticket": "", "source_url": ""}]}'
SYSTEM = f"Extract the event information. Answer in JSON.\n{SHAPE}\ntoday: 2026-11-30\nfrom: 2026-11-30\nto: 2026-12-07"
ap = argparse.ArgumentParser()
ap.add_argument("runs", nargs="?", type=int, default=3)
ap.add_argument("--max-calls", type=int, default=3, help="most model calls this run may send (F-18 §32 item 6)")
ap.add_argument("--yes", action="store_true", help="start without asking")
args = ap.parse_args()
RUNS = min(args.runs, args.max_calls)
print(f"planned calls: {RUNS} to {MODEL} (--max-calls {args.max_calls})")
if not args.yes and input("send? [y/N] ").strip().lower() != "y":
    sys.exit("not sent")

seen, results = set(), []
for line in open(RAW_IN, encoding="utf-8"):
    for r in (json.loads(line).get("response") or {}).get("results", []):
        if ("AIE" in r.get("title", "") + r.get("content", "")) and r["url"] not in seen:
            seen.add(r["url"]); results.append(r)
user = "\n\n".join(f"[{i + 1}] {r['title']}\n{r['url']}\n{r['content']}" for i, r in enumerate(results[:8]))

key = os.environ["DASHSCOPE_API_KEY_CN"].strip()
out = f"D:/ndlogs/search-raw/{time.strftime('%Y%m%d-%H%M%S')}-venues_array_poc.jsonl"
total = 0
for run in range(RUNS):
    body = {"model": MODEL, "messages": [{"role": "system", "content": SYSTEM}, {"role": "user", "content": user}],
            "response_format": {"type": "json_object"}, "enable_thinking": False, "stream": False}
    req = urllib.request.Request(URL, json.dumps(body).encode(), {"Authorization": f"Bearer {key}", "Content-Type": "application/json"})
    try:
        resp = json.loads(urllib.request.urlopen(req, timeout=90).read())
    except urllib.error.HTTPError as e:
        resp = {"error": e.code, "body": e.read().decode(errors="replace")}
    with open(out, "a", encoding="utf-8") as f:
        f.write(json.dumps({"run": run + 1, "request": body, "response": resp}, ensure_ascii=False) + "\n")
    if "error" in resp:
        print(f"run {run + 1}: HTTP {resp['error']} {resp['body'][:300]}"); break
    total += resp.get("usage", {}).get("total_tokens", 0)
    events = json.loads(resp["choices"][0]["message"]["content"]).get("events", [])
    for e in events:
        if "AIE" in e.get("name", "") or "智能制造" in e.get("name", ""):
            print(f"run {run + 1}: {e['name']} {e.get('start')}..{e.get('end')} venues={json.dumps(e.get('venues'), ensure_ascii=False)}")
print(f"inputs={len(results[:8])} tokens={total} raw={out}")
