# Parse the F7 objectives dump (quest_objectives_N.txt) into gt.json and compare it with route.csv / steps.csv.
usage: python -I parse_dump.py <dump.txt> <route_dir> <out_dir>
"""
import csv, json, re, sys, os, collections

dump, route_dir, out = sys.argv[1:4]
PROG = {0: ("None", 0), 1: ("Minimal", 1), 2: ("Small", 2), 3: ("Medium", 3), 4: ("Large", None), 5: ("Huge", 6),
        6: ("HalfDay", None), 7: ("FullDay", None), 8: ("Custom", None)}
DP = {"0": "any", "1": "day", "2": "night"}

quests = collections.OrderedDict()
with open(dump, encoding="utf-8") as f:
    for line in f:
        line = line.rstrip("\r\n")
        if not line or line.startswith("#"):
            continue
        p = line.split("\t")
        kind, path = p[0], p[1]
        if kind == "Q":
            quests[path] = {"title": p[2].strip(), "phase": DP.get(p[3], p[3]), "start_pin": p[4].strip(),
                            "desc": p[5].strip() if len(p) > 5 else "", "objectives": [], "endings": []}
        elif kind == "O":
            q = quests[path]
            prog = int(p[8]) if p[8].lstrip("-").isdigit() else p[8]
            name, seg = PROG.get(prog, (str(prog), None))
            q["objectives"].append({"idx": int(p[2]), "text": p[3].strip(), "desc": p[4].strip(),
                                    "phase": DP.get(p[5], p[5]), "optional": p[6] == "true",
                                    "time_sensitive": p[7] == "true", "time": name, "segments": seg,
                                    "max_count": int(p[9]) if p[9].isdigit() else p[9],
                                    "pins": p[10].strip() if len(p) > 10 else ""})
        elif kind == "E":
            quests[path]["endings"].append({"id": p[2], "text": p[3].strip() if len(p) > 3 else ""})

os.makedirs(out, exist_ok=True)
json.dump(quests, open(os.path.join(out, "gt.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)

rows = list(csv.DictReader(open(os.path.join(route_dir, "route.csv"), encoding="utf-8-sig")))
steps = list(csv.DictReader(open(os.path.join(route_dir, "steps.csv"), encoding="utf-8-sig")))
by_title = collections.defaultdict(list)
for path, q in quests.items():
    by_title[q["title"].lower()].append(path)

rep = []
w = rep.append
matched = {}
w("# Dump vs route.csv\n")
w(f"dump: {len(quests)} quests, {sum(len(q['objectives']) for q in quests.values())} objectives, "
  f"{sum(len(q['endings']) for q in quests.values())} endings; route rows: {len(rows)}\n")

w("\n## Route rows not matched to a dump asset\n")
for r in rows:
    a = r["asset"].strip()
    if a in quests:
        matched[r["name"]] = a
    elif by_title.get(r["name"].lower()):
        matched[r["name"]] = by_title[r["name"].lower()][0]
        w(f"- {r['name']}: asset column '{a}' not in dump, matched by title -> {matched[r['name']]}")
    else:
        w(f"- {r['name']} (asset '{a}')")

used = set(matched.values())
w("\n## Dump assets with no route row\n")
for path, q in quests.items():
    if path not in used:
        w(f"- {q['title']} [{path.rsplit('/', 1)[-1]}] {len(q['objectives'])} obj")

w("\n## steps.csv keys not equal to an objective text of that quest\n")
for s in steps:
    a = matched.get(s["name"])
    texts = [o["text"] for o in quests[a]["objectives"]] if a else []
    if s["step"] not in texts:
        close = [t for t in texts if t.lower().replace("’", "'") == s["step"].lower().replace("’", "'")]
        w(f"- {s['name']} / '{s['step']}'" + (f"  (case/apostrophe differs: '{close[0]}')" if close else
                                              f"  (quest has: {texts})"))

cost_re = re.compile(r"[Cc]osts? (?:about |around |roughly )?(\w+)(?: to (\w+))? (?:time )?(?:units|notches|segments)")
NUM = {"one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
       "a": 1, "couple": 2}
summary = []
for r in rows:
    a = matched.get(r["name"])
    if not a:
        continue
    q = quests[a]
    objs = q["objectives"]
    segs = [o["segments"] for o in objs]
    unknown = any(s is None for s in segs)
    total = sum(s for s in segs if s)
    phases = collections.Counter(o["phase"] for o in objs)
    text = " ".join(r[k] for k in ("tip", "hint", "spoiler", "find_hint", "find_spoiler"))
    claims = [m.group(0) for m in cost_re.finditer(text)]
    summary.append({"name": r["name"], "asset": a, "quest_phase": q["phase"], "n_obj": len(objs),
                    "n_opt": sum(o["optional"] for o in objs), "n_ts": sum(o["time_sensitive"] for o in objs),
                    "obj_phases": dict(phases), "time_total": total, "time_unknown": unknown,
                    "time_steps": [(o["text"], o["time"]) for o in objs if o["time"] != "None"],
                    "n_end": len(q["endings"]), "cost_claims": claims,
                    "says_night": bool(re.search(r"\bnight\b", text, re.I)),
                    "says_day": bool(re.search(r"\b(daytime|during the day|by day|in daylight)\b", text, re.I)),
                    "conf": re.search(r"conf (\w+)", r["check"]).group(1) if re.search(r"conf (\w+)", r["check"]) else ""})

w("\n## Time cost claims vs dump (sum of all objective costs; branches may not all happen)\n")
for s in summary:
    for c in s["cost_claims"]:
        m = cost_re.search(c)
        n = NUM.get(m.group(1).lower(), int(m.group(1)) if m.group(1).isdigit() else None)
        hi = m.group(2)
        hi = NUM.get(hi.lower(), int(hi) if hi and hi.isdigit() else None) if hi else n
        ok = n is not None and (n <= s["time_total"] <= (hi or n)) and not s["time_unknown"]
        if not ok:
            w(f"- {s['name']}: text '{c}' vs dump total {s['time_total']}"
              f"{' (+Large/unknown)' if s['time_unknown'] else ''}: {s['time_steps']}")

w("\n## Quests with time costs in dump but no cost claim in text\n")
for s in summary:
    if (s["time_total"] or s["time_unknown"]) and not s["cost_claims"]:
        w(f"- {s['name']} ({s['conf']}): total {s['time_total']}{'+?' if s['time_unknown'] else ''}: {s['time_steps']}")

w("\n## Day/night: dump phase constraints vs text\n")
for s in summary:
    ph = s["obj_phases"]
    if s["quest_phase"] != "any" or ph.get("night") or ph.get("day"):
        w(f"- {s['name']} ({s['conf']}): quest {s['quest_phase']}, objectives {ph}, text says night={s['says_night']} day={s['says_day']}")
    elif s["says_night"]:
        w(f"- {s['name']} ({s['conf']}): no phase constraint in dump, but text mentions night")

json.dump(summary, open(os.path.join(out, "summary.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
json.dump(matched, open(os.path.join(out, "matched.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
open(os.path.join(out, "report.md"), "w", encoding="utf-8").write("\n".join(rep) + "\n")
print("\n".join(rep)[:200000])
