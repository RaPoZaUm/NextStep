"""Regenerate route\\route.lua from route\\route.csv (UTF-8 with BOM).

Usage: python -I tools\\route_to_lua.py [route_dir] [output.lua]
(repo layout: python -I tools/route_to_lua.py route NextStep/Scripts/route.lua)
Keyed by in-game quest name; fields match what QuestDump/Next Step main.lua reads.
"""
import csv
import os
import sys

route_dir = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", "route")
src = os.path.join(route_dir, "route.csv")
dst = sys.argv[2] if len(sys.argv) > 2 else os.path.join(route_dir, "route.lua")


def lua_str(s):
    s = (s or "").replace("\\", "\\\\").replace('"', '\\"').replace("\r", " ").replace("\n", " ")
    return '"' + s + '"'


rows = list(csv.DictReader(open(src, encoding="utf-8-sig")))
seen = set()

# steps.csv (optional): a pointer/spoiler pair for one journal step of a quest, keyed by the step's exact
# English text. main.lua prefers it while that step is current, else uses the quest-level hint/spoiler.
steps = {}
steps_src = os.path.join(route_dir, "steps.csv")
if os.path.exists(steps_src):
    for s in csv.DictReader(open(steps_src, encoding="utf-8-sig")):
        name, step = s["name"].strip(), s["step"].strip()
        if not name or not step:
            raise SystemExit("steps.csv row without name or step: %r" % s)
        if step in steps.setdefault(name, {}):
            raise SystemExit("duplicate step in steps.csv: %r / %r" % (name, step))
        steps[name][step] = s
known_names = {r["name"].strip() for r in rows}
for name in steps:
    if name not in known_names:
        raise SystemExit("steps.csv quest not in route.csv: %r" % name)
out = ["-- Route table for QuestDump. Keyed by in-game quest name. Generated from route.csv.", "return {"]
for r in rows:
    name = r["name"].strip()
    if not name or name in seen:
        raise SystemExit("empty or duplicate name in route.csv: %r" % name)
    seen.add(name)
    fields = [
        "order=%d" % int(r["order"]),
        "phase=" + lua_str(r["phase"]),
        "region=" + lua_str(r["region"]),
        "level=" + lua_str(r["rec_level"]),
        "missable=" + ("true" if r["missable"].strip().lower() == "yes" else "false"),
        "warning=" + lua_str(r["warning"]),
        "tip=" + lua_str(r["tip"]),
        "sources=" + lua_str(r["sources"]),
        "id=" + lua_str(r["quest_id"]),
    ]
    # pointer (spoiler-free) and spoiler: only written when filled, to keep route.lua small.
    # find/findsp: how to find or start a quest that is not in the journal yet (Quests page "not found yet" rows).
    for col, key in (("hint", "hint"), ("spoiler", "spoiler"), ("find_hint", "find"), ("find_spoiler", "findsp"),
                     ("category", "cat")):
        if r.get(col, "").strip():
            fields.append(key + "=" + lua_str(r[col]))
    if r.get("asset", "").strip():
        fields.append("asset=" + lua_str(r["asset"].strip()))
    if name in steps:
        parts = []
        for step, s in steps[name].items():
            sub = [k + "=" + lua_str(s[k]) for k in ("hint", "spoiler") if s.get(k, "").strip()]
            parts.append("[%s]={ %s }" % (lua_str(step), ", ".join(sub)))
        fields.append("steps={ " + ", ".join(parts) + " }")
    if r.get("check", "").strip():
        fields.append("check=" + lua_str(r["check"]))
    out.append("  [%s] = { %s }," % (lua_str(name), ", ".join(fields)))
out.append("}")
open(dst, "w", encoding="utf-8", newline="\n").write("\n".join(out) + "\n")
print("wrote %s: %d entries" % (dst, len(rows)))
