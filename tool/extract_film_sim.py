#!/usr/bin/env python3
"""从小程序配方库的原文正文里提取「胶片模拟」。

## 为什么需要它

`fuji_recipes_db.json`（Fuji X Weekly 存档）的 358 条配方里，只有 113 条的
`params["Film Simulation"]` 有值。其余 245 条**不是原文没写**，而是当初的解析器
只认 `Film Simulation: X` 这种带标签的行，没认配方卡的「加粗标题行」写法：

```
**Provia**                    ← 胶片模拟在这里（加粗、无冒号、紧邻参数行）
**Dynamic Range: DR400**
**Highlight: +1**
**Shadow: -1**
```

## 识别规则（四条，逐条都是实测踩出来的）

1. **显式行**：卡片里任意位置的 `Film Simulation: X`（实测它**不一定在首位**，
   有 `Filters: …` 排在它前面的卡片）。
2. **加粗标题行**：卡片里第一个「不含冒号且是已知胶片模拟名」的元素。
3. **合集文章**：一篇含 2–4 套卡片（实测 78 条）。库里只存了其中一套，
   故**先筛出含胶片模拟的卡**，再在候选里按「哪张卡的参数行与库里 `params`
   最吻合」定位。少了「先筛」这一步会挑到碎片卡（如只有 `White Balance: …`
   的一张），提取结果就成 null。
4. **整篇不加粗**：有的文章整张卡都不加粗，只能按行找，且取**最后一个**
   —— 与原解析器一致（库里存的就是最后一套）。

## ⚠️ 加粗标记经常是坏的（实测）

- `**Film Simulation: Nostalgic Neg**.` —— 收尾 `**` 后还跟了个句点
- `**Film Simulation: Acros **(including +Ye, +R, or +G)` —— `**` 后还有一长串
故 BOLD 正则只要求「行首 `**` 且行内有收尾 `**`」，并容忍尾部残留。

## ⚠️ 与 `existing_fs` 的比对必须「归一」且必须「独立」

- **独立**：一律从正文重新提取再比对。**绝不能回显 `existing_fs`** ——
  那会让「交叉校验 100%」变成循环论证（此前委派的 Codex 版本正是如此：
  113 条 extracted 与 existing **逐字相同 113/113**，等于没校验）。
- **归一**：库里存的值本身带 markdown 残留（`'Nostalgic Neg**.'`、
  `'Acros (**or** **Acros+Y, …**)'`），不归一就会拿「脏值」判「干净值」错。
  实测有 10 条属此 —— 它们恰恰是本提取更正确。

用法：
    python3 tool/extract_film_sim.py
输出：
    docs/evidence/film-sim-extraction.json
"""

import json
import os
import re
from collections import Counter

SRC_DB = '/Users/xingchen/Desktop/DeepSeek harness/fuji-x-weekly/fuji_recipes_db.json'
OUT = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    'docs', 'evidence', 'film-sim-extraction.json',
)

# 官方胶片模拟名（含收录里的异写）。小写、去尾句点后比对。
FILM_SIMS = {
    'provia', 'provia/std', 'provia/standard', 'std', 'velvia', 'astia',
    'pro neg. hi', 'pro neg hi', 'pro neg. std', 'pro neg std',
    'monochrome', 'b&w', 'sepia', 'classic chrome', 'acros',
    'eterna', 'eterna bleach bypass', 'bleach bypass',
    'nostalgic neg.', 'nostalgic neg', 'nostalgic',
    'reala ace', 'reala', 'classic neg.', 'classic neg', 'classic negative',
    'cc', 'nc', 'neo classic',
}

# 同义写法 → 规范名。实测提取结果里出现的变体（大小写/尾句点/缩写）。
CANONICAL = {
    'provia': 'Provia', 'provia/std': 'Provia', 'provia/standard': 'Provia',
    'std': 'Provia',
    'velvia': 'Velvia', 'astia': 'Astia',
    'pro neg. hi': 'PRO Neg. Hi', 'pro neg hi': 'PRO Neg. Hi',
    'pro neg. std': 'PRO Neg. Std', 'pro neg std': 'PRO Neg. Std',
    'monochrome': 'Monochrome', 'b&w': 'Monochrome', 'sepia': 'Sepia',
    'classic chrome': 'Classic Chrome', 'acros': 'Acros',
    'eterna': 'Eterna', 'eterna bleach bypass': 'Eterna Bleach Bypass',
    'bleach bypass': 'Eterna Bleach Bypass',
    'nostalgic neg.': 'Nostalgic Neg.', 'nostalgic neg': 'Nostalgic Neg.',
    'nostalgic': 'Nostalgic Neg.',
    'reala ace': 'Reala Ace', 'reala': 'Reala Ace',
    'classic neg.': 'Classic Negative', 'classic neg': 'Classic Negative',
    'classic negative': 'Classic Negative',
    'cc': 'Classic Chrome', 'neo classic': 'Classic Chrome',
    'nc': 'Classic Negative',
}

# 这些**不是胶片模拟名**，是原文里的说明性取值，必须落成 null。
NOT_A_SIM = {'any', 'see below', 'n/a', 'none', ''}

BOLD = re.compile(r'^\s*\*\*(.+?)\*\*\s*(.*)$')
PARAM = re.compile(r'^([^:：]{2,40})\s*[:：]\s*(.*)$')


def normalize(s):
    """归一：去 markdown 残留、首尾空白、尾部残留标点。"""
    s = str(s).replace('\u00a0', ' ').strip()
    s = re.sub(r'[*_]{1,}', '', s).strip()
    # 加粗标记坏掉时会留下 `(` `，` 之类
    return s.strip(' (（,，、;；:：')


def canon(s):
    """比对用的强归一（**两边都要做**）。"""
    s = normalize(s).lower()
    s = re.sub(r'\s+', ' ', s).strip().rstrip('.')
    # `(including +Ye, +R, or +G)` / `(+Y, +R, +G)` 是同一支模拟的变体说明，
    # 不影响基底名；拿它判「不一致」是误报（实测 3 条属此）。
    s = re.sub(r'\s*\(.*\)\s*$', '', s).strip()
    # 最后过一遍同义归并：`Provia/STD` 就是 Provia 的完整写法，不该判为不一致
    return CANONICAL.get(s, s).lower()


def to_canonical(value):
    """提取值 → 规范名；不属于胶片模拟的返回 None。"""
    if not value:
        return None
    v = normalize(value)
    key = v.lower().rstrip('.')
    if key in NOT_A_SIM:
        return None
    if key in CANONICAL:
        return CANONICAL[key]
    # `Acros+G` / `Monochrome+R` 是**不同的枚举值**，保留后缀
    m = re.match(r'^(acros|monochrome)\s*\+\s*([a-z]+)$', key)
    if m:
        return m.group(1).title() + '+' + m.group(2).upper()
    return v


def is_film_sim(name):
    n = normalize(name).lower().rstrip('.')
    if n in FILM_SIMS:
        return True
    # `Acros (including …)` / `Acros+Y` / `Monochrome +R`
    return n.startswith(('acros', 'monochrome')) and len(n) < 60


def film_sim_of(card):
    """卡片 → 胶片模拟名（先找显式行，再找加粗标题行）。"""
    if not card:
        return None
    # ① 显式 `Film Simulation: X`，卡片任意位置
    for item in card:
        m = PARAM.match(normalize(item))
        if m and normalize(m.group(1)).lower() == 'film simulation':
            v = normalize(m.group(2))
            if v:
                return v
    # ② 加粗标题行：首个「不含冒号且是已知名」的元素
    for item in card:
        v = normalize(item)
        if not v or PARAM.match(v):
            continue
        if is_film_sim(v):
            return v
    return None


def film_sim_from_plain(text):
    """整篇不加粗时按行找，取**最后一个**（与原解析器一致）。"""
    found = None
    for m in re.finditer(r'Film\s*Simulation\s*[:：]\s*([^\n]*)', text or '', re.I):
        v = normalize(m.group(1))
        v = re.sub(r'\(.*$', '', v).strip()
        if v and is_film_sim(v):
            found = v
    return found


def card_params(card):
    """卡片里的参数行 → {小写键: 小写值}。"""
    out = {}
    for item in card[1:]:
        m = PARAM.match(normalize(item))
        if m:
            out[normalize(m.group(1)).lower()] = normalize(m.group(2)).lower()
    return out


def split_cards(body):
    """正文 → 卡片列表；每张卡是「已去掉 `**` 的元素」数组。"""
    lines = (body or '').split('\n')
    cards, run = [], []
    for line in lines:
        m = BOLD.match(line)
        if m:
            run.append(m.group(1))
            continue
        if run:
            cards.append(run)
            run = []
    if run:
        cards.append(run)
    return cards


def pick_card(cards, params):
    """挑出与库里 params 最吻合、且**含胶片模拟**的那张卡。"""
    if not cards:
        return None, 0, 0

    want = {
        normalize(k).lower(): normalize(v).lower()
        for k, v in (params or {}).items()
    }

    if len(cards) == 1:
        return film_sim_of(cards[0]), 0, 1

    # ⚠️ 先筛出含胶片模拟的卡再比对：否则可能挑到碎片卡（只有 `White Balance: …`）
    pairs = [(c, film_sim_of(c)) for c in cards]
    with_fs = [(c, fs) for c, fs in pairs if fs]
    pool = with_fs if with_fs else pairs

    best, best_hit, best_fs = None, -1, None
    for c, fs in pool:
        cp = card_params(c)
        hit = sum(1 for k, v in cp.items() if want.get(k) == v)
        if hit > best_hit:
            best, best_hit, best_fs = c, hit, fs
    return best_fs, best_hit, len(cards)


def main():
    if not os.path.exists(SRC_DB):
        raise SystemExit(f'源库不存在：{SRC_DB}')
    recipes = json.load(open(SRC_DB, encoding='utf-8'))['recipes']

    results, mismatches, not_a_sim = [], [], []
    stats = Counter()

    for r in recipes:
        params = r.get('params') or {}
        existing = params.get('Film Simulation')
        body = r.get('body') or ''
        cards = split_cards(body)
        fs, hit, n_cards = pick_card(cards, params)
        if not fs:
            fs = film_sim_from_plain(body)  # 整篇不加粗的兜底

        if n_cards > 1:
            stats['multi_card'] += 1

        raw_fs = fs
        if fs:
            merged = to_canonical(fs)
            if merged is None:
                not_a_sim.append({'recipe_id': r['id'], 'value': raw_fs})
                fs = None
            else:
                fs = merged

        if fs:
            stats['extracted'] += 1
            conf = 'high' if (n_cards <= 1 or hit >= 3) else 'low'
        else:
            conf = 'null'
        stats[f'conf_{conf}'] += 1

        if existing and fs and canon(existing) != canon(fs):
            mismatches.append({
                'recipe_id': r['id'],
                'existing': existing,
                'extracted': fs,
                'card_count': n_cards,
                'param_hit': hit,
            })

        results.append({
            'recipe_id': r['id'],
            'existing_fs': existing,
            'extracted': fs,
            'confidence': conf,
            'card_count': n_cards,
            'param_hit': hit,
        })

    known = [x for x in results if x['existing_fs']]
    compared = [x for x in known if x['extracted']]
    agree = sum(1 for x in compared if canon(x['existing_fs']) == canon(x['extracted']))

    meta = {
        'generator': 'tool/extract_film_sim.py',
        'source_db': SRC_DB,
        'note': '从正文配方卡提取胶片模拟。校验是**独立**的：一律从正文重新提取'
                '再与已知 113 条比对，绝不回显 existing_fs。',
        'total_recipes': len(results),
        'extracted_count': stats['extracted'],
        'null_count': stats['conf_null'],
        'multi_card_count': stats['multi_card'],
        'confidence_distribution': {
            k.replace('conf_', ''): v
            for k, v in stats.items() if k.startswith('conf_')
        },
        'known_count': len(known),
        'known_compared': len(compared),
        'independent_match_count': agree,
        'independent_match_rate': round(agree * 100.0 / len(known), 2) if known else None,
        'mismatch_count': len(mismatches),
    }

    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, 'w', encoding='utf-8') as fh:
        json.dump(
            {'meta': meta, 'mismatches': mismatches,
             'not_a_film_sim': not_a_sim, 'results': results},
            fh, ensure_ascii=False, indent=1)

    print('=== 提取完成 ===')
    for k, v in meta.items():
        if k != 'note':
            print(f'  {k}: {v}')

    # ⚠️ 判断一致性必须看**实际比对过的条数**，不能只看 mismatches 是否为空 ——
    #    若 extracted 全为 null，mismatches 也是空的，会假报「全部一致」。
    print()
    na_ids = {x['recipe_id'] for x in not_a_sim}
    missed = [x for x in known
              if not x['extracted'] and x['recipe_id'] not in na_ids]
    if missed:
        print(f'⚠️ 已知 {len(known)} 条里有 {len(missed)} 条没提取出来，**未参与比对**：')
        for x in missed:
            print(f"     {x['recipe_id'][:52]}  已知={x['existing_fs']!r}")
    if mismatches:
        print(f'⚠️ 不一致 {len(mismatches)} 条：')
        for m in mismatches:
            print(f"   {m['recipe_id'][:48]}")
            print(f"      已知={m['existing']!r}  提取={m['extracted']!r}")
    if len(compared) == len(known) and not mismatches:
        print(f'✅ 已知 {len(known)} 条**全部独立提取出来且全部一致**（非回显）')

    if not_a_sim:
        print(f'\n  落成 null 的说明性取值 {len(not_a_sim)} 条'
              f'（如 "Any (See Below)"，本就不是胶片模拟名）')

    bad = [x for x in results if x['extracted'] and PARAM.match(x['extracted'])]
    print(f'\n  自检：提取值含参数行的条数（必须为 0）: {len(bad)}')
    print(f'  输出: {OUT}')


if __name__ == '__main__':
    main()
