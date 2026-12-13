#!/usr/bin/env python3
"""amap-poc: does the English app version work on 高德? One run over every request English mode changes.

F-26 (app-language) §5 items 8-10 send `language=en` to 高德. This probe sends the app's own requests both ways
(Chinese mode, English mode) and scores what an English-speaking driver would get:

  A  place text   /v3/place/text  (named search, trip lookups)   en name? Han left? same POI as Chinese mode?
                                   trip name check (§77, TripSar.score >= 0.75) on the English name vs on the
                                   Chinese name of the same POI id (the candidate fix for the T-095f blocker)
  B  place around /v3/place/around (加油站/停车场/咖啡 near the car) en names, Han left
  C  regeo        /v3/geocode/regeo (where am I)                  en address, Han left
  D  driving      /v5/direction/driving language=en show_fields=cost,navi,polyline
                                   steps with a Han character in action / assistant_action / road_name, and the
                                   sentence item 8 builds (「In {distance}, {action}{ onto {road}}{, then {assist}}.」)

Free 高德 Web服务 quota, about 70 calls. Run where the key is (never commit it):
    AMAP_WEB_KEY=... python3 scripts/amap_english_poc.py --out <dir>
Writes <dir>/amap_english_poc.jsonl (raw answers) and <dir>/amap_english_poc.md (summary). Python stdlib only.
"""
import argparse, json, os, re, sys, time, unicodedata, urllib.parse, urllib.request

BASE = "https://restapi.amap.com"
HAN = re.compile(r"[㐀-鿿豈-﫿]")

# A: (city, the Chinese map name the model / planner sends). Mainland + Macau (高德 counts Macau as abroad).
PLACES = [
    ("北京", "故宫博物院"), ("北京", "八达岭长城"), ("北京", "南锣鼓巷"), ("北京", "首都国际机场"),
    ("上海", "外滩"), ("上海", "豫园"), ("上海", "上海虹桥站"), ("杭州", "西湖"), ("杭州", "灵隐寺"),
    ("广州", "广州塔"), ("广州", "陈家祠"), ("成都", "宽窄巷子"), ("成都", "成都大熊猫繁育研究基地"),
    ("西安", "秦始皇兵马俑博物馆"), ("深圳", "世界之窗"), ("珠海", "珠海站"), ("珠海", "华发商都"),
    ("珠海", "长隆海洋王国"), ("厦门", "鼓浪屿"), ("南京", "中山陵"), ("苏州", "拙政园"), ("重庆", "洪崖洞"),
    ("天津", "天津之眼"), ("青岛", "栈桥"), ("珠海", "海底捞"), ("澳门", "大三巴牌坊"), ("澳门", "澳门旅游塔"),
]
# B: (label, lng,lat, keyword)
AROUND = [
    ("珠海 拱北", "113.5490,22.2210", "加油站"), ("珠海 拱北", "113.5490,22.2210", "停车场"),
    ("北京 国贸", "116.4613,39.9087", "咖啡"), ("上海 人民广场", "121.4737,31.2304", "加油站"),
    ("深圳 福田", "114.0579,22.5431", "充电站"),
]
# C: (label, lng,lat)
REGEO = [
    ("北京 天安门", "116.3975,39.9087"), ("上海 外滩", "121.4903,31.2401"), ("珠海 情侣路", "113.5767,22.2707"),
    ("杭州 西湖", "120.1485,30.2421"), ("广州 天河", "113.3245,23.1192"), ("G4 高速 (rural)", "113.9140,23.0890"),
]
# D: (label, origin lng,lat, destination lng,lat)
ROUTES = [
    ("珠海站 → 长隆海洋王国", "113.5485,22.2155", "113.5466,22.1007"),
    ("北京 国贸 → 首都机场 T3", "116.4613,39.9087", "116.6143,40.0533"),
    ("上海 人民广场 → 虹桥站", "121.4737,31.2304", "121.3207,31.1940"),
    ("广州塔 → 白云机场", "113.3245,23.1064", "113.3080,23.3924"),
    ("杭州 西湖 → 灵隐寺", "120.1485,30.2421", "120.1013,30.2417"),
]


def simplified(s):
    return s.lower()  # names are compared as sent; Hant-Hans only matters for SAR text, not this probe


def core(s):  # TripSar.matchCore: no spaces, punctuation or symbols
    return "".join(c for c in simplified(s) if not (c.isspace() or unicodedata.category(c)[0] in "PS"))


def score(asked, found):  # TripSar.score: longest shared run over the asked core's length
    a, b = core(asked), core(found)
    if not a or not b:
        return 0.0
    best, row = 0, [0] * (len(b) + 1)
    for i in range(1, len(a) + 1):
        prev = 0
        for j in range(1, len(b) + 1):
            keep = row[j]
            row[j] = prev + 1 if a[i - 1] == b[j - 1] else 0
            best = max(best, row[j])
            prev = keep
    return best / len(a)


def has_han(s):
    return bool(s and HAN.search(s))


class Amap:
    def __init__(self, key, raw):
        self.key, self.raw, self.calls = key, raw, 0

    def get(self, tag, path, **q):
        q = {k: v for k, v in q.items() if v is not None}
        url = BASE + path + "?" + urllib.parse.urlencode({"key": self.key, **q})
        self.calls += 1
        try:
            with urllib.request.urlopen(url, timeout=12) as r:
                d = json.load(r)
        except Exception as e:  # network or JSON
            d = {"status": "0", "info": "client:" + type(e).__name__}
        self.raw.write(json.dumps({"tag": tag, "path": path, "query": q, "answer": d}, ensure_ascii=False) + "\n")
        time.sleep(0.35)  # under the free QPS
        ok = str(d.get("status")) == "1" or d.get("infocode") == "10000"
        return ok, d


def place_text(amap, city, kw, lang):
    q = dict(keywords=kw, city=city, citylimit="true", offset="5", page="1", extensions="base", language=lang)
    if city == "澳门":  # F-15b §68: a SAR lookup goes without the city limit
        q.update(city=None, citylimit="false")
    ok, d = amap.get("A", "/v3/place/text", **q)
    return ok, d.get("info"), [(p.get("id"), p.get("name", ""), p.get("address") or "") for p in d.get("pois", [])][:5]


def run_a(amap):
    rows = []
    for city, kw in PLACES:
        ok_zh, info_zh, zh = place_text(amap, city, kw, None)
        ok_en, info_en, en = place_text(amap, city, kw, "en")
        zh_by_id = {i: n for i, n, _ in zh}
        top = en[0] if en else (None, "", "")
        best_en = max((score(kw, n) for _, n, _ in en), default=0.0)
        # candidate fix: score the Chinese name of the same POI id (from the Chinese-mode answer)
        best_fix = max((score(kw, zh_by_id[i]) for i, _, _ in en if i in zh_by_id), default=0.0)
        rows.append(dict(
            city=city, kw=kw, ok=ok_en, info=info_en if not ok_en else "", zh_info=info_zh if not ok_zh else "",
            en_top=top[1], en_addr=top[2], zh_top=zh[0][1] if zh else "",
            same_top=bool(zh and en and zh[0][0] == en[0][0]),
            top_han=has_han(top[1]), addr_han=has_han(top[2]),
            check_en=best_en >= 0.75, check_fix=best_fix >= 0.75, check_zh=max((score(kw, n) for _, n, _ in zh), default=0) >= 0.75,
        ))
    return rows


def run_b(amap):
    rows = []
    for label, loc, kw in AROUND:
        ok, d = amap.get("B", "/v3/place/around", keywords=kw, location=loc, radius="3000", sortrule="distance",
                         offset="5", page="1", extensions="base", language="en")
        names = [p.get("name", "") for p in d.get("pois", [])][:5]
        rows.append(dict(label=label, kw=kw, ok=ok, info="" if ok else d.get("info"), names=names,
                         han=sum(has_han(n) for n in names)))
    return rows


def run_c(amap):
    rows = []
    for label, loc in REGEO:
        ok, d = amap.get("C", "/v3/geocode/regeo", location=loc, extensions="base", language="en")
        rc = d.get("regeocode") or {}
        addr = rc.get("formatted_address") or ""
        addr = addr if isinstance(addr, str) else ""
        comp = rc.get("addressComponent") or {}
        road = ((comp.get("streetNumber") or {}).get("street")) or ""
        road = road if isinstance(road, str) else ""
        rows.append(dict(label=label, ok=ok, info="" if ok else d.get("info"), addr=addr, road=road,
                         han=has_han(addr) or has_han(road)))
    return rows


def distance_words(m):  # item 8: 「300 metres」, 「1.4 kilometres」
    m = int(float(m or 0))
    if m < 1000:
        return f"{max(10, round(m / 10) * 10)} metres"
    km = round(m / 1000, 1)
    return f"{km:g} kilometre" + ("" if km == 1 else "s")


def lower_first(s):
    return s[:1].lower() + s[1:] if s else s


def sentence(step):  # item 8, built by code from the step
    navi = step.get("navi") or {}
    action, assist = navi.get("action") or "", navi.get("assistant_action") or ""
    road, dist = step.get("road_name") or "", distance_words(step.get("step_distance"))
    if assist.lower() == "arrival at destination":
        return f"In {dist}, you arrive at your destination."
    if not action:
        return f"In {dist}, continue" + (f" on {road}" if road else "") + "."
    s = f"In {dist}, {lower_first(action)}" + (f" onto {road}" if road else "")
    return s + (f", then {lower_first(assist)}" if assist else "") + "."


def run_d(amap):
    rows = []
    for label, o, dst in ROUTES:
        ok, d = amap.get("D", "/v5/direction/driving", origin=o, destination=dst, strategy="32",
                         show_fields="cost,navi,polyline", language="en")
        paths = (d.get("route") or {}).get("paths") or []
        steps = paths[0].get("steps", []) if paths else []
        han = {"action": 0, "assistant_action": 0, "road_name": 0, "instruction": 0}
        for s in steps:
            navi = s.get("navi") or {}
            han["action"] += has_han(navi.get("action"))
            han["assistant_action"] += has_han(navi.get("assistant_action"))
            han["road_name"] += has_han(s.get("road_name"))
            han["instruction"] += has_han(s.get("instruction"))
        actions = sorted({(s.get("navi") or {}).get("action") or "" for s in steps} - {""})
        assists = sorted({(s.get("navi") or {}).get("assistant_action") or "" for s in steps} - {""})
        han_roads = sorted({s.get("road_name") for s in steps if has_han(s.get("road_name"))})
        rows.append(dict(label=label, ok=ok, info="" if ok else d.get("info"), steps=len(steps), han=han,
                         actions=actions, assists=assists, han_roads=han_roads,
                         sample=[sentence(s) for s in steps[:6]],
                         instr=[s.get("instruction", "") for s in steps[:3]],
                         cost=bool(paths and paths[0].get("cost")), poly=sum(bool(s.get("polyline")) for s in steps)))
    return rows


def pct(n, d):
    return f"{n}/{d} ({100 * n // d if d else 0}%)"


def report(a, b, c, d, calls):
    out = ["# 高德 English-mode POC (amap-poc)", "", f"Calls: {calls}. Requests as the app sends them in English mode "
           "(F-26 §5 items 8-10).", ""]
    okA = [r for r in a if r["ok"]]
    out += ["## A. Place text search `/v3/place/text` (zh keyword, `language=en`)", "",
            f"- Answered: {pct(len(okA), len(a))}",
            f"- Top name has no Han character (English or pinyin): {pct(sum(not r['top_han'] for r in okA), len(okA))}",
            f"- Top address has no Han character: {pct(sum(not r['addr_han'] for r in okA), len(okA))}",
            f"- Same top POI as Chinese mode (`language` does not change ranking): {pct(sum(r['same_top'] for r in okA), len(okA))}",
            f"- Trip name check §77 (≥0.75), Chinese mode today: {pct(sum(r['check_zh'] for r in okA), len(okA))}",
            f"- Trip name check on the **English** name (English mode today, the T-095f blocker): {pct(sum(r['check_en'] for r in okA), len(okA))}",
            f"- Trip name check on the **Chinese name of the same POI id** (candidate fix): {pct(sum(r['check_fix'] for r in okA), len(okA))}",
            "", "| City | Query | Chinese top | English top | English address | Same POI | Check en / fix |",
            "|---|---|---|---|---|---|---|"]
    for r in a:
        if r["ok"]:
            out.append(f"| {r['city']} | {r['kw']} | {r['zh_top']} | {r['en_top']} | {r['en_addr']} | "
                       f"{'yes' if r['same_top'] else 'no'} | {'✓' if r['check_en'] else '✗'} / {'✓' if r['check_fix'] else '✗'} |")
        else:
            out.append(f"| {r['city']} | {r['kw']} | – | error: {r['info']} | | | |")
    okB = [r for r in b if r["ok"]]
    nB = sum(len(r["names"]) for r in okB)
    out += ["", "## B. Around search `/v3/place/around` (`language=en`)", "",
            f"- Answered: {pct(len(okB), len(b))}; names with a Han character: {pct(sum(r['han'] for r in okB), nB)}", ""]
    out += [f"- {r['label']} {r['kw']}: " + (" · ".join(r["names"]) if r["ok"] else f"error: {r['info']}") for r in b]
    okC = [r for r in c if r["ok"]]
    out += ["", "## C. Where am I `/v3/geocode/regeo` (`language=en`)", "",
            f"- Answered: {pct(len(okC), len(c))}; address or road with a Han character: {pct(sum(r['han'] for r in okC), len(okC))}", ""]
    out += [f"- {r['label']}: " + (f"{r['addr']} (road: {r['road'] or '—'})" if r["ok"] else f"error: {r['info']}") for r in c]
    okD = [r for r in d if r["ok"] and r["steps"]]
    nD = sum(r["steps"] for r in okD)
    tot = {k: sum(r["han"][k] for r in okD) for k in ("action", "assistant_action", "road_name", "instruction")}
    out += ["", "## D. Turn-by-turn `/v5/direction/driving` (`language=en`, `show_fields=cost,navi,polyline`)", "",
            f"- Routes answered with steps: {pct(len(okD), len(d))}; steps: {nD}; `cost` present: "
            f"{pct(sum(r['cost'] for r in okD), len(okD))}; steps with polyline: {pct(sum(r['poly'] for r in okD), nD)}",
            f"- Steps with a Han character — action: {tot['action']}, assistant_action: {tot['assistant_action']}, "
            f"road_name: {tot['road_name']} (item 8 speaks these as pinyin / 「continue」), instruction: {tot['instruction']}",
            ""]
    for r in d:
        if not (r["ok"] and r["steps"]):
            out.append(f"### {r['label']}\n\nerror: {r['info']}\n")
            continue
        out += [f"### {r['label']} ({r['steps']} steps)", "", "Actions: " + ", ".join(r["actions"]),
                "", "Assistant actions: " + ", ".join(r["assists"]),
                "", "Roads left in Chinese: " + (", ".join(r["han_roads"]) or "none"), "",
                "Sentences the app would build (first 6):", ""] + [f"1. {s}" for s in r["sample"]] + [
                "", "高德's own `instruction` (not spoken, for comparison): " + " / ".join(r["instr"]), ""]
    return "\n".join(out) + "\n"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=".", help="directory for the jsonl and md outputs")
    args = ap.parse_args()
    key = os.environ.get("AMAP_WEB_KEY")
    if not key:
        sys.exit("set AMAP_WEB_KEY to the 高德 Web服务 key")
    os.makedirs(args.out, exist_ok=True)
    with open(os.path.join(args.out, "amap_english_poc.jsonl"), "w", encoding="utf-8") as raw:
        amap = Amap(key, raw)
        a, b, c, d = run_a(amap), run_b(amap), run_c(amap), run_d(amap)
    md = report(a, b, c, d, amap.calls)
    with open(os.path.join(args.out, "amap_english_poc.md"), "w", encoding="utf-8") as f:
        f.write(md)
    print(md)


if __name__ == "__main__":
    main()
