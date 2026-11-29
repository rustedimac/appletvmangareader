#!/usr/bin/env python3
"""Print learner-bench output compactly for hand judging: n.surface→lemma[reading]«first gloss»"""
import json, sys
d = json.load(open(sys.argv[1])); a, b = int(sys.argv[2]), int(sys.argv[3]); route = sys.argv[4] if len(sys.argv) > 4 else 'hybrid'
n = 0
for it in d[a:b]:
    toks = []
    for t in it[route]:
        if not t.get('lemma'):
            if any(ord(c) > 0x3000 and c not in '…。、！？「」' for c in t['surface']): toks.append(f"?{t['surface']}?")
            continue
        n += 1
        g = (t.get('gloss') or '').split(';')[0].split('/')[0][:20].strip()
        toks.append(f"{n}.{t['surface']}→{t['lemma']}[{t.get('surfaceReading') or ''}]{'*' if t.get('name') else ''}«{g}»")
    print(it['id'], ' '.join(toks))
    if route == 'hybrid': print('    furi:', it['furiganaDict'], ' | CF:', it['furiganaCF'])
