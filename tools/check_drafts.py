# Check a pointer/spoiler drafts file before it goes into route.csv.
# usage: python -I tools/check_drafts.py route/drafts_xxx.py
# Drafts file format: T = { "Quest name": ("pointer", "spoiler"), ... }
import csv, importlib.util, os, sys

LIMIT_P, LIMIT_S = 170, 470
norm = lambda s: s.replace('’', "'").replace('–', '-').replace('—', '-').strip()

here = os.path.dirname(os.path.abspath(__file__))
names = {norm(r['name']) for r in csv.DictReader(open(os.path.join(here, '..', 'route', 'route.csv'), encoding='utf-8-sig'))}
spec = importlib.util.spec_from_file_location('d', sys.argv[1]); d = importlib.util.module_from_spec(spec); spec.loader.exec_module(d)
bad = 0
for name, val in d.T.items():
    errs = []
    if norm(name) not in names: errs.append('name not in route.csv')
    if not (isinstance(val, tuple) and len(val) == 2): errs.append('value must be (pointer, spoiler)')
    else:
        p, s = val
        if len(p) > LIMIT_P: errs.append(f'pointer {len(p)} > {LIMIT_P}')
        if len(s) > LIMIT_S: errs.append(f'spoiler {len(s)} > {LIMIT_S}')
        if any(c in p + s for c in '"\n\r'): errs.append('double quote or line break inside text')
        if '*' in p + s or '`' in p + s: errs.append('markdown characters')
    if errs: bad += 1; print('FAIL', name, '-', '; '.join(errs))
print(f'{len(d.T)} entries, {bad} failing')
sys.exit(1 if bad else 0)
