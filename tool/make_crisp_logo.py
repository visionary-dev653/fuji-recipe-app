#!/usr/bin/env python3
"""
把 FUJIFILM 商标素材「按 alpha 形状填充纯色」的转换脚本。

为什么需要它
────────────
源素材（来自小程序仓库 `miniprogram/assets/brand/fujifilm-logo.png`）存在一个
**绘制无关的固有缺陷**：

  · **alpha 通道是纯二值的、形状完全正确**（实测中间值占比 0.0%）；
  · 但 **RGB 填充是一团模糊的灰晕**（实测不透明区有 40.1% 是中间灰），
    像是一张带辉光/被放大过的位图被塞进了清晰的形状里。

合成到白纸上时，灰色辉光让整个字标看起来糊成一团。放大到实际绘制尺寸后，
**任何降采样质量都救不了它** —— 因为问题在素材里，不在渲染里
（详见 docs/Type-C-PTP-验证记录.md 附注与本次排查记录）。

本脚本做什么
────────────
1. **alpha 一像素不动** —— 商标的"形状"就是这个 alpha，必须原样保留；
2. 把 RGB 统一填成近黑 `#0A0A0A`；
3. 单独保留原素材中的**红色元素**（"J" 上半部，实测 4001 px），
   取其核心中位色，避免被一并抹掉。

结果：中间灰占比 40.1% → 1.7%，字标恢复到应有的锐利度。

⚠️ 这是**去伪影**，不是改标：不改字形、不改比例、不改配色构成。
   如对商标呈现有异议，直接回退到 `tool/brand-source/` 里的原图即可。

用法
────
    python3 tool/make_crisp_logo.py

需要 Pillow。输出覆盖 `assets/brand/fujifilm-logo.png`。
"""

import os
import sys

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, 'tool', 'brand-source', 'fujifilm-logo-original.png')
DST = os.path.join(ROOT, 'assets', 'brand', 'fujifilm-logo.png')

# 填充色：贴近原素材的核心黑（原图最常见色为 6,6,6，取略亮一点更稳）
FILL = (10, 10, 10)


def main() -> int:
    if not os.path.exists(SRC):
        print(f'找不到原图：{SRC}', file=sys.stderr)
        return 1

    src = Image.open(SRC).convert('RGBA')
    a = np.asarray(src).astype(int)
    alpha = a[:, :, 3]
    rgb = a[:, :, :3]

    opaque = alpha > 200

    # 红色元素：与绿/蓝都拉开明显差距的像素
    red = opaque & (rgb[:, :, 0] > rgb[:, :, 1] + 60) & (rgb[:, :, 0] > rgb[:, :, 2] + 60)
    if red.sum():
        core = np.median(rgb[red], axis=0).astype(int)
        print(f'检出红色元素 {int(red.sum())} px，核心中位色 {tuple(core)}')
    else:
        core = np.array([200, 16, 46])
        print('未检出红色元素，使用默认红')

    out = np.zeros_like(a)
    out[:, :, 3] = alpha              # ★ 形状原样保留
    out[:, :, :3] = FILL              # 填充统一近黑
    if red.sum():
        out[red] = [int(core[0]), int(core[1]), int(core[2]), 255]

    before = 100.0 * (((rgb[:, :, 0] > 80) & (rgb[:, :, 0] < 200))[opaque]).mean()
    new_rgb = out[:, :, :3]
    after = 100.0 * (((new_rgb.max(axis=2) > 80) & (new_rgb.max(axis=2) < 200))[opaque]).mean()

    os.makedirs(os.path.dirname(DST), exist_ok=True)
    Image.fromarray(out.astype('uint8'), 'RGBA').save(DST, optimize=True)

    print(f'✅ 已写出 {DST}')
    print(f'   不透明区中间灰占比：{before:.1f}% → {after:.1f}%')
    print(f'   alpha 未改动：{np.array_equal(alpha, np.asarray(Image.open(DST).convert("RGBA"))[:, :, 3])}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
