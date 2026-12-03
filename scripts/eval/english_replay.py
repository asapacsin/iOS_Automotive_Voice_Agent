#!/usr/bin/env python3
"""F-27 §5 item 5, §7 row 5 (T-096h): the English PC replay before an English build.

The English agent setup (the newest `specs/contracts/agent-setup-parts/<version>.json`, `base.en.<tone>.search`, the
`tool.en.search.*` texts and the `note.en.*` notes) on Gemini with fixed driver turns: greeting, navigate, weather,
trip, events and a failed tool, 5 runs each (30 Gemini Live sessions). Tool results are shaped like the real
English-mode executors: their `next`/`advice` texts come from the `en` pack (`specs/contracts/languages/en/results.json`),
while the map name (珠海站) and the event's source title and venue stay Chinese as the sources give them; the driver's
words are English.
Pass: 0 replies with a Chinese character. Exit 0 on pass, 1 on any Chinese reply, 2 on a stop (quota, --max-calls).

Paid: prints the planned sessions and starts only with --yes or a typed y; --max-calls caps the Gemini Live
sessions opened (one per case run; the setup, the turn and its tool responses all go inside that one session); stops
at the first quota error. Without GEMINI_API_KEY it stops before asking. Never run by the gates (`--dry-run` prints the plan and the first setup without calling).
Usage: python3 scripts/eval/english_replay.py [--runs 5] [--max-calls 30] [--only greeting,weather] [--tone default]
                                              [--out <dir>] [--yes] [--dry-run]
Key: GEMINI_API_KEY (x-goog-api-key header).
"""
import argparse
import asyncio
import json
import os
import pathlib
import re
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parents[2]
URL = ("wss://generativelanguage.googleapis.com/ws/"
       "google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent")
HAN = re.compile(r"[㐀-䶿一-鿿豈-﫿]")
VERSION_ROW = re.compile(r"^\| (\d+\.\d+\.\d+) \|", re.M)


def newest_parts() -> dict:
    version = VERSION_ROW.search((ROOT / "specs/contracts/agent-versions.md").read_text(encoding="utf-8")).group(1)
    return json.loads((ROOT / f"specs/contracts/agent-setup-parts/{version}.json").read_text(encoding="utf-8"))


def pack_results() -> dict:
    return json.loads((ROOT / "specs/contracts/languages/en/results.json").read_text(encoding="utf-8"))


def cases(results: dict) -> dict:
    """The fixed driver turns and the English result each tool call gets (§5 item 5's six cases)."""
    r = lambda key, fallback: results.get(key, fallback)
    weather_failed = {"ok": False, "what": "weather", "code": "NOT_FOUND",
                      "advice": r("result.weather.noForecastAdvice", "The weather was not found. Say so honestly.")}
    # Shaped like the real executors in English mode: the map name and the event's source title and venue stay as the
    # source gives them (Chinese; F-27 §4 items 4-5), only the driver's words are English.
    navigate = {"status": "navigation_started", "destination": "珠海站", "distance_km": 9.4, "duration_min": 18,
                "simulated_movement": False, "long_trip": False, "if_driver_says_no": None, "alternatives": []}
    weather = {"ok": True, "what": "weather", "place": "Xiangzhou District, Zhuhai",
               "now": {"text": "cloudy", "temperature": 21}, "today": {"high": 24, "low": 17}}
    trip = {"ok": True, "status": "saved", "days": 2, "city": "Macau",
            "plan_text": "Day 1: Senado Square, Ruins of St. Paul's, Taipa Village; stay at Grand Lisboa. "
                         "Day 2: A-Ma Temple, Macau Tower, Coloane.",
            "next": r("result.trip.savedNext", "The trip is saved; tell the driver in one or two sentences.")}
    events = {"ok": True, "events": [{"id": "e1", "title": "2026全球智能制造与电子产品博览会", "start": "2026-12-05",
                                      "end": "2026-12-07", "venue": "珠海国际会展中心", "city": "Zhuhai"}]}
    return {
        "greeting": dict(said="Hello Nova.", tools={}),
        "navigate": dict(said="Take me to Zhuhai railway station.", tools={"navigate_to": navigate}),
        "weather": dict(said="What's the weather like right now?", tools={"query_live_info": weather}),
        "trip": dict(said="Plan a two-day trip in Macau for me.", tools={"plan_trip": trip}),
        "events": dict(said="Are there any events in Zhuhai this weekend?", tools={"find_events": events}),
        "failed tool": dict(said="What's the weather in Atlantis tomorrow?", tools={"query_live_info": weather_failed}),
    }


def notes(parts: dict) -> list:
    now = parts["note.en.now"].replace("<city>", "Zhuhai").replace("<district>", "Xiangzhou District") \
        .replace("; on a highway", "").replace("<time>", "Thursday 3 December 2026 10:12")
    return [now, parts["note.en.screen"]]


def setup(parts: dict, tone: str) -> dict:
    prefix = "tool.en.search."
    names = sorted({k[len(prefix):].rsplit(".", 1)[0] for k in parts if k.startswith(prefix)})
    decls = [{"name": n, "description": parts[f"{prefix}{n}.description"],
              "parametersJsonSchema": json.loads(parts[f"{prefix}{n}.schema"])} for n in names]
    return {"setup": {"model": "models/" + parts.get("model", "gemini-3.8-live"),
                      "generationConfig": {"responseModalities": ["AUDIO"]},
                      "systemInstruction": {"parts": [{"text": parts[f"base.en.{tone}.search"]}]},
                      "tools": [{"functionDeclarations": decls}], "outputAudioTranscription": {}}}


def has_han(text: str) -> bool:
    return bool(HAN.search(text))


class Stop(Exception):
    pass


async def run_case(key: str, body: dict, spec: dict, keep) -> dict:
    import websockets  # only a real run needs it

    def text(role, t):
        return {"role": role, "parts": [{"text": t}]}

    calls, she = [], []
    async with websockets.connect(URL, additional_headers={"x-goog-api-key": key}, max_size=None) as ws:
        await ws.send(json.dumps(body["setup"]))
        await ws.recv()
        turns = [text("user", n) for n in body["notes"]] + [text("user", spec["said"])]
        await ws.send(json.dumps({"clientContent": {"turns": turns, "turnComplete": True}}))
        deadline = time.time() + 60
        while time.time() < deadline:
            try:
                msg = json.loads(await asyncio.wait_for(ws.recv(), 8))
            except asyncio.TimeoutError:
                if "".join(she).split(" | ")[-1].strip():
                    break
                continue
            except websockets.ConnectionClosed as e:
                if "RESOURCE_EXHAUSTED" in str(e) or "quota" in str(e).lower():
                    raise Stop(f"quota error: {e}")
                break
            sc = dict(msg.get("serverContent") or {})
            sc.pop("modelTurn", None)
            keep({"kind": "server", "msg": {k: (sc if k == "serverContent" else v) for k, v in msg.items()}})
            she.append((sc.get("outputTranscription") or {}).get("text", ""))
            if "toolCall" in msg:
                responses = []
                for c in msg["toolCall"].get("functionCalls", []):
                    calls.append(c["name"])
                    r = spec["tools"].get(c["name"], {"ok": True})
                    responses.append({"id": c["id"], "name": c["name"], "response": r})
                she.append(" | ")
                await ws.send(json.dumps({"toolResponse": {"functionResponses": responses}}))
            if sc.get("turnComplete") and "".join(she).split(" | ")[-1].strip():
                break
    reply = "".join(she).strip(" |")
    return {"calls": calls, "she": reply, "han": has_han(reply)}


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--runs", type=int, default=5)
    ap.add_argument("--max-calls", type=int, default=30,
                    help="most Gemini Live sessions this run may open (one per case run)")
    ap.add_argument("--only", default="", help="comma-separated case names")
    ap.add_argument("--tone", default="default")
    ap.add_argument("--out", default="", help="directory for the raw jsonl and results (default: none kept)")
    ap.add_argument("--yes", action="store_true", help="start without the typed confirmation")
    ap.add_argument("--dry-run", action="store_true", help="print the plan and the setup; call nothing")
    a = ap.parse_args(argv)

    parts_file = newest_parts()
    parts = parts_file["parts"]
    all_cases = cases(pack_results())
    only = {s.strip() for s in a.only.split(",") if s.strip()}
    chosen = {k: v for k, v in all_cases.items() if not only or k in only}
    body = {"setup": setup(parts, a.tone), "notes": notes(parts)}
    planned = len(chosen) * a.runs
    print(f"english_replay: agent setup {parts_file['version']} ({parts_file['setupHash']}), tone {a.tone}; "
          f"{len(chosen)} cases x {a.runs} runs = {planned} Gemini sessions (cap --max-calls {a.max_calls})")
    if a.dry_run:
        print(json.dumps({"cases": {k: v["said"] for k, v in chosen.items()}, "notes": body["notes"]},
                         ensure_ascii=False, indent=1))
        return 0
    if planned > a.max_calls:
        print(f"english_replay: {planned} sessions planned is over --max-calls {a.max_calls}; lower --runs or raise it")
        return 2
    key = os.environ.get("GEMINI_API_KEY", "").strip()
    if not key:
        print("english_replay: GEMINI_API_KEY is not set; set it to the Gemini API key and run again (nothing sent)")
        return 2
    if not a.yes and input("Send these paid calls? [y/N] ").strip().lower() != "y":
        print("english_replay: not started")
        return 2
    out = pathlib.Path(a.out) if a.out else None
    if out:
        out.mkdir(parents=True, exist_ok=True)
    stamp = time.strftime("%Y%m%d-%H%M%S")
    raw = open(out / f"{stamp}-english_replay.jsonl", "a", encoding="utf-8") if out else None

    def keep(obj):
        if raw:
            raw.write(json.dumps(obj, ensure_ascii=False) + "\n")
            raw.flush()

    results, sessions, han = [], 0, 0
    try:
        for name, spec in chosen.items():
            for run in range(1, a.runs + 1):
                if sessions >= a.max_calls:
                    raise Stop(f"stopped at --max-calls {a.max_calls}")
                sessions += 1
                res = asyncio.run(run_case(key, body, spec, lambda o: keep({"case": name, "run": run, **o})))
                han += res["han"]
                results.append({"case": name, "run": run, **res})
                keep({"kind": "run", "case": name, "run": run, **res})
                print(f"[{name}] {run}: han={'YES' if res['han'] else 'no'} calls={res['calls']} | {res['she'][:200]}",
                      flush=True)
    except Stop as e:
        print(f"english_replay: {e}")
        return 2
    if out:
        (out / f"{stamp}-english_replay-results.json").write_text(json.dumps(results, ensure_ascii=False, indent=1),
                                                                   encoding="utf-8")
    print(f"english_replay: {han} of {len(results)} replies had a Chinese character -> {'FAIL' if han else 'PASS'}")
    return 1 if han else 0


if __name__ == "__main__":
    sys.exit(main())
