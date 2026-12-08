"""Build per-step pointer packets from the game objectives dump: one entry per route quest with its unique objective
texts (each with every journal description it can show), the quest's current texts and its endings.
usage: python -I tools/build_step_packets.py <out_dir> <n_packets>
"""
import csv, glob, json, os, sys, collections

here = os.path.dirname(os.path.abspath(__file__))
rdir = os.path.join(here, '..', 'route')
out, n = sys.argv[1], int(sys.argv[2])
game = json.load(open(sorted(glob.glob(os.path.join(rdir, 'game_objectives_*.json')))[-1], encoding='utf-8'))
rows = list(csv.DictReader(open(os.path.join(rdir, 'route.csv'), encoding='utf-8-sig')))
have = collections.defaultdict(dict)
for s in csv.DictReader(open(os.path.join(rdir, 'steps.csv'), encoding='utf-8-sig')):
    have[s['name']][s['step']] = (s['hint'], s['spoiler'])

items = []
for r in rows:
    q = game.get(r['asset'].strip())
    if not q or not q['objectives']:
        continue
    uniq = collections.OrderedDict()
    for o in q['objectives']:
        u = uniq.setdefault(o['text'], {'text': o['text'], 'descs': []})
        if o['desc'] and o['desc'] not in u['descs']: u['descs'].append(o['desc'])
        if o['phase'] != 'any': u['phase'] = o['phase']
        if o['optional']: u['optional'] = True
        if o['time_sensitive']: u['time_sensitive'] = True
        if o['time'] != 'None':
            u['time_cost'] = o['time'] + (f" ({o['segments']})" if o['segments'] is not None else ' (unknown, more than 3)')
        if isinstance(o['max_count'], int) and o['max_count'] > 0: u['count'] = o['max_count']
    objs = []
    for t, u in uniq.items():
        if t in have[r['name']]:
            u['already_written'] = {'pointer': have[r['name']][t][0], 'spoiler': have[r['name']][t][1]}
        objs.append(u)
    items.append({'name': r['name'], 'category': r['category'], 'region': r['region'], 'warning': r['warning'],
                  'quest_hint': r['hint'], 'quest_spoiler': r['spoiler'], 'find_spoiler': r['find_spoiler'],
                  'journal_intro': q['desc'], 'endings': [e['text'] for e in q['endings']], 'objectives': objs})

todo = lambda it: sum(1 for o in it['objectives'] if 'already_written' not in o)
total = sum(todo(i) for i in items)
target = total / n
packets, cur, acc = [], [], 0
for it in items:
    if cur and acc + todo(it) > target and len(packets) < n - 1:
        packets.append(cur); cur, acc = [], 0
    cur.append(it); acc += todo(it)
packets.append(cur)
os.makedirs(out, exist_ok=True)
for i, p in enumerate(packets, 1):
    json.dump(p, open(os.path.join(out, f'steps_{i}.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
    print(i, len(p), 'quests', sum(todo(x) for x in p), 'steps to write', p[0]['name'], '...', p[-1]['name'])
print('total steps to write:', total, 'already written:', sum(len(v) for v in have.values()))
