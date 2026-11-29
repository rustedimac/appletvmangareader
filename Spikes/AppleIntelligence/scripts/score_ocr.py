#!/usr/bin/env python3
"""Score ocr-bench output against ground truth.

usage: score_ocr.py <out/ocr dir> <gt dir> <summary.json>

Metrics (per configuration and set):
  CER raw   : whitespace removed, nothing else
  CER norm  : NFKC, case folded, whitespace + punctuation + symbols removed
  recall    : share of ground-truth bubbles found at all (>= half of their characters matched)
Method: every OCR line is assigned to the ground-truth bubble whose text contains it best
(semi-global edit distance, so reading order and box accuracy do not matter); the lines of a
bubble are then put in the order in which they occur in the bubble text and compared with it.
Engines that only return a transcript (Live Text) are scored by the best matching substring.
Ground truth items flagged 'uncertain' are left out. Punctuation-only bubbles are left out.
"""
import json, sys, os, glob, re, unicodedata, statistics
from collections import defaultdict

def norm_raw(s): return re.sub(r'\s+', '', s)
def norm(s):
    s = unicodedata.normalize('NFKC', s).casefold()
    return ''.join(c for c in s if not c.isspace() and unicodedata.category(c)[0] not in 'PSZC')

def edit(a, b):
    if not a: return len(b)
    if not b: return len(a)
    prev = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        cur = [i]
        for j, cb in enumerate(b, 1):
            cur.append(min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (ca != cb)))
        prev = cur
    return prev[-1]

def sub_edit(needle, hay):
    """min edit distance of needle against any substring of hay; returns (dist, end index in hay)"""
    if not needle: return 0, 0
    prev = [0] * (len(hay) + 1)
    for i, ca in enumerate(needle, 1):
        cur = [i]
        for j, cb in enumerate(hay, 1):
            cur.append(min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (ca != cb)))
        prev = cur
    d = min(prev); return d, prev.index(d)

def load_gt(gt_dir):
    gt = {}
    for lang in ['ja', 'kr']:
        d = json.load(open(f'{gt_dir}/gt_A_{lang}.json'))
        for k, v in d.items():
            items = []
            for it in v['items']:
                if it.get('hidden') or len(it['text']) > 120: continue   # long credit blocks are left out (slow, not manga text)
                lines = it['text'].split('\n')
                cjk = [l for l in lines if re.search(r'[^\x00-\x7f]', l)]
                if cjk and len(cjk) < len(lines):  # leftover overflow lines from the English source are not on the page
                    lines = [l for l in lines if re.search(r'[^\x00-\x7f]', l) or not re.search(r'[A-Za-z]{2,}', l)]
                sfx = abs(it.get('rotation', 0)) > 3 or it.get('layer') in ('fx',)
                items.append({'text': '\n'.join(lines), 'box': it['box'], 'kind': 'sfx' if sfx else 'speech', 'vertical': it.get('vertical', False),
                              'small': it.get('fontPx', 99) / v['height'] < 0.009})
            gt[f'{lang}_Pepper-and-Carrot_by-David-Revoy_{k}'] = items
    for name, prefix in [('gt_D.json', ''), ('gt_C_gotham.json', '')]:
        p = f'{gt_dir}/{name}'
        if os.path.exists(p):
            for k, v in json.load(open(p)).items(): gt[prefix + k] = v['items']
    return gt

def center(b): return ((b[0] + b[2]) / 2, (b[1] + b[3]) / 2)

def score_page(res, items, nf):
    """returns per-item list of (gt_len, dist, found) and number of unassigned OCR chars"""
    gts = [nf(i['text']) for i in items]
    out = [None] * len(items)
    lines = [l for l in res.get('lines', []) if nf(l['text'])]
    if not lines and res.get('transcript'):
        hay = nf(res['transcript'])
        for k, g in enumerate(gts):
            if not g: continue
            d, _ = sub_edit(g, hay)
            out[k] = (len(g), min(d, len(g)), d <= len(g) * 0.5)
        return out, 0
    assigned = defaultdict(list); extra = 0
    for l in lines:
        t = nf(l['text']); best = None
        for k, g in enumerate(gts):
            if not g: continue
            if len(t) <= len(g) + 2: d, end = sub_edit(t, g)
            else: d, end = edit(t, g), len(g)
            rel = d / max(1, len(t))
            cx, cy = center(l['box']); gx, gy = center(items[k]['box'])
            # distance is only a tie-breaker (ground-truth boxes are approximate)
            dist = abs(cx - gx) + abs(cy - gy)
            key = (round(rel, 2), dist)
            if best is None or key < best[0]: best = (key, k, end)
        if best and best[0][0] <= 0.5: assigned[best[1]].append((best[2], t))
        else: extra += len(t)
    for k, g in enumerate(gts):
        if not g: continue
        hyp = ''.join(t for _, t in sorted(assigned.get(k, [])))
        d = edit(hyp, g) if hyp else len(g)
        out[k] = (len(g), min(d, max(len(g), len(hyp))), bool(hyp) and d <= len(g) * 0.5)
    return out, extra

def cats(it):
    c = ['all']
    c.append('vertical' if it.get('vertical') else 'horizontal')
    kind = it.get('kind', 'speech')
    c.append('sfx' if kind == 'sfx' else ('typeset' if not it.get('hand') else 'handwritten'))
    if it.get('hand'): c.append('handwritten')
    if it.get('small') or it.get('furigana'): c.append('small_or_furigana')
    if it.get('tone'): c.append('on_screentone')
    return sorted(set(c))

def main(ocr_dir, gt_dir, out_path, only=None):
    only = only.split(',') if only else None
    gt = load_gt(gt_dir)
    summary = []
    for set_dir in sorted(glob.glob(f'{ocr_dir}/*/')):
        setname = os.path.basename(set_dir.rstrip('/'))
        if setname.startswith('_') or (only and setname not in only): continue
        for cfg_dir in sorted(glob.glob(f'{set_dir}*/')):
            tag = os.path.basename(cfg_dir.rstrip('/'))
            agg = {m: defaultdict(lambda: [0, 0, 0, 0]) for m in ('raw', 'norm')}  # cat -> [gt chars, dist, bubbles, found]
            warm, first, peak, nlines, pages, extra_chars, errs, cold = [], [], 0, 0, 0, 0, 0, None
            for f in sorted(glob.glob(f'{cfg_dir}*.json')):
                r = json.load(open(f)); pages += 1
                warm.append(r['warmMedianMs']); first.append(r['firstMs']); peak = max(peak, r['peakFootprintMB'])
                if r.get('isFirstInProcess'): cold = r['firstMs']
                nlines += len(r.get('lines', [])); errs += 1 if r.get('error') else 0
                key = r['page'] if r['page'] in gt else (r['page'] if setname != 'C' else None)
                if setname == 'C' and r['page'] == '1' and 'gotham' in open(f).read(200) + f: key = None
                items = gt.get(r['page'])
                if setname == 'C': items = gt.get('1') if r['imageSize'][0] == 750 else None
                if not items: continue
                for m, nf in (('raw', norm_raw), ('norm', norm)):
                    res, extra = score_page(r, items, nf)
                    if m == 'norm': extra_chars += extra
                    for it, s in zip(items, res):
                        if s is None or it.get('uncertain') or it.get('punct'): continue
                        for c in cats(it):
                            a = agg[m][c]; a[0] += s[0]; a[1] += s[1]; a[2] += 1; a[3] += 1 if s[2] else 0
            row = {'set': setname, 'tag': tag, 'pages': pages, 'lines': nlines, 'errors': errs, 'coldMs': cold,
                   'warmMedianMs': round(statistics.median(warm), 1) if warm else None,
                   'warmMeanMs': round(statistics.mean(warm), 1) if warm else None,
                   'peakFootprintMB': round(peak, 1), 'extraCharsNorm': extra_chars, 'cats': {}}
            for c in agg['norm']:
                n = agg['norm'][c]; rw = agg['raw'][c]
                row['cats'][c] = {'bubbles': n[2], 'chars': n[0], 'cerNorm': round(n[1] / n[0], 4) if n[0] else None,
                                  'cerRaw': round(rw[1] / rw[0], 4) if rw[0] else None, 'recall': round(n[3] / n[2], 4) if n[2] else None}
            summary.append(row)
    json.dump(summary, open(out_path, 'w'), ensure_ascii=False, indent=1)
    for r in summary:
        a = r['cats'].get('all')
        print(f"{r['set']:8} {r['tag']:16} pages={r['pages']:3} lines={r['lines']:5} warm={r['warmMedianMs']}ms cold={r['coldMs'] and round(r['coldMs'])} peak={r['peakFootprintMB']}MB " +
              (f"CERn={a['cerNorm']:.3f} CERr={a['cerRaw']:.3f} recall={a['recall']:.3f} extra={r['extraCharsNorm']}" if a else ''))

if __name__ == '__main__':
    main(*sys.argv[1:5])
