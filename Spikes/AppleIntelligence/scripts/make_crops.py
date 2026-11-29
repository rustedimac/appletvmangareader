#!/usr/bin/env python3
"""Build the per-bubble crop lists for ocr-bench --variant crops from the ground-truth files."""
import json, sys, os
gt_dir, out_dir = sys.argv[1], sys.argv[2]
os.makedirs(out_dir, exist_ok=True)
for lang in ['ja', 'kr']:
    gt = json.load(open(f'{gt_dir}/gt_A_{lang}.json'))
    crops = {f'{lang}_Pepper-and-Carrot_by-David-Revoy_{k}': [i['box'] for i in v['items'] if not i.get('hidden')] for k, v in gt.items()}
    json.dump(crops, open(f'{out_dir}/crops_A_{lang}.json', 'w'))
gt = json.load(open(f'{gt_dir}/gt_D.json'))
json.dump({k: [i['box'] for i in v['items']] for k, v in gt.items()}, open(f'{out_dir}/crops_D.json', 'w'))
