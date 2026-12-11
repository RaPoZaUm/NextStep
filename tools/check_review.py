# Check a review drafts file (round 2 format) before it goes into route.csv / steps.csv.
# usage: python -I tools/check_review.py route/drafts_review_xxx.py
# Format:
#   T = { "Quest name": dict(hint=..., spoiler=..., find_hint=..., find_spoiler=...,
#                           tip=... (optional, only to replace the old tip),
#                           steps={"exact step text": ("pointer", "spoiler")} (optional),
#                           conf="high|med|low", note="..."), ... }
#   FIXES = { "Quest name": "suggested change to region/phase/missable/warning, with reason" }  (optional)
# A steps-only entry (no hint/spoiler/find texts, just steps= + conf + note) is allowed: it adds step pointers only.
# Step keys are checked against the game's objective texts (route/game_objectives_*.json, newest) when present.
import csv, importlib.util, os, sys

LIM = dict(hint=170, spoiler=470, find_hint=170, find_spoiler=470, tip=100)
REQUIRED = ('hint', 'spoiler', 'find_hint', 'find_spoiler', 'conf')
ALLOWED = set(LIM) | {'steps', 'conf', 'note'}
norm = lambda s: s.replace('’', "'").replace('–', '-').replace('—', '-').strip()

here = os.path.dirname(os.path.abspath(__file__))
rows = list(csv.DictReader(open(os.path.join(here, '..', 'route', 'route.csv'), encoding='utf-8-sig')))
names = {norm(r['name']) for r in rows}
asset = {norm(r['name']): r['asset'].strip() for r in rows}
import glob, json
gfiles = sorted(glob.glob(os.path.join(here, '..', 'route', 'game_objectives_*.json')))
game = json.load(open(gfiles[-1], encoding='utf-8')) if gfiles else {}
spec = importlib.util.spec_from_file_location('d', sys.argv[1]); d = importlib.util.module_from_spec(spec); spec.loader.exec_module(d)

def bad_text(s):
    e = []
    if any(c in s for c in '"\n\r'): e.append('double quote or line break')
    if '*' in s or '`' in s: e.append('markdown characters')
    if '—' in s: e.append('em dash (use a comma or a full stop)')
    return e

bad = 0
for name, v in d.T.items():
    errs = []
    if norm(name) not in names: errs.append('name not in route.csv')
    if not isinstance(v, dict): errs.append('value must be a dict'); v = {}
    steps_only = v.get('steps') and not any(k in v for k in ('hint', 'spoiler', 'find_hint', 'find_spoiler', 'tip'))
    for k in (('conf',) if steps_only else REQUIRED):
        if not str(v.get(k, '')).strip(): errs.append(f'missing {k}')
    for k in v:
        if k not in ALLOWED: errs.append(f'unknown key {k}')
    for k, lim in LIM.items():
        s = v.get(k)
        if s is None: continue
        if len(s) > lim: errs.append(f'{k} {len(s)} > {lim}')
        errs += [f'{k}: {x}' for x in bad_text(s)]
    if v.get('conf') not in (None, 'high', 'med', 'low'): errs.append('conf must be high/med/low')
    for step, pair in (v.get('steps') or {}).items():
        if not (isinstance(pair, tuple) and len(pair) == 2): errs.append(f'step {step!r}: value must be (pointer, spoiler)'); continue
        q = game.get(asset.get(norm(name), ''))
        if q is not None and step not in {o['text'] for o in q['objectives']}:
            errs.append(f'step {step!r}: not an objective text of this quest in the game data (exact text, curly apostrophes included)')
        if not pair[0].strip() or not pair[1].strip(): errs.append(f'step {step!r}: empty pointer or spoiler')
        if len(pair[0]) > 170: errs.append(f'step {step!r}: pointer {len(pair[0])} > 170')
        if len(pair[1]) > 470: errs.append(f'step {step!r}: spoiler {len(pair[1])} > 470')
        errs += [f'step {step!r}: {x}' for x in bad_text(pair[0] + pair[1])]
    if errs: bad += 1; print('FAIL', name, '-', '; '.join(errs))
for name in getattr(d, 'FIXES', {}):
    if norm(name) not in names: bad += 1; print('FAIL FIXES', name, '- name not in route.csv')
print(f'{len(d.T)} entries, {bad} failing')
sys.exit(1 if bad else 0)
