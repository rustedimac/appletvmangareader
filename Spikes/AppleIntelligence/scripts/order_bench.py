#!/usr/bin/env python3
"""Reading order: group OCR lines into speech-bubble blocks and order them for manga
(right-to-left, top-to-bottom). Compared with the hand-made reading order of the ground truth.

usage: order_bench.py <out/ocr/<set>/<tag> dir> <gt dir> [ltr]
Routes compared:
  api      : order in which Vision returns the lines
  para     : RecognizeDocumentsRequest paragraphs, in API order
  cluster  : own geometric clustering of lines + recursive XY-cut ordering (right column first)
Metrics: pair = share of ground-truth neighbour pairs (bubble i, i+1, both found) that come out
in the right relative order; exact = pages whose whole bubble sequence is right;
columns = bubbles with 2+ lines whose lines are already in reading order inside the bubble.
"""
import json, sys, glob, os
sys.path.insert(0, os.path.dirname(__file__))
import score_ocr as S
from collections import defaultdict

def assign(lines, items):
    gts = [S.norm(i['text']) for i in items]; out = []
    for l in lines:
        t = S.norm(l['text']); best = None
        if not t: out.append(None); continue
        for k, g in enumerate(gts):
            if not g: continue
            d, end = S.sub_edit(t, g) if len(t) <= len(g) + 2 else (S.edit(t, g), len(g))
            cx, cy = S.center(l['box']); gx, gy = S.center(items[k]['box'])
            key = (round(d / max(1, len(t)), 2), abs(cx - gx) + abs(cy - gy))
            if best is None or key < best[0]: best = (key, k, end)
        out.append((best[1], best[2]) if best and best[0][0] <= 0.5 else None)
    return out

def cluster(lines, rtl):
    """Union lines that are neighbours: vertical columns side by side (or horizontal lines stacked)."""
    n = len(lines); parent = list(range(n))
    def find(a):
        while parent[a] != a: parent[a] = parent[parent[a]]; a = parent[a]
        return a
    for i in range(n):
        for j in range(i + 1, n):
            a, b = lines[i]['box'], lines[j]['box']
            wa, ha, wb, hb = a[2]-a[0], a[3]-a[1], b[2]-b[0], b[3]-b[1]
            va, vb = ha > wa * 1.2, hb > wb * 1.2
            if va and vb:      # vertical columns: close in x, overlapping in y
                gap = max(a[0], b[0]) - min(a[2], b[2]); ov = min(a[3], b[3]) - max(a[1], b[1])
                if gap < 0.9 * min(wa, wb) and ov > -0.3 * min(ha, hb): parent[find(i)] = find(j)
            elif not va and not vb:   # horizontal lines: close in y, overlapping in x
                gap = max(a[1], b[1]) - min(a[3], b[3]); ov = min(a[2], b[2]) - max(a[0], b[0])
                if gap < 0.9 * min(ha, hb) and ov > 0.2 * min(wa, wb): parent[find(i)] = find(j)
    groups = defaultdict(list)
    for i in range(n): groups[find(i)].append(i)
    out = []
    for g in groups.values():
        vert = sum(1 for i in g if lines[i]['box'][3]-lines[i]['box'][1] > (lines[i]['box'][2]-lines[i]['box'][0]) * 1.2) * 2 >= len(g)
        g = sorted(g, key=lambda i: (-lines[i]['box'][0]) if vert else lines[i]['box'][1])
        xs0 = min(lines[i]['box'][0] for i in g); ys0 = min(lines[i]['box'][1] for i in g)
        xs1 = max(lines[i]['box'][2] for i in g); ys1 = max(lines[i]['box'][3] for i in g)
        out.append({'lines': g, 'box': [xs0, ys0, xs1, ys1]})
    return out

def xycut(blocks, rtl, depth=0):
    if len(blocks) <= 1: return blocks
    # horizontal cut: widest empty band in y
    ys = sorted(blocks, key=lambda b: b['box'][1]); best = None; top = ys[0]['box'][3]
    for k in range(1, len(ys)):
        gap = ys[k]['box'][1] - top
        if gap > 0.004 and (best is None or gap > best[0]): best = (gap, k)
        top = max(top, ys[k]['box'][3])
    xs = sorted(blocks, key=lambda b: b['box'][0]); bestx = None; right = xs[0]['box'][2]
    for k in range(1, len(xs)):
        gap = xs[k]['box'][0] - right
        if gap > 0.004 and (bestx is None or gap > bestx[0]): bestx = (gap, k)
        right = max(right, xs[k]['box'][2])
    # prefer the cut direction with the larger gap relative to page (y gaps count 1.4x: tiers come first in manga)
    if best and (not bestx or best[0] * 1.4 >= bestx[0]):
        return xycut(ys[:best[1]], rtl, depth + 1) + xycut(ys[best[1]:], rtl, depth + 1)
    if bestx:
        l, r = xs[:bestx[1]], xs[bestx[1]:]
        return (xycut(r, rtl, depth + 1) + xycut(l, rtl, depth + 1)) if rtl else (xycut(l, rtl, depth + 1) + xycut(r, rtl, depth + 1))
    return sorted(blocks, key=lambda b: (b['box'][1], -b['box'][0] if rtl else b['box'][0]))

def pair_score(seq, n):
    """seq: bubble ids in output order (first occurrence). returns (correct pairs, pairs)"""
    pos = {}
    for i, b in enumerate(seq): pos.setdefault(b, i)
    ok = tot = 0
    for b in range(n - 1):
        if b in pos and b + 1 in pos: tot += 1; ok += pos[b] < pos[b + 1]
    return ok, tot

def main(d, gt_dir, rtl=True):
    gt = S.load_gt(gt_dir); res = defaultdict(lambda: [0, 0, 0, 0]); col = [0, 0]; clusterq = [0, 0, 0]
    for f in sorted(glob.glob(f'{d}/*.json')):
        r = json.load(open(f)); items = gt.get(r['page'])
        if not items: continue
        lines = [l for l in r['lines'] if S.norm(l['text'])]
        asg = assign(lines, items)
        n = len(items)
        want = [k for k in range(n) if any(a and a[0] == k for a in asg)]
        routes = {'api': [a[0] for a in asg if a]}
        if any(l.get('para') is not None for l in lines):
            routes['para'] = [a[0] for a, l in sorted(zip(asg, lines), key=lambda x: x[1].get('para', 0)) if a]
        blocks = xycut(cluster(lines, rtl), rtl)
        routes['cluster'] = [asg[i][0] for b in blocks for i in b['lines'] if asg[i]]
        for name, seq in routes.items():
            ok, tot = pair_score(seq, n); a = res[name]; a[0] += ok; a[1] += tot; a[2] += 1
            first = []; [first.append(x) for x in seq if x not in first]
            a[3] += first == want
        # clustering quality: a block is pure if all its lines belong to one bubble; a bubble is whole if in one block
        for b in blocks:
            ids = {asg[i][0] for i in b['lines'] if asg[i]}
            if ids: clusterq[0] += 1; clusterq[1] += len(ids) == 1
        # column order inside bubbles, API order
        by = defaultdict(list)
        for a in asg:
            if a: by[a[0]].append(a[1])
        for k, ends in by.items():
            if len(ends) >= 2: col[1] += 1; col[0] += ends == sorted(ends)
    for name, a in res.items():
        print(f"{name:8} pair order {a[0]}/{a[1]} = {a[0]/max(1,a[1]):.3f}   pages fully in order {a[3]}/{a[2]}")
    print(f"columns in reading order inside a bubble (API order): {col[0]}/{col[1]}")
    print(f"own clustering: {clusterq[1]}/{clusterq[0]} blocks contain exactly one ground-truth bubble")

if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2], rtl=(len(sys.argv) < 4 or sys.argv[3] != 'ltr'))
