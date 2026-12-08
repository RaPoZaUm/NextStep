# Merge round-2 review drafts (route/drafts_review_*.py, format in tools/check_review.py) into
# route/route.csv (hint, spoiler, find_hint, find_spoiler, tip, check) and route/steps.csv.
# usage: python -I tools/apply_review.py [--dry] route/drafts_review_a.py [more files ...]
# Keeps the CSV byte format (UTF-8 BOM, CRLF, minimal quoting); refuses to run if a plain round trip
# would change either file. Afterwards run: python -I tools/route_to_lua.py route
import csv, importlib.util, io, os, sys, datetime

here = os.path.dirname(os.path.abspath(__file__))
RDIR = os.path.join(here, '..', 'route')
norm = lambda s: s.replace('’', "'").replace('–', '-').replace('—', '-').strip()
TODAY = datetime.date.today().isoformat()

def load(path):
    raw = open(path, 'rb').read()
    rows = list(csv.DictReader(io.StringIO(raw.decode('utf-8-sig'), newline='')))
    fields = csv.DictReader(io.StringIO(raw.decode('utf-8-sig'), newline='')).fieldnames
    if dump(fields, rows) != raw:
        raise SystemExit(f'{path}: round trip is not byte-identical, refusing to edit')
    return fields, rows

def dump(fields, rows):
    buf = io.StringIO(newline='')
    w = csv.DictWriter(buf, fieldnames=fields, lineterminator='\r\n')
    w.writeheader(); w.writerows(rows)
    return b'\xef\xbb\xbf' + buf.getvalue().encode('utf-8')

dry = '--dry' in sys.argv
# --label=TEXT names the pass in the check column (default 'TEXTS round 2')
LABEL = next((a.split('=', 1)[1] for a in sys.argv[1:] if a.startswith('--label=')), 'TEXTS round 2')
args = [a for a in sys.argv[1:] if a != '--dry' and not a.startswith('--label=')]
rpath, spath = os.path.join(RDIR, 'route.csv'), os.path.join(RDIR, 'steps.csv')
rf, rows = load(rpath)
sf, steps = load(spath)
byname = {norm(r['name']): r for r in rows}
done, step_new, step_fixed = 0, 0, 0
for f in args:
    spec = importlib.util.spec_from_file_location('d', f); d = importlib.util.module_from_spec(spec); spec.loader.exec_module(d)
    for name, v in d.T.items():
        r = byname[norm(name)]
        for k in ('hint', 'spoiler', 'find_hint', 'find_spoiler', 'tip'):
            if v.get(k, '').strip(): r[k] = v[k].strip()
        steps_only = v.get('steps') and not any(k in v for k in ('hint', 'spoiler', 'find_hint', 'find_spoiler', 'tip'))
        # keep the NEW/RENAMED part of the old note, drop old text-draft notes (steps-only entries leave it alone)
        if not steps_only:
          keep = [p.strip() for p in r['check'].split(';') if p.strip().startswith(('NEW', 'RENAMED', 'ROUTE FIX'))]
          keep.append(f"{LABEL} {TODAY} (conf {v.get('conf', '?')}), verify in game")
          r['check'] = '; '.join(keep)
        done += 1
        for step, (p, s) in (v.get('steps') or {}).items():
            # match on normalised text (curly vs straight apostrophes) and keep the game's exact text
            hit = [x for x in steps if norm(x['name']) == norm(r['name']) and norm(x['step']) == norm(step)]
            note = f"{LABEL} {TODAY} (conf {v.get('conf', '?')}), verify in game"
            if hit:
                hit[0].update(hint=p, spoiler=s, check=note); step_fixed += 1
            else:
                # new steps: check_review.py has already matched the key to the game's exact objective text
                steps.append(dict(name=r['name'], step=step, hint=p, spoiler=s, check=note)); step_new += 1
print(f'{done} quests updated, {step_fixed} steps rewritten, {step_new} steps added')
empty = [r['name'] for r in rows if not (r['hint'] and r['spoiler'] and r['find_hint'] and r['find_spoiler'])]
print(f'{len(empty)} quests still missing a text:', empty[:20])
if not dry:
    open(rpath, 'wb').write(dump(rf, rows))
    open(spath, 'wb').write(dump(sf, steps))
    print('written')
