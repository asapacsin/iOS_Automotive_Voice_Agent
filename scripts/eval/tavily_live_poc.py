"""PoC 2026-11-30 (F-18 §47): Tavily as the `web_search` (live) provider. Search only, no model.
For each real query from the phone records: one Tavily search with include_answer "basic" and one with "advanced"
(search_depth basic both), so the two answers can be compared by hand: language, whether the fact asked is in it,
dates. Every response is kept whole in D:/ndlogs/search-raw/<time>-tavily_live_poc.jsonl (owner rule 2026-11-26);
the report is rebuilt from that file.
Usage: python -I -X utf8 tavily_live_poc.py            (key: user env TAVILY_API_KEY; one credit per search)
       python -I -X utf8 tavily_live_poc.py --from <jsonl>
"""
import json, os, sys, time, urllib.request

QUERIES = [  # web_search queries she sent on the phone (D:/ndrecords, 2026-11-13..30), plus the fuel-price control
    "珠海长隆海洋王国门票价格",
    "珠海长隆企鹅酒店包含早餐吗",
    "2026全球智能制造与电子产品博览会介绍",
    "第十六届中国航展时间",
    "珠海今天92号汽油价格",
    "珠海 最新 新闻",
    "珠海迪士尼生活馆是什么地方",
    "路环葡挞",
]

def search(query, answer, key):
    body = {"query": query, "max_results": 5, "search_depth": "basic", "include_answer": answer}
    req = urllib.request.Request("https://api.tavily.com/search", json.dumps(body).encode(),
                                 {"Content-Type": "application/json", "Authorization": f"Bearer {key}"})
    t0 = time.time()
    resp = json.loads(urllib.request.urlopen(req, timeout=30).read())
    return {"request": body, "response": resp, "ms": int((time.time() - t0) * 1000)}

def report(rows):
    for r in rows:
        resp = r["response"]
        print(f"\n### {r['request']['query']}  answer={r['request']['include_answer']}  {r['ms']} ms")
        print("answer:", (resp.get("answer") or "(none)")[:700])
        for x in resp.get("results", [])[:3]:
            print(f"  - {x.get('url', '')[:90]}\n    {(x.get('content') or '')[:160]!r}")

if "--from" in sys.argv:
    report([json.loads(l) for l in open(sys.argv[sys.argv.index("--from") + 1], encoding="utf-8")])
    sys.exit()
key = os.environ["TAVILY_API_KEY"].strip()
path = f"D:/ndlogs/search-raw/{time.strftime('%Y%m%d-%H%M%S')}-tavily_live_poc.jsonl"
rows = []
with open(path, "a", encoding="utf-8") as out:
    for q in QUERIES:
        for a in ("basic", "advanced"):
            row = search(q, a, key)
            out.write(json.dumps(row, ensure_ascii=False) + "\n"); out.flush()
            rows.append(row)
report(rows)
print(f"\nraw: {path}")
