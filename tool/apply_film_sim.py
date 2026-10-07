#!/usr/bin/env python3
"""把从正文提取出的「胶片模拟」合并进 APP 的配方数据。

## 背景

小程序导出的 `assets/data/recipes.json` 里，358 条配方只有 113 条带
`params["Film Simulation"]` —— 因为当初的解析器只认 `Film Simulation: X` 这种行，
漏掉了配方卡的「加粗标题行」写法。胶片模拟是**整条配方的色彩地基**，
缺了它：详情页不显示这一项、导入相机时也不会写 `0xD192`，
用户以为复现了配方，实际基础色调是机身上一次的设置。

`tool/extract_film_sim.py` 从原文正文把它们提取出来（已对已知的 113 条
独立交叉校验，111/111 一致）。本脚本把结果合并进数据。

## 设计取舍

- **只补空缺，不覆盖已有值**。已有的 113 条是源数据，不动。
- **只合并 confidence=high 的**。medium/low 意味着合集文章里挑不准是哪套配方，
  写错了会把错误的胶片模拟写进相机 —— 那比不写更糟。
- **可重跑且幂等**：已有的不重复插入，跑两次结果一致。
- **不修改小程序仓库**。那是用户的工程，要改得单独确认。

用法：
    python3 tool/extract_film_sim.py     # 先产出提取结果
    python3 tool/apply_film_sim.py       # 再合并进 assets/data/recipes.json
"""

import json
import os
import sys
from collections import Counter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EXTRACTION = os.path.join(ROOT, 'docs', 'evidence', 'film-sim-extraction.json')
RECIPES = os.path.join(ROOT, 'assets', 'data', 'recipes.json')

# 只接受高置信度的提取结果
ACCEPT_CONFIDENCE = {'high'}


def main():
    if not os.path.exists(EXTRACTION):
        raise SystemExit(f'先跑 tool/extract_film_sim.py 生成 {EXTRACTION}')
    if not os.path.exists(RECIPES):
        raise SystemExit(f'找不到 {RECIPES}')

    ext = json.load(open(EXTRACTION, encoding='utf-8'))
    by_id = {x['recipe_id']: x for x in ext['results']}

    data = json.load(open(RECIPES, encoding='utf-8'))
    recipes = data['recipes']

    stats = Counter()
    added, skipped_low, skipped_null, already = [], [], [], []

    for r in recipes:
        params = r.setdefault('params', {})
        if params.get('Film Simulation'):
            already.append(r['id'])
            stats['already'] += 1
            continue

        e = by_id.get(r['id'])
        if not e or not e.get('extracted'):
            skipped_null.append(r['id'])
            stats['no_extraction'] += 1
            continue

        if e.get('confidence') not in ACCEPT_CONFIDENCE:
            skipped_low.append((r['id'], e['extracted'], e.get('confidence')))
            stats['low_confidence'] += 1
            continue

        # 插到最前：113 条已有的里 107 条都在第 0 位
        params['Film Simulation'] = e['extracted']
        r['params'] = {'Film Simulation': params.pop('Film Simulation'), **params}
        added.append((r['id'], e['extracted']))
        stats['added'] += 1

    # 更新 meta：如实记下这次补全
    meta = data.setdefault('meta', {})
    # ⚠️ 幂等保护：**重跑时不要把 added 覆盖成 0**。
    #    本脚本可重复运行（第二次的 added 天然是 0），若直接覆盖，
    #    就把「首次补全了多少条」这条记录抹掉了（实测踩到，
    #    导致 film_simulation_gap_test 读到 added=0）。
    prev = meta.get('filmSimulationBackfill') or {}
    total_added = prev.get('addedTotal', prev.get('added', 0)) + stats['added']
    meta['filmSimulationBackfill'] = {
        'note': '从原文正文的配方卡补全的 Film Simulation。'
                '来源与校验见 docs/evidence/film-sim-extraction.json',
        'generator': 'tool/extract_film_sim.py + tool/apply_film_sim.py',
        'addedTotal': total_added,
        'addedThisRun': stats['added'],
        'acceptedConfidence': sorted(ACCEPT_CONFIDENCE),
    }

    if '--dry-run' not in sys.argv:
        with open(RECIPES, 'w', encoding='utf-8') as fh:
            json.dump(data, fh, ensure_ascii=False, separators=(',', ':'))

    have = sum(1 for r in recipes if (r.get('params') or {}).get('Film Simulation'))
    print('=== 合并完成 ===')
    print(f'  原有 Film Simulation: {stats["already"]}')
    print(f'  本次补全:            {stats["added"]}')
    print(f'  合计:                {have} / {len(recipes)} 条')
    print()
    print(f'  仍缺（正文里没有可确定的胶片模拟）: {stats["no_extraction"]}')
    print(f'  因置信度不足而**刻意跳过**:        {stats["low_confidence"]}')
    if stats['low_confidence']:
        print('    （合集文章里挑不准是哪套配方 —— 写错会把错误的胶片模拟'
              '写进相机，比不写更糟）')
        for rid, v, c in skipped_low[:8]:
            print(f'      {rid[:48]}  候选={v!r}  confidence={c}')

    if added:
        print()
        print('  本次补全的取值分布：')
        for k, n in Counter(v for _, v in added).most_common():
            print(f'    {k:26s} {n}')
    if '--dry-run' in sys.argv:
        print('\n  （--dry-run：未写盘）')
    else:
        print(f'\n  已写回: {RECIPES}')


if __name__ == '__main__':
    main()
