#!/usr/bin/env python3
"""Build translate-bench inputs from ground truth (bubble text) and attach the official English
Pepper&Carrot text as reference (matched by bubble position on the same page)."""
import json, sys, os, re
gt_dir, out_dir = sys.argv[1], sys.argv[2]
os.makedirs(out_dir, exist_ok=True)
def clean(lines, lang):
    cjk = [l for l in lines if re.search(r'[^\x00-\x7f]', l)]
    if cjk and len(cjk) < len(lines): lines = [l for l in lines if re.search(r'[^\x00-\x7f]', l) or not re.search(r'[A-Za-z]{2,}', l)]
    return ('' if lang == 'ja' else ' ').join(l.strip() for l in lines)
en = json.load(open(f'{gt_dir}/gt_A_en.json'))
for lang in ['ja', 'kr']:
    gt = json.load(open(f'{gt_dir}/gt_A_{lang}.json')); items = []
    for page, v in gt.items():
        ens = [e for e in en.get(page, {}).get('items', []) if not e.get('hidden')]
        for n, it in enumerate(v['items']):
            if it.get('hidden'): continue
            text = clean(it['text'].split('\n'), lang)
            if not re.search(r'[^\x00-\x7f]', text): continue
            c = ((it['box'][0] + it['box'][2]) / 2, (it['box'][1] + it['box'][3]) / 2)
            ref = None
            if ens:
                e = min(ens, key=lambda e: abs((e['box'][0] + e['box'][2]) / 2 - c[0]) + abs((e['box'][1] + e['box'][3]) / 2 - c[1]))
                d = abs((e['box'][0] + e['box'][2]) / 2 - c[0]) + abs((e['box'][1] + e['box'][3]) / 2 - c[1])
                if d < 0.08: ref = ' '.join(e['text'].split('\n'))
            items.append({'id': f'{page}#{n}', 'text': text, 'ref': ref, 'sfx': abs(it.get('rotation', 0)) > 3})
    json.dump(items, open(f'{out_dir}/A_{lang}_gt.json', 'w'), ensure_ascii=False, indent=1); print(lang, len(items), sum(1 for i in items if i['ref']))
for name, lang, out in [('gt_D.json', 'ja', 'D_gt.json'), ('gt_C_gotham.json', 'kr', 'C_gt.json')]:
    gt = json.load(open(f'{gt_dir}/{name}')); items = []
    for page, v in gt.items():
        for n, it in enumerate(v['items']):
            if it.get('punct'): continue
            items.append({'id': f'{page}#{n}', 'text': clean(it['text'].split('\n'), lang), 'kind': it.get('kind'), 'sfx': it.get('kind') == 'sfx'})
    json.dump(items, open(f'{out_dir}/{out}', 'w'), ensure_ascii=False, indent=1); print(out, len(items))
