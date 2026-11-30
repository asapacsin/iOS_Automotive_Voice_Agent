"""PoC 2026-11-30: live-info §46 item 6's venue/hour call with `venue` as an array, each venue with city, quote, source.
Excerpts: the 8 saved AIE Tavily results as [S1]..[S8]. qwen3.5-omni-flash, Beijing compatible-mode, json_object.
Raw saved to D:/ndlogs/search-raw."""
import json, os, re, time, urllib.request
RAW_IN = "D:/ndlogs/search-raw/20261126-094923-tavily_recall.jsonl"
seen, res = set(), []
for line in open(RAW_IN, encoding="utf-8"):
    for r in (json.loads(line).get("response") or {}).get("results", []):
        if "AIE" in r.get("title", "") + r.get("content", "") and r["url"] not in seen:
            seen.add(r["url"]); res.append(r)
ex = "\n\n".join(f"[S{i + 1}] {r['title']}\n{r['content']}" for i, r in enumerate(res[:8]))
prompt = ("Event: 2026全球智能制造与电子产品博览会（AIE电子展） (2026-12-03 to 2026-12-05).\nBelow are excerpts from several web sources, each marked [S<number>]. "
          "Using only them, give this event's venues and its start time of day. When the event is held at more than one venue, list each venue separately with its city. "
          "For an exhibition or fair with daily opening hours, give the opening time and set time_kind to \"opening\"; for a show or race, the start time and time_kind \"start\". "
          "Each answer needs the exact text of the source that states it for THIS event, copied word for word, and that source's number. Empty when no source states it for this event. "
          "Answer in JSON only: {\"venues\": [{\"name\": \"\", \"city\": \"\", \"quote\": \"\", \"source\": 0}], \"start_time\": \"HH:MM\", \"time_kind\": \"start\", \"time_quote\": \"\", \"time_source\": 0}\n\n" + ex)
key = os.environ["DASHSCOPE_API_KEY_CN"].strip()
out = f"D:/ndlogs/search-raw/{time.strftime('%Y%m%d-%H%M%S')}-venues_quote_poc.jsonl"
norm = lambda s: re.sub(r"[\s\W_]+", "", s)
srcs = [norm(r["title"] + r["content"]) for r in res[:8]]
tok = 0
for run in range(3):
    body = {"model": "qwen3.5-omni-flash", "messages": [{"role": "user", "content": prompt}], "response_format": {"type": "json_object"}, "stream": False}
    req = urllib.request.Request("https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions", json.dumps(body).encode(),
                                 {"Authorization": f"Bearer {key}", "Content-Type": "application/json"})
    try:
        r = json.loads(urllib.request.urlopen(req, timeout=90).read())
    except urllib.error.HTTPError as e:
        print("HTTP", e.code, e.read()[:300]); break
    open(out, "a", encoding="utf-8").write(json.dumps({"run": run + 1, "request": body, "response": r}, ensure_ascii=False) + "\n")
    tok += r.get("usage", {}).get("total_tokens", 0)
    a = json.loads(r["choices"][0]["message"]["content"])
    for v in a.get("venues", []):
        s = int(v.get("source") or 0)
        quoted = 1 <= s <= len(srcs) and norm(v.get("quote", "")) in srcs[s - 1]
        print(f"run {run + 1}: {v.get('name')} | {v.get('city')} | quote in S{s}: {quoted}")
print(f"tokens={tok} raw={out}")
