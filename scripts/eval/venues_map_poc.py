"""PoC 2026-11-30: can each venue from the `venues` array (venues_array_poc.py) be found on 高德 and routed to?
For each {name, city}: 高德 /v3/place/text with that name and city (as the app's trip lookup), the app-style name
check (asked contained in found or found in asked, normalized), then a driving route from a fixed start (珠海站):
OSRM (the app's router for SAR legs) and 高德 driving. Raw responses saved to D:/ndlogs/search-raw.
Usage: AMAP_WEB_KEY=... python -I venues_map_poc.py <venues_array_poc raw .jsonl>"""
import json, os, re, sys, time, urllib.parse, urllib.request

key = os.environ["AMAP_WEB_KEY"].strip()
out = f"D:/ndlogs/search-raw/{time.strftime('%Y%m%d-%H%M%S')}-venues_map_poc.jsonl"

def get(url):
    with urllib.request.urlopen(url, timeout=20) as r:
        d = json.load(r)
    with open(out, "a", encoding="utf-8") as f:
        f.write(json.dumps({"url": re.sub(r"key=[^&]+", "key=REDACTED", url), "response": d}, ensure_ascii=False) + "\n")
    return d

def norm(s):
    return re.sub(r"[\s\W_]+", "", s.lower())

def place(name, city):
    q = urllib.parse.urlencode({"key": key, "keywords": name, "city": city, "citylimit": "true", "offset": 10, "page": 1})
    pois = get("https://restapi.amap.com/v3/place/text?" + q).get("pois", [])
    a = norm(name)
    ok = [p for p in pois if a in norm(p["name"]) or norm(p["name"]) in a]
    return pois, (ok[0] if ok else None)

line = open(sys.argv[1], encoding="utf-8").readline()
event = json.loads(json.loads(line)["response"]["choices"][0]["message"]["content"])["events"][0]
_, start = place("珠海站", "珠海")
print(f"start 珠海站 -> {start['name']} {start['location']}")
s_lng, s_lat = start["location"].split(",")
for v in event["venues"]:
    pois, hit = place(v["name"], v["city"])
    print(f"\nvenue {v['name']} ({v['city']}): 高德 {len(pois)} results, top: {' | '.join(p['name'] for p in pois[:4])}")
    if not hit:
        print("  name check: NO MATCH"); continue
    print(f"  placed: {hit['name']} {hit['location']} {hit.get('adname', '')}")
    lng, lat = hit["location"].split(",")
    o = get(f"https://router.project-osrm.org/route/v1/driving/{s_lng},{s_lat};{lng},{lat}?overview=false")
    if o.get("code") == "Ok":
        r = o["routes"][0]; print(f"  OSRM route: {r['distance'] / 1000:.1f} km, {r['duration'] / 60:.0f} min")
    else:
        print(f"  OSRM route: {o.get('code')} {o.get('message', '')}")
    a = get("https://restapi.amap.com/v3/direction/driving?" + urllib.parse.urlencode(
        {"key": key, "origin": start["location"], "destination": hit["location"]}))
    paths = (a.get("route") or {}).get("paths") or []
    print(f"  高德 route: " + (f"{int(paths[0]['distance']) / 1000:.1f} km, {int(paths[0]['duration']) / 60:.0f} min"
                               if paths else f"none (status {a.get('status')} {a.get('info')})"))
print(f"\nraw={out}")
