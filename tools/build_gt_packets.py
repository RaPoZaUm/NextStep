"""Build ground-truth verification packets: one JSON per packet with each route quest's current texts + dump data.
usage: python -I build_packets.py <route_dir> <gt_dir> <n_packets>
"""
import csv, json, os, sys, collections, re

route_dir, gt_dir, n = sys.argv[1], sys.argv[2], int(sys.argv[3])
gt = json.load(open(os.path.join(gt_dir, "gt.json"), encoding="utf-8"))
matched = json.load(open(os.path.join(gt_dir, "matched.json"), encoding="utf-8"))
rows = list(csv.DictReader(open(os.path.join(route_dir, "route.csv"), encoding="utf-8-sig")))
steps = collections.defaultdict(list)
for s in csv.DictReader(open(os.path.join(route_dir, "steps.csv"), encoding="utf-8-sig")):
    steps[s["name"]].append({"step": s["step"], "hint": s["hint"], "spoiler": s["spoiler"]})

items = []
for r in rows:
    q = gt[matched[r["name"]]]
    objs = []
    for o in q["objectives"]:
        e = {"text": o["text"], "desc": o["desc"]}
        if o["phase"] != "any": e["phase"] = o["phase"]
        if o["optional"]: e["optional"] = True
        if o["time_sensitive"]: e["time_sensitive"] = True
        if o["time"] != "None":
            e["time_cost"] = o["time"] + (f" ({o['segments']})" if o["segments"] is not None else " (unknown, more than 3)")
        if isinstance(o["max_count"], int) and o["max_count"] > 0: e["count"] = o["max_count"]
        objs.append(e)
    conf = re.search(r"conf (\w+)", r["check"])
    items.append({
        "name": r["name"],
        "current": {k: r[k] for k in ("order", "phase", "region", "missable", "warning", "tip", "hint", "spoiler",
                                      "find_hint", "find_spoiler", "category")} | {"conf": conf.group(1) if conf else "none"},
        "current_steps": steps.get(r["name"], []),
        "game": {"journal_intro": q["desc"], "quest_day_phase": q["phase"], "objectives": objs,
                 "endings": [e["text"] for e in q["endings"]]},
    })

# balance packets by size, keeping route order inside each packet
weights = [len(json.dumps(i, ensure_ascii=False)) for i in items]
target = sum(weights) / n
packets, cur, acc = [], [], 0
for it, w in zip(items, weights):
    if cur and acc + w > target and len(packets) < n - 1:
        packets.append(cur); cur, acc = [], 0
    cur.append(it); acc += w
packets.append(cur)
outd = os.path.join(gt_dir, "packets")
os.makedirs(outd, exist_ok=True)
for i, p in enumerate(packets, 1):
    json.dump(p, open(os.path.join(outd, f"gt_{i}.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=1)
    print(i, len(p), sum(len(json.dumps(x, ensure_ascii=False)) for x in p), p[0]["name"], "...", p[-1]["name"])
