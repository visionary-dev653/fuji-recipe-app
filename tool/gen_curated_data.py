#!/usr/bin/env python3
"""把「配方收录」数据从小程序侧转成 APP 资产。

## 数据来源（两处，按 id 合并）

1. **模拟器存储缓存**（主，最新）
   微信开发者工具把小程序 `wx.setStorageSync('curatedCache')` 落在
   `~/Library/Application Support/微信开发者工具/<hash>/WeappSimulator/WeappStorage/*.json`。
   这是小程序**实际从云数据库拿到的**列表，字段最全（含 params）。
2. **数据库导出**（辅，补字段）
   `scripts/curated_assets/_backup/curated_recipes-*.json` 是历次 tcb 导出，
   比缓存多了 `sourceUrl` / `createdAt` 等。

两份按 id 合并：缓存为准，导出补上缺失字段。

## 输出

- `assets/data/curated-recipes.json`       全量（详情页用）
- `assets/data/curated-recipes-lite.json`  轻量索引（列表/搜索/收藏用）
- `assets/data/curated-image-sizes.json`   封面尺寸（防首屏抖动，同静态库做法）

⚠️ **不打包图片二进制** —— 与静态库一致（APP 目前拿不到图片二进制，
见迁移文档 §9.1 / 决策项 4）。这里只出路径与尺寸表。

用法：
    python3 tool/gen_curated_data.py [缓存 JSON 路径]
    python3 tool/gen_curated_data.py --cloud-snapshot <云数据库导出 JSON>

实时快照为权威输入，仅导入 published，不从旧缓存/备份补字段。
相机短名称由 tool/curated_camera_names.json 按稳定 ID 单独维护；中文标题原样保留。
"""

import json
import os
import sys
import glob
import hashlib
import argparse
import re
from pathlib import Path
from datetime import datetime, timezone

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MINI = '/Users/xingchen/Documents/微信小程序大赛。'
CURATED_ASSETS = os.path.join(MINI, 'scripts', 'curated_assets')
BACKUP_GLOB = os.path.join(CURATED_ASSETS, '_backup', 'curated_recipes-*.json')
OUT_DIR = os.path.join(ROOT, 'assets', 'data')
CAMERA_NAMES = os.path.join(ROOT, 'tool', 'curated_camera_names.json')

DEFAULT_CACHE_GLOB = os.path.expanduser(
    '~/Library/Application Support/微信开发者工具/*/WeappSimulator/WeappStorage/*.json'
)


def find_cache(path=None):
    """定位模拟器存储里含 curatedCache 的那个文件。"""
    if path:
        return path
    for f in glob.glob(DEFAULT_CACHE_GLOB):
        try:
            with open(f, encoding='utf-8') as fh:
                d = json.load(fh)
        except Exception:
            continue
        for slot in d.values():
            if isinstance(slot, dict) and 'curatedCache' in slot:
                return f
    raise SystemExit('找不到含 curatedCache 的模拟器存储文件，请手动传入路径')


def load_cache_items(path):
    with open(path, encoding='utf-8') as fh:
        d = json.load(fh)
    for slot in d.values():
        if isinstance(slot, dict) and 'curatedCache' in slot:
            payload = slot['curatedCache']
            if isinstance(payload, str):
                payload = json.loads(payload)
            elif isinstance(payload, dict) and 'data' in payload:
                payload = json.loads(payload['data'])
            return payload.get('items') or [], payload.get('ts')
    raise SystemExit(f'{path} 里没有 curatedCache')


def load_backup_index():
    """历次数据库导出 → {id: item}（后来的导出覆盖先前的）。"""
    out = {}
    for f in sorted(glob.glob(BACKUP_GLOB)):
        try:
            with open(f, encoding='utf-8') as fh:
                arr = json.load(fh)
        except Exception:
            continue
        if isinstance(arr, list):
            for it in arr:
                if isinstance(it, dict) and it.get('id'):
                    out[it['id']] = it
    return out


def image_size(path):
    """读图片像素尺寸；失败返回 None（不因为一张图坏掉就中断）。"""
    try:
        from PIL import Image
        with Image.open(path) as im:
            return [im.width, im.height]
    except Exception:
        return None


def to_date(raw):
    """`2026-09-04T22:42:23.952Z` → `2026-09-04`。"""
    if not raw or not isinstance(raw, str):
        return ''
    return raw[:10] if len(raw) >= 10 and raw[4] == '-' else ''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('cache_path', nargs='?')
    parser.add_argument('--cloud-snapshot', help='云数据库导出的 JSON 数组（仅导入 published）')
    args = parser.parse_args()
    if args.cloud_snapshot:
        cache_path = args.cloud_snapshot
        with open(cache_path, encoding='utf-8') as fh:
            records = json.load(fh)
        if not isinstance(records, list):
            raise SystemExit('云端快照必须是 JSON 数组')
        items = [it for it in records if it.get('status') == 'published']
        backups = {}  # 实时云端为准，不用历史缓存补回已清空的字段。
        source = {'project': '微信小程序「胶片配方顾问」云数据库',
                  'collection': 'curated_recipes', 'via': os.path.basename(cache_path),
                  'sha256': hashlib.sha256(Path(cache_path).read_bytes()).hexdigest(),
                  'note': '实时只读导出，过滤 published；未使用模拟器缓存或历史备份'}
        print(f'云端快照: {cache_path}；发布条目 {len(items)}')
    else:
        cache_path = find_cache(args.cache_path)
        items, _ = load_cache_items(cache_path)
        backups = load_backup_index()
        source = {'project': '微信小程序「胶片配方顾问」云数据库 curated_recipes 集合',
                  'via': os.path.basename(cache_path),
                  'note': '模拟器 curatedCache，历史导出仅补缺失字段'}
        print(f'缓存: {cache_path}；条目 {len(items)}')

    with open(CAMERA_NAMES, encoding='utf-8') as fh:
        camera_names = json.load(fh)
    seen_ids, seen_names = set(), set()
    for it in items:
        rid = it.get('id')
        name = camera_names.get(rid, '')
        if not rid or rid in seen_ids:
            raise SystemExit(f'配方 ID 缺失或重复：{rid}')
        if not re.fullmatch(r'[A-Z0-9 ]{1,14}', name) or name != name.strip() or name in seen_names:
            raise SystemExit(f'相机名称缺失、不合法或重复：{rid}；请维护 {CAMERA_NAMES}')
        seen_ids.add(rid)
        seen_names.add(name)

    items.sort(key=lambda r: r['id'], reverse=True)
    full, lite, sizes = [], [], {}
    missing_cover = []

    for it in items:
        rid = it.get('id')
        if not rid:
            continue
        bak = backups.get(rid, {})

        images = list(it.get('images') or bak.get('images') or [])
        cover = images[0] if images else ''

        # 封面尺寸：从本地素材目录读（与上传到云存储的是同一批文件）
        if cover:
            d = os.path.join(CURATED_ASSETS, rid)
            if os.path.isdir(d):
                files = sorted(
                    f for f in os.listdir(d)
                    if f.lower().endswith(('.jpg', '.jpeg', '.png'))
                )
                if files:
                    sz = image_size(os.path.join(d, files[0]))
                    if sz:
                        sizes[cover] = sz
                else:
                    missing_cover.append(rid)
            else:
                missing_cover.append(rid)

        common = {
            'id': rid,
            'title': it.get('title') or bak.get('title') or '',
            'titleZh': it.get('titleZh') or it.get('title') or rid,
            'cameraName': camera_names[rid],
            'category': it.get('category') or '我的收录',
            'models': it.get('models') or [],
            'tags': it.get('tags') or [],
            'coverRel': cover,
            'curated': True,
            'sourceName': it.get('sourceName') or bak.get('sourceName') or '',
        }

        full.append({
            **common,
            'date': to_date(it.get('updatedAt') or bak.get('updatedAt')
                            or it.get('createdAt') or bak.get('createdAt')),
            # 收录是用户自己写的，没有原文链接；有来源链接（如小红书）就带上
            'url': it.get('sourceUrl') or bak.get('sourceUrl') or '',
            'params': it.get('params') or {},
            'images': images,
        })
        lite.append(common)

    # 排序：新的在前（与小程序「收录置顶」一致）
    def key(r):
        return r['id']
    full.sort(key=lambda r: key(r), reverse=True)
    lite = [r for r in lite if r['id'] in {x['id'] for x in full}]
    lite.sort(key=lambda r: key(r), reverse=True)

    meta = {
        'generatedAt': datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
        'generator': 'gen_curated_data.py',
        'source': source,
        'count': len(full),
        'note': '用户自己策展的配方。参数键为**中文**（与静态库的英文键不同），'
                '已由 lib/core/ptp/param_keys.dart 归一。',
    }

    def write(name, payload):
        p = os.path.join(OUT_DIR, name)
        with open(p, 'w', encoding='utf-8') as fh:
            json.dump(payload, fh, ensure_ascii=False, indent=1)
        raw = Path(p).read_bytes()
        print(f'  → {name}  {len(raw)/1024:.1f}KB  sha256={hashlib.sha256(raw).hexdigest()[:16]}')

    write('curated-recipes.json', {'meta': meta, 'recipes': full})
    write('curated-recipes-lite.json', {'meta': meta, 'recipes': lite})
    write('curated-image-sizes.json', {
        'meta': {'generatedAt': meta['generatedAt'], 'count': len(sizes),
                 'note': '收录封面尺寸。与静态库同样只出尺寸不出二进制。'},
        'sizes': sizes,
    })

    print(f'\n✅ 收录 {len(full)} 条；封面尺寸 {len(sizes)} 条')
    if missing_cover:
        print(f'⚠️  {len(missing_cover)} 条本地无封面素材（尺寸表里会缺）：')
        for m in missing_cover:
            print(f'     {m}')


if __name__ == '__main__':
    main()
