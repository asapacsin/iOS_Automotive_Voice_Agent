#!/usr/bin/env python3
"""T-095f evidence probe (F-26 §5 item 10): does an English-mode trip lookup still place stops?

English mode sends the planner's Chinese `query` to 高德 `/v3/place/text` with `language=en` (AmapWebClient
englishPaths). The open question (review of 321e9ec0): does 高德 then answer English names, so the trip name check
(Chinese query vs found name) drops every result, or does v3 ignore `language` (as v3 driving does)?

For each (city, planner query) it sends the app's request three ways and prints the top names and whether a
containment name check (close to TripNameMatch) accepts the top result:
  zh     /v3/place/text, no language       (Chinese mode today)
  en_v3  /v3/place/text, language=en       (English mode today)
  en_v5  /v5/place/text, language=en       (for comparison)
Free 高德 Web服务 quota, 3 calls per name (~60 calls). Run where the key is (never commit it):
    AMAP_WEB_KEY=... python3 scripts/amap_english_lookup_probe.py > amap_english_probe.tsv
"""
import json, os, re, sys, time, urllib.parse, urllib.request

NAMES = [  # (city, query as the planner writes it: the Chinese map name)
    ("北京", "故宫博物院"), ("北京", "八达岭长城"), ("北京", "南锣鼓巷"), ("上海", "外滩"), ("上海", "豫园"),
    ("杭州", "西湖"), ("杭州", "灵隐寺"), ("广州", "广州塔"), ("广州", "陈家祠"), ("成都", "宽窄巷子"),
    ("成都", "成都大熊猫繁育研究基地"), ("西安", "秦始皇兵马俑博物馆"), ("深圳", "世界之窗"), ("澳门", "大三巴牌坊"),
    ("青岛", "栈桥"), ("厦门", "鼓浪屿"), ("南京", "中山陵"), ("苏州", "拙政园"), ("重庆", "洪崖洞"), ("天津", "天津之眼"),
]
WAYS = (("zh", "/v3/place/text", None), ("en_v3", "/v3/place/text", "en"), ("en_v5", "/v5/place/text", "en"))


def norm(s):  # close to TranscriptText.normalize: lowercase, no spaces or punctuation
    return re.sub(r"[\s\W_]+", "", s.lower())


def accepts(asked, found):
    a, f = norm(asked), norm(found)
    return bool(a and f) and (a in f or f in a)


def ask(key, path, city, query, language):
    q = {"key": key, "keywords": query, "city": city, "citylimit": "true"}
    if path.startswith("/v3"):
        q.update({"offset": "5", "page": "1", "extensions": "base"})
    else:
        q.update({"page_size": "5", "page_num": "1"})
    if language:
        q["language"] = language
    with urllib.request.urlopen("https://restapi.amap.com" + path + "?" + urllib.parse.urlencode(q), timeout=10) as r:
        d = json.load(r)
    if d.get("status") != "1":
        return "error:" + str(d.get("info")), []
    return "ok", [p.get("name", "") for p in d.get("pois", [])][:5]


def main():
    key = os.environ.get("AMAP_WEB_KEY")
    if not key:
        sys.exit("set AMAP_WEB_KEY to the 高德 Web服务 key")
    print("city\tquery\tway\tstatus\ttop_accepted\ttop5")
    tally = {w: [0, 0] for w, _, _ in WAYS}
    for city, query in NAMES:
        for way, path, lang in WAYS:
            try:
                status, names = ask(key, path, city, query, lang)
            except Exception as e:  # network or JSON
                status, names = "error:" + type(e).__name__, []
            ok = bool(names) and accepts(query, names[0])
            tally[way][0] += ok
            tally[way][1] += 1
            print(f"{city}\t{query}\t{way}\t{status}\t{'yes' if ok else 'no'}\t{' | '.join(names)}")
            time.sleep(0.35)
    for way, (ok, n) in tally.items():
        print(f"# {way}: top result accepted by the name check {ok}/{n}", file=sys.stderr)


if __name__ == "__main__":
    main()
