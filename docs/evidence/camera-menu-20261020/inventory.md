# 相机菜单全库本地审计

源资产只读。菜单与 PTP 候选调用正式运行时；未连接设备，未验证实际相机写入。
`remainingUnmapped` 含拍摄建议等不属于预设写入的字段，不能直接视为程序缺陷。

```json
{
  "recipeCount": 387,
  "sourceCounts": {
    "assets/data/recipes.json": 360,
    "assets/data/curated-recipes.json": 27
  },
  "grain": {
    "sourcePresent": 344,
    "sourceMissing": 43,
    "sizeDefaultedSmall": 111,
    "explicitSizePreserved": 208,
    "offUnchanged": 24,
    "ambiguousUnchanged": 1,
    "multipleSourceFields": 0
  },
  "sizeDefaultedBySource": {
    "assets/data/recipes.json": 110,
    "assets/data/curated-recipes.json": 1
  },
  "sizeDefaultedWireHexCounts": {
    "0200": 61,
    "0300": 50
  },
  "explicitSizeWithoutWriteTargetCount": 0,
  "ambiguousGrainRawValues": {
    "弱/关": 1
  },
  "drPriorityOriginallyMisfiledFieldCount": 7,
  "remainingUnmappedRecipeCount": 378,
  "remainingUnmappedFieldCount": 835,
  "remainingUnmappedByLabel": {
    "Film Simulation": 25,
    "ISO": 351,
    "Exposure Compensation": 341,
    "Flash": 2,
    "Highlight": 4,
    "Dynamic Range": 36,
    "White Balance": 7,
    "Shadow": 2,
    "Toning": 15,
    "Image Quality": 2,
    "Color Chrome Effect": 16,
    "Aspect Ratio": 1,
    "D Range Priority": 9,
    "Monochromatic Color": 1,
    "Color Chrome Effect Blue": 8,
    "Clarity": 1,
    "Smooth Skin Effect": 9,
    "Color": 2,
    "Lens": 1,
    "Grain Effect": 1,
    "High ISO NR": 1
  }
}
```

全部原参数、菜单参数、D195 候选及剩余未映射原因见同目录 inventory.json。

| 配方 ID / 中文标题 | 颗粒原文 | 规范菜单 | 补小 | D195 候选 | 未映射字段数 |
|---|---|---|---|---|---:|
| my-fujifilm-x100f-acros-film-simulation-recipe / X100F · ACROS 黑白 | Off | 粗糙度：关 | 否 | 0100 | 3 |
| my-fujifilm-x100f-classic-chrome-film-simulation-recipe / X100F · 经典 Chrome | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| my-fujifilm-x100f-velvia-film-simulation-recipe / X100F · Velvia | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| my-fujifilm-x100f-astia-film-simulation-recipe / X100F · Astia | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| my-fujifilm-x100f-vintage-kodachrome-film-simulation-recipe / X100F · 复古柯达克罗姆 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 2 |
| my-fujifilm-x100f-acros-push-process-film-simulation-recipe / X100F · ACROS 强化冲印 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 3 |
| my-fujifilm-x100f-pro-neg-hi-film-simulation-recipe-portraits / X100F · PRO Neg. Hi | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 3 |
| my-fujifilm-x100f-fujicolor-superia-800-film-simulation-recipe-pro-neg-std / X100F · 富士 Superia 800 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 2 |
| my-fujifilm-x100f-eterna-film-simulation-recipe / X100F · Eterna | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| my-fujifilm-x100f-cinestill-800t-film-simulation-recipe / X100F · CineStill 800T | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 3 |
| my-fujifilm-x-pro2-dramatic-classic-chrome-film-simulation-recipe / X-Pro2 · Dramatic 经典 Chrome | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 3 |
| my-fujifilm-x100f-kodak-portra-400-film-simulation-recipe / X100F · 柯达 Portra 400 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 3 |
| my-fujifilm-x100f-kodak-ektar-100-film-simulation-recipe / X100F · 柯达 Ektar 100 | Off | 粗糙度：关 | 否 | 0100 | 3 |
| my-fujifilm-x-pro2-vintage-agfacolor-film-simulation-recipe / X-Pro2 · 复古 Agfacolor | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 3 |
| my-fujifilm-x100f-agfa-scala-film-simulation-recipe / X100F · 爱克发 Scala | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 3 |
| my-fujifilm-x-pro2-kodachrome-ii-film-simulation-recipe / X-Pro2 · 柯达克罗姆 II | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| not-my-fujifilm-x-pro2-tri-x-push-process-film-simulation-recipe / X-Pro2 · Tri-X Push-Process | Off | 粗糙度：关 | 否 | 0100 | 3 |
| my-fujifilm-xf10-film-simulation-recipes / 富士 XF10 · 胶片模拟配方合集 | 未提供 | 未提供 | 否 | 不写入 | 2 |
| my-fujifilm-xf10-film-simulation-recipes--variant-2 / 富士 XF10 · 胶片模拟配方合集 · 方案 2 | 未提供 | 未提供 | 否 | 不写入 | 2 |
| my-fujifilm-xf10-film-simulation-recipes--variant-3 / 富士 XF10 · 胶片模拟配方合集 · 方案 3 | 未提供 | 未提供 | 否 | 不写入 | 4 |
| my-fujifilm-x100f-cross-process-film-simulation-recipe / X100F · 交叉冲印 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 2 |
| my-fujifilm-x-t20-aged-color-film-simulation-recipe / X-T20 · Aged 彩色 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 2 |
| my-fujifilm-x100f-ilford-hp5-plus-film-simulation-recipe / X100F · 伊尔福 HP5 Plus | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 3 |
| my-fujifilm-x-t20-kodak-ektachrome-100sw-film-simulation-recipe / X-T20 · 柯达 Ektachrome 100SW | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| my-fujifilm-x-t20-fujicolor-pro-400h-film-simulation-recipe / X-T20 · 富士 Pro 400H | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| fujifilm-provia-film-simulation-settings-or-my-agfa-optima-200-recipe / 富士 Provia Film Simulation Settings | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| my-fujifilm-x-t30-eterna-film-simulation-recipe / X-T30 · Eterna | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 1 |
| my-x-t30-eterna-recipe-for-x-trans-iii / X-T30 · Eterna | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 1 |
| my-fujifilm-x-t30-acros-film-simulation-recipe-agfa-apx-400 / X-T30 · ACROS 黑白 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 4 |
| my-fujifilm-x-t30-velvia-film-simulation-recipe / X-T30 · Velvia | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 3 |
| my-fujifilm-x-t30-ilford-hp5-plus-400-push-process-film-simulation-recipe / X-T30 · 伊尔福 HP5 Plus 400 Push-Process | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 5 |
| my-fujifilm-x-t30-expired-eterna-film-simulation-recipe / X-T30 · 过期 Eterna | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 1 |
| my-fujifilm-x-t30-expired-eterna-film-simulation-recipe--variant-2 / X-T30 · 过期 Eterna · 方案 2 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 1 |
| my-fujifilm-x-t30-fujicolor-100-industrial-film-simulation-recipe / X-T30 · 富士 100 工业风 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| my-fujifilm-x-t30-faded-color-film-simulation-recipe / X-T30 · 褪色彩色 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 3 |
| my-fujifilm-x-t30-faded-monochrome-film-simulation-recipe / X-T30 · 褪色黑白 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 4 |
| my-fujifilm-x-t30-redscale-film-simulation-recipe / X-T30 · 红移胶片 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 2 |
| my-fujifilm-x-t30-kodacolor-film-simulation-recipe / X-T30 · Kodacolor | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 2 |
| my-fujifilm-x-t30-kodachrome-64-film-simulation-recipe / X-T30 · 柯达克罗姆 64 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| my-fujifilm-x-t30-eterna-low-contrast-film-simulation-recipe / X-T30 · Eterna 低反差 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 2 |
| not-my-fujifilm-x-t30-warm-contrast-film-simulation-recipe / X-T30 · 暖调 反差 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 2 |
| not-my-fujifilm-x-urban-vintage-chrome-film-simulation-recipe / X Urban 复古 Chrome | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| my-fujifilm-x-t30-kodak-elite-chrome-200-color-fade-film-simulation-recipe / X-T30 · 柯达 Elite Chrome 200 Color Fade | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 3 |
| my-fujifilm-x-t30-color-negative-film-simulation-recipe / X-T30 · 彩色 负片 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| my-fujifilm-x-t30-lomography-color-100-film-simulation-setting / X-T30 · Lomo 彩色 100 Setting | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| my-fujifilm-x-t30-provia-film-simulation-recipe-fujichrome-sensia-100 / X-T30 · Provia | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| my-fujifilm-classic-negative-film-simulation-recipe-for-x-trans-iii / 经典负片 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 3 |
| first-fujifilm-x-t1-film-simulation-recipes / 富士 X-T1 首批胶片模拟配方 | 未提供 | 未提供 | 否 | 不写入 | 1 |
| first-fujifilm-x-t1-film-simulation-recipes--variant-2 / 富士 X-T1 首批胶片模拟配方 · 方案 2 | 未提供 | 未提供 | 否 | 不写入 | 1 |
| first-fujifilm-x-t1-film-simulation-recipes--variant-3 / 富士 X-T1 首批胶片模拟配方 · 方案 3 | 未提供 | 未提供 | 否 | 不写入 | 2 |
| my-fujifilm-x-t1-x-trans-ii-kodachrome-64-film-simulation-recipe / X-Trans II · X-T1 · 柯达克罗姆 64 | 未提供 | 未提供 | 否 | 不写入 | 1 |
| my-fujifilm-x-t1-x-trans-ii-kodacolor-film-simulation-recipe / X-Trans II · X-T1 · Kodacolor | 未提供 | 未提供 | 否 | 不写入 | 1 |
| my-fujifilm-x-t30-dramatic-monochrome-film-simulation-recipe / X-T30 · 戏剧化黑白 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 4 |
| fujifilm-x-t1-x-trans-ii-kodachrome-ii-film-simulation-recipe / X-Trans II · X-T1 · 柯达克罗姆 II | 未提供 | 未提供 | 否 | 不写入 | 1 |
| fujifilm-x-t1-x-trans-ii-ektachrome-100sw-film-simulation-recipe / X-Trans II · X-T1 · Ektachrome 100SW | 未提供 | 未提供 | 否 | 不写入 | 1 |
| my-fujifilm-bleach-bypass-film-simulation-recipe / X-T30 · 漂白冲印 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 2 |
| my-fujifilm-bleach-bypass-film-simulation-recipe--variant-2 / X-T30 · 漂白冲印 · 方案 2 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 3 |
| my-fujifilm-x-t30-split-toned-bw-film-simulation-recipe / X-T30 · Split-Toned B W | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 3 |
| my-fujifilm-x-t30-split-toned-bw-film-simulation-recipe--variant-2 / X-T30 · Split-Toned B W · 方案 2 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| my-fujifilm-x-t30-vintage-color-fade-film-simulation-recipe / X-T30 · 复古 彩色 Fade | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| my-fujifilm-x-t30-vintage-color-fade-film-simulation-recipe--variant-2 / X-T30 · 复古 彩色 Fade · 方案 2 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 3 |
| my-fujifilm-x-t30-fujicolor-pro-400h-overexposed-film-simulation-recipe / X-T30 · 富士 Pro 400H 过曝 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| my-fujifilm-x-t30-analog-color-film-simulation-recipe / X-T30 · 仿胶片 彩色 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 2 |
| fujifilm-x-t1-x-trans-ii-faded-monochrome-film-simulation-recipe / X-Trans II · X-T1 · 褪色黑白 | 未提供 | 未提供 | 否 | 不写入 | 1 |
| my-fujifilm-x-t30-monochrome-kodachrome-film-simulation-recipe / X-T30 · 黑白 Kodachrome | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 3 |
| my-fujifilm-x-t30-classic-slide-film-simulation-recipe / X-T30 · 经典反转片 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| fujifilm-x-t1-agfa-optima-provia-film-simulation-recipe / X-T1 · 爱克发 Optima Provia | 未提供 | 未提供 | 否 | 不写入 | 1 |
| my-fujifilm-x-t30-jeff-davenport-night-recipe / X-T30 · Jeff Davenport 夜 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 0 |
| my-fujifilm-x-t30-cross-process-film-simulation-recipe / X-T30 · 交叉冲印 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| not-my-fujifilm-x-t1-x-trans-ii-kodak-portra-160-film-simulation-recipe / X-Trans II · X-T1 · 柯达 Portra 160 | 未提供 | 未提供 | 否 | 不写入 | 2 |
| my-fujifilm-x-t30-kodak-portra-160-film-simulation-recipe / X-T30 · 柯达 Portra 160 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 3 |
| my-fujifilm-x-t30-polaroid-film-simulation-recipe / X-T30 · 宝丽来 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 2 |
| my-fujifilm-x-t30-cyanotype-film-simulation-recipe / X-T30 · 蓝晒工艺 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 3 |
| my-fujifilm-x-t30-polaroid-ii-film-simulation-recipe / X-T30 · 宝丽来 II | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 2 |
| my-fujifilm-x-t30-kodak-gold-200-film-simulation-recipe / X-T30 · 柯达 Gold 200 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 3 |
| not-my-fujifilm-x-t30-ilford-delta-push-process-film-simulation-recipe / X-T30 · 伊尔福 Delta Push-Process | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 3 |
| my-fujifilm-x-t30-kodacolor-ii-126-film-simulation-recipe / X-T30 · Kodacolor II 126 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 4 |
| my-fujifilm-x-t30-kodak-portra-400-film-simulation-recipe / X-T30 · 柯达 Portra 400 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 3 |
| my-fujifilm-x-t30-kodak-vision3-250d-film-simulation-recipe / X-T30 · 柯达 Vision3 250D | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 2 |
| my-fujifilm-x100v-kodachrome-64-film-simulation-recipe / X100V · 柯达克罗姆 64 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| not-my-fujifilm-x100v-classic-negative-film-simulation-recipe / X100V · 经典负片 | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 2 |
| my-fujifilm-x100v-cine-teal-film-simulation-recipe / X100V · Cine Teal | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 2 |
| fujifilm-x100v-film-simulation-recipe-fujicolor-superia-100 / X100V · 富士 Superia 100 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 3 |
| fujifilm-x100v-film-simulation-kodak-portra-400 / X100V · 柯达 Portra 400 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 3 |
| fujifilm-x-t1-x-trans-ii-film-simulation-recipe-eterna / X-Trans II · X-T1 · Eterna | 未提供 | 未提供 | 否 | 不写入 | 2 |
| fujifilm-x100v-film-simulation-recipe-kodak-tri-x-400 / X100V · 柯达 Tri-X 400 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 3 |
| fujifilm-x100v-film-simulation-recipe-fujicolor-reala-100 / X100V · 富士 Reala 100 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x-t20-x-trans-iii-film-simulation-recipe-cine-teal / X-Trans III · X-T20 · Cine Teal | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| fujifilm-x100v-film-simulation-recipe-fujicolor-superia-1600 / X100V · 富士 Superia 1600 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 1 |
| sepia-the-forgotten-film-simulation / 被遗忘的 Sepia | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 1 |
| fujifilm-x100v-film-simulation-recipe-bleach-bypass / X100V · 漂白冲印 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-x100v-film-simulation-recipe-the-rockwell-velvia / X100V · 罗克韦尔（Velvia） | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-xq1-x-trans-ii-film-simulation-recipe-cross-process / X-Trans II · XQ1 · 交叉冲印 | 未提供 | 未提供 | 否 | 不写入 | 2 |
| fujifilm-xq1-x-trans-ii-film-simulation-recipe-lomography-color-100 / X-Trans II · XQ1 · Lomo 彩色 100 | 未提供 | 未提供 | 否 | 不写入 | 2 |
| fujifilm-x100v-film-simulation-recipe-fujicolor-superia-800 / X100V · 富士 Superia 800 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-xq1-x-trans-ii-film-simulation-recipe-kodachrome-without-classic-chrome / X-Trans II · XQ1 · 无铬柯达克罗姆 | 未提供 | 未提供 | 否 | 不写入 | 2 |
| fujifilm-x100v-film-simulation-recipe-kodak-ultramax-400 / X100V · 柯达 Ultramax 400 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 3 |
| fujifilm-x100v-film-simulation-recipe-kodak-ektar-100 / X100V · 柯达 Ektar 100 | Off | 粗糙度：关 | 否 | 0100 | 3 |
| fujifilm-x-trans-ii-film-simulation-recipe-astia / X-Trans II · Astia | 未提供 | 未提供 | 否 | 不写入 | 2 |
| fujifilm-x-t20-x-trans-iii-x-t30-film-simulation-recipe-kodak-ultramax / X-Trans III · X-T30 / X-T20 · 柯达 Ultramax | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 3 |
| fujifilm-x100v-film-simulation-recipe-verano-tostado / X100V · 西班牙暖夏 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 1 |
| fujifilm-x100v-film-simulation-recipe-kodak-t-max-400 / X100V · 柯达 T-Max 400 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 4 |
| fujifilm-x-t200-bayer-film-simulation-recipe-golden-negative / Bayer · X-T200 · 金色负片 | 未提供 | 未提供 | 否 | 不写入 | 3 |
| fujifilm-noir / 黑色调 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 2 |
| fujifilm-x100v-film-simulation-recipe-preet / X100V · 明媚夏日 | Off | 粗糙度：关 | 否 | 0100 | 2 |
| fujifilm-x100v-film-simulation-recipe-kodachrome-1 / X100V · Kodachrome 1 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-x-t200-bayer-film-simulation-recipe-analog-cool / Bayer · X-T200 · 仿胶片·冷调 | 未提供 | 未提供 | 否 | 不写入 | 2 |
| fujifilm-x100v-film-simulation-recipe-agfa-vista-100 / X100V · 爱克发 Vista 100 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-x100v-film-simulation-recipe-nature-neon / X100V · 幽蓝霓虹 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x100v-film-simulation-recipe-bw-superia / X100V · 黑白 Superia | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 4 |
| fujifilm-x100v-film-simulation-recipe-cinestill-800t / X100V · CineStill 800T | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-x-t1-x-trans-ii-film-simulation-recipe-porto-200 / X-Trans II · X-T1 · Porto 200 | 未提供 | 未提供 | 否 | 不写入 | 2 |
| fujifilm-x100v-film-simulation-recipe-kodak-portra-800 / X100V · 柯达 Portra 800 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-x100v-film-simulation-recipe-superia-xtra-400 / X100V · Superia Xtra 400 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-x100v-film-simulation-recipe-superia-premium-400 / X100V · Superia Premium 400 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-x100v-film-simulation-recipe-kodak-portra-400-v2 / X100V · 柯达 Portra 400 v2 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-x100v-film-simulation-recipe-color-negative-400 / X100V · 彩色 负片 400 | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 2 |
| fujifilm-x100v-film-simulation-recipe-classic-monochrome / X100V · 经典黑白 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 4 |
| fujifilm-gfx-50s-film-simulation-recipe-classic-negative-industrial / GFX-50S · 经典负片·工业风 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| fujifilm-x100v-film-simulation-recipe-ilford-ortho-plus-80 / X100V · 伊尔福 Ortho Plus 80 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 3 |
| fujifilm-gfx-50s-film-simulation-recipe-ektachrome / GFX-50S · Ektachrome | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| snow-fun-with-fujifilm-x-t4-fujinon-90mm-new-film-simulation-recipe-amandas-classic-negative / X-T4 · 阿曼达的经典负片 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| new-nostalgic-negative-film-simulation-x-trans-iv-nostalgic-negative-recipe / X-Trans IV · New Nostalgic 负片 + Nostalgic 负片 ! | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 2 |
| fujifilm-x-t30-x-trans-iv-film-simulation-recipe-velvia-v2 / X-Trans IV · X-T30 · Velvia v2 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| fujifilm-x-t1-x-trans-ii-film-simulation-recipe-jons-classic-chrome / X-Trans II · X-T1 · 乔恩的 Classic Chrome | 未提供 | 未提供 | 否 | 不写入 | 2 |
| fujifilm-x100v-film-simulation-recipe-faded-negative / X100V · 褪色负片 | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-creamy-color / X-Trans IV · 奶油质感·彩色 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-gfx-50s-film-simulation-recipe-provia-400 / GFX-50S · Provia 400 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 2 |
| two-fujifilm-x-trans-iv-film-simulation-recipes-kodachrome-ii / X-Trans IV 两连发配方 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| two-fujifilm-x-trans-iv-film-simulation-recipes-kodachrome-ii--variant-2 / X-Trans IV 两连发配方 · Kodachrome II v2 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-lomochrome-metropolis / X-Trans IV · LomoChrome 都市 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-x-trans-ii-film-simulation-recipe-portra-v2 / X-Trans II · Portra v2 | 未提供 | 未提供 | 否 | 不写入 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-vintage-vibes / X-Trans IV · 复古氛围 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-x-e4-film-simulation-recipe-ektachrome-320t / X-E4 · Ektachrome 320T | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-eterna-v2 / X-Trans IV · Eterna v2 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 3 |
| fujifilm-x-trans-iii-x-t30-x-t3-film-simulation-recipe-chrome-bypass / X-Trans III · X-T30 / X-T3 · Chrome 漂白 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 3 |
| fujifilm-x100v-x-trans-iv-film-simulation-recipe-xpro-62 / X-Trans IV · X100V · Xpro ’62 冲印 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-x100v-x-trans-iv-film-simulation-recipe-fujicolor-negative / X-Trans IV · X100V · Fujicolor 负片 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-fujicolor-c200 / X-Trans IV · 富士 C200 | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 3 |
| fujifilm-x100v-x-trans-iv-film-simulation-recipe-fujicolor-pro-400h / X-Trans IV · X100V · 富士 Pro 400H | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-kodak-portra-800-v2 / X-Trans IV · 柯达 Portra 800 v2 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-x-e4-x-trans-iv-film-simulation-recipe-grizzly-ride / X-Trans IV · X-E4 · 山间骑乘手 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| a-different-approach-7-new-fujicolor-pro-160ns-film-simulation-recipes-yes-7 / 富士 Pro 160NS 新配方（7 篇） | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| a-different-approach-7-new-fujicolor-pro-160ns-film-simulation-recipes-yes-7--variant-2 / 富士 Pro 160NS 新配方（7 篇） · Fujicolor Pro 160NS Pulled -1 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| a-different-approach-7-new-fujicolor-pro-160ns-film-simulation-recipes-yes-7--variant-3 / 富士 Pro 160NS 新配方（7 篇） · Fujicolor Pro 160NS Pulled -2 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| a-different-approach-7-new-fujicolor-pro-160ns-film-simulation-recipes-yes-7--variant-4 / 富士 Pro 160NS 新配方（7 篇） · Fujicolor Pro 160NS Pushed +1 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| a-different-approach-7-new-fujicolor-pro-160ns-film-simulation-recipes-yes-7--variant-5 / 富士 Pro 160NS 新配方（7 篇） · Fujicolor Pro 160NS Pushed +2 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| a-different-approach-7-new-fujicolor-pro-160ns-film-simulation-recipes-yes-7--variant-6 / 富士 Pro 160NS 新配方（7 篇） · Fujicolor Pro 160NS Pushed +3 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| a-different-approach-7-new-fujicolor-pro-160ns-film-simulation-recipes-yes-7--variant-7 / 富士 Pro 160NS 新配方（7 篇） · Fujicolor Pro 160NS Pushed +4 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| 7-new-fujicolor-pro-400h-film-simulation-recipes / 富士 Pro 400H 新配方（7 篇） | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| 7-new-fujicolor-pro-400h-film-simulation-recipes--variant-2 / 富士 Pro 400H 新配方（7 篇） · Fujicolor Pro 400H Pulled -1 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| 7-new-fujicolor-pro-400h-film-simulation-recipes--variant-3 / 富士 Pro 400H 新配方（7 篇） · Fujicolor Pro 400H Pulled -2 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| 7-new-fujicolor-pro-400h-film-simulation-recipes--variant-4 / 富士 Pro 400H 新配方（7 篇） · Fujicolor Pro 400H Pushed +1 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| 7-new-fujicolor-pro-400h-film-simulation-recipes--variant-5 / 富士 Pro 400H 新配方（7 篇） · Fujicolor Pro 400H Pushed +2 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| 7-new-fujicolor-pro-400h-film-simulation-recipes--variant-6 / 富士 Pro 400H 新配方（7 篇） · Fujicolor Pro 400H Pushed +3 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| 7-new-fujicolor-pro-400h-film-simulation-recipes--variant-7 / 富士 Pro 400H 新配方（7 篇） · Fujicolor Pro 400H Pushed +4 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| fujifilm-x-trans-iv-x-pro3-x100v-x-t4-x-s10-x-e4-film-simulation-recipe-fujicolor-nps-160-pulled / X-Trans IV · X100V / X-T4 等多机型 · 富士 NPS 160 减冲 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x-e4-x-trans-iv-film-simulation-recipe-positive-film / X-Trans IV · X-E4 · 正片 | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 2 |
| fujifilm-x-trans-ii-film-simulation-recipe-kodak-platinum-200 / X-Trans II · 柯达 Platinum 200 | 未提供 | 未提供 | 否 | 不写入 | 3 |
| fujifilm-x-trans-ii-film-simulation-recipe-yosemite-velvia / X-Trans II · 优胜美地 Velvia | 未提供 | 未提供 | 否 | 不写入 | 2 |
| two-fujifilm-x-trans-iv-film-simulation-recipes-expired-slide-expired-slide-v2 / X-Trans IV 两连发配方 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| two-fujifilm-x-trans-iv-film-simulation-recipes-expired-slide-expired-slide-v2--variant-2 / X-Trans IV 两连发配方 · 方案 2 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-kodak-portra-400-warm / X-Trans IV · 柯达 Portra 400 暖调 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-fujicolor-super-hg-part-1-of-3 / X-Trans IV · 富士 Super HG | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-fujicolor-super-hg-v2-part-2-of-3 / X-Trans IV · 富士 Super HG v2 | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-super-hg-astia-part-3-of-3 / X-Trans IV · Super HG Astia (Part 3 of 3) | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-agfachrome-rs-100 / X-Trans IV · AgfaChrome RS 100 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-x-t3-x-t30-film-simulation-recipe-kodak-portra-400-v2 / X-T30 / X-T3 · 柯达 Portra 400 v2 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 3 |
| fujifilm-x100v-x-trans-iii-x-trans-iv-film-simulation-recipe-monochrome-negative / X-Trans III · X100V · 黑白负片 | Strong, Small ( Strong for those cameras without Grain Size) | 粗糙度：强；尺寸：小 | 否 | 0300 | 3 |
| fujifilm-x-e4-x-trans-iv-film-simulation-recipe-scanned-superia / X-Trans IV · X-E4 · 扫描 Superia | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 3 |
| fujifilm-x-e4-x-trans-iv-film-simulation-recipe-portra-style / X-Trans IV · X-E4 · Portra-Style | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 3 |
| fujifilm-x-t1-x-trans-ii-film-simulation-recipe-cinestill-800t / X-Trans II · X-T1 · CineStill 800T | 未提供 | 未提供 | 否 | 不写入 | 2 |
| fujifilm-x100v-x-trans-iv-film-simulation-recipe-pulled-fujicolor-superia / X-Trans IV · X100V · Pulled Fujicolor Superia | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 3 |
| fujifilm-x-e4-x-trans-iv-film-simulation-recipe-silver-summer / X-Trans IV · X-E4 · 银色之夏 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-x-e4-x-trans-iv-film-simulation-recipe-muted-color / X-Trans IV · X-E4 · 低饱和彩色 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x-t30-film-simulation-recipe-eterna-v3 / X-T30 · Eterna v3 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-elite-chrome-200 / X-Trans IV · Elite Chrome 200 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-x-t1-x-trans-ii-film-simulation-recipe-kodacolor-200 / X-Trans II · X-T1 · Kodacolor 200 | 未提供 | 未提供 | 否 | 不写入 | 2 |
| fujifilm-x-e4-x-trans-iv-film-simulation-recipe-ferrania-solaris-fg-400 / X-Trans IV · X-E4 · 费拉拉 Solaris FG 400 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-x-trans-iii-x-t30-x-t3-film-simulation-recipe-eterna-bleach-bypass / X-Trans III · X-T30 / X-T3 · Eterna 漂白冲印 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 3 |
| fujifilm-x-trans-iii-x-t3-x-t30-film-simulation-recipe-porto-200 / X-Trans III · X-T30 / X-T3 · Porto 200 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 3 |
| fujifilm-x-trans-iv-film-simulation-recipe-retro-gold / X-Trans IV · 复古金 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-retro-gold-low-contrast / X-Trans IV · 复古金·低反差 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x-e4-film-simulation-recipe-kodachrome-25 / X-E4 · 柯达克罗姆 25 | Off | 粗糙度：关 | 否 | 0100 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-vintage-negative / X-Trans IV · 复古负片 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-x-h1-x-trans-iii-film-simulation-recipe-fujicolor-npl-160-tungsten / X-Trans III · X-H1 · Fujicolor NPL 160 Tungsten | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| fujifilm-x-h1-x-trans-iii-film-simulation-recipe-ilford-xp2-super-400 / X-Trans III · X-H1 · 伊尔福 XP2 Super 400 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 2 |
| fujifilm-x-t1-x-trans-ii-film-simulation-recipe-winter-slide / X-Trans II · X-T1 · 冬日反转 | 未提供 | 未提供 | 否 | 不写入 | 2 |
| fujifilm-x-e4-x-trans-iv-film-simulation-recipe-kodak-high-definition-plus-200 / X-Trans IV · X-E4 · 柯达 High Definition Plus 200 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-fujicolor-nph / X-Trans IV · 富士 NPH | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 2 |
| fujifilm-x100v-film-simulation-recipe-ilford-pan-f-plus-50 / X100V · 伊尔福 Pan F Plus 50 | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 2 |
| fujifilm-x-h1-x-trans-iii-x-t3-x-t30-film-simulation-recipe-analog-monochrome / X-Trans III · X-T30 / X-T3 / X-H1 · 仿胶片黑白 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| fujifilm-x-e4-film-simulation-recipe-old-kodak / X-E4 · 老柯达 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-x-h1-film-simulation-recipe-kodak-gt-800-5 / X-H1 · 柯达 GT 800-5 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-kodak-gold-v2 / X-Trans IV · 柯达 Gold v2 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-x-t3-x-t30-x-h1-film-simulation-recipe-negative-print / X-T30 / X-T3 / X-H1 · 负片冲印 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 3 |
| fujifilm-x-t1-x-trans-ii-film-simulation-recipe-scanned-negative / X-Trans II · X-T1 · 扫描负片 | 未提供 | 未提供 | 否 | 不写入 | 2 |
| fujifilm-x100v-x-trans-iv-film-simulation-recipe-vintage-color / X-Trans IV · X100V · 复古彩色 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-x-pro3-x-trans-iv-film-simulation-recipe-vintage-color-v2 / X-Trans IV · X-Pro3 · 复古彩色 v2 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-x-pro3-x-trans-iv-film-simulation-recipe-agfa-ultra-100 / X-Trans IV · X-Pro3 · 爱克发 Ultra 100 | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 2 |
| fujifilm-x-pro3-x-trans-iv-film-simulation-recipe-standard-provia / X-Trans IV · X-Pro3 · Standard Provia | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x-h1-x-trans-iii-x-t3-x-30-film-simulation-recipe-improved-velvia / X-Trans III · X-T3 / X-H1 · 增强 Velvia | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| fujifilm-x-pro3-x-trans-iv-film-simulation-recipe-old-ektachrome / X-Trans IV · X-Pro3 · 过期 Ektachrome | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-serrs-500t / X-Trans IV · Serr’s 500T | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 3 |
| fujifilm-x-trans-iv-film-simulation-recipe-ilford-hp5-plus-400 / X-Trans IV · 伊尔福 HP5 Plus 400 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-kodak-brilliance / X-Trans IV · 柯达 Brillance | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-nostalgia-color / X-Trans IV · Nostalgia 彩色 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-moody-monochrome / X-Trans IV · 忧郁黑白 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 3 |
| fujifilm-x-trans-iii-x-t3-x-t30-film-simulation-recipe-kodacolor-vr / X-Trans III · X-T30 / X-T3 · Kodacolor VR | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-cinestill-50d / X-Trans IV · CineStill 50D | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x-e4-film-simulation-recipe-fujicolor-natura-1600 / X-E4 · 富士 Natura 1600 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-x-e4-x-trans-iv-film-simulation-recipe-vibrant-velvia / X-Trans IV · X-E4 · 活力 Velvia | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x-e4-x-trans-iv-film-simulation-recipe-pushed-cinestill-800t / X-Trans IV · X-E4 · 强化冲印 CineStill 800T | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-bright-kodak / X-Trans IV · 明亮柯达 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-reggies-portra / X-Trans IV · 雷吉的 Portra | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x100v-x-pro3-film-simulation-recipe-pushed-cinestill / X100V / X-Pro3 · 强化冲印 CineStill | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-x-trans-iv-film-simulation-recipe-low-key / X-Trans IV · 低调 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x-e4-x-trans-iv-film-simulation-recipe-nostalgic-print / X-Trans IV · X-E4 · 怀旧冲印 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-x-e4-x-trans-iv-film-simulation-recipe-santacolor / X-Trans IV · X-E4 · SantaColor | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x-t1-x-trans-ii-film-simulation-recipe-color-negative-film / X-Trans II · X-T1 · 彩色 负片 Film | 未提供 | 未提供 | 否 | 不写入 | 2 |
| fujifilm-x-e4-x-trans-iv-film-simulation-recipe-pure-negative / X-Trans IV · X-E4 · 纯净负片 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x-trans-iii-x-t3-x-t30-film-simulation-recipe-ektachrome-e100gx / X-Trans III · X-T30 / X-T3 · Ektachrome E100GX | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 3 |
| fujifilm-x-e4-x-trans-iv-film-simulation-recipe-arizona-analog / X-Trans IV · X-E4 · 亚利桑那仿胶片 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-x-e4-x-trans-iv-film-simulation-recipe-pacific-blues / X-Trans IV · X-E4 · 太平洋蓝 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-x-trans-iii-x-t3-x-t30-film-simulation-recipe-melancholy-blue / X-Trans III · X-T30 / X-T3 · 忧郁蓝 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 3 |
| fujifilm-x100v-x-trans-iv-film-simulation-recipe-fujicolor-analog / X-Trans IV · X100V · 富士彩色仿胶片 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x-e4-x-trans-iv-film-simulation-recipe-kodak-max-800 / X-Trans IV · X-E4 · 柯达 Max 800 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-x-trans-iii-x-t3-x-t30-film-simulation-recipe-vintage-kodacolor / X-Trans III · X-T30 / X-T3 · 复古 Kodacolor | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 3 |
| fujifilm-x-e4-x-trans-iv-film-simulation-recipe-gaf-500 / X-Trans IV · X-E4 · GAF 500 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-x70-x-trans-ii-film-simulation-recipe-kodak-color-negative / X-Trans II · X70 · 柯达彩负 | 未提供 | 未提供 | 否 | 不写入 | 2 |
| fujifilm-x70-x-trans-ii-film-simulation-recipe-monochrome-red / X-Trans II · X70 · 黑白·红滤 | 未提供 | 未提供 | 否 | 不写入 | 2 |
| fujifilm-x-e4-x-trans-iv-film-simulation-recipe-vintage-analog / X-Trans IV · X-E4 · 复古仿胶片 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-x70-x-trans-ii-film-simulation-recipe-fujichrome-slide / X-Trans II · X70 · 富士 Chrome 反转 | 未提供 | 未提供 | 否 | 不写入 | 2 |
| fujifilm-x-h1-x-trans-iii-x-t3-x-t30-film-simulation-recipe-everyday-astia / X-Trans III · X-T30 / X-T3 / X-H1 · 日常 Astia | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 3 |
| fujifilm-x-e4-x-trans-iv-film-simulation-recipe-september-summer / X-Trans IV · X-E4 · 九月夏末 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x-e4-film-simulation-recipe-analog-gold / X-E4 · 仿胶片 金色 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-x70-x-trans-ii-film-simulation-recipe-classic-kodak-chrome / X-Trans II · X70 · Classic 柯达 Chrome | 未提供 | 未提供 | 否 | 不写入 | 2 |
| fujifilm-x100v-x-trans-iv-film-simulation-recipe-fujichrome-provia-100f / X-Trans IV · X100V · 富士 Chrome 正片 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| four-fujifilm-x-trans-iv-film-simulation-recipes-kodaneg-vc-nc / X-Trans IV 四连发配方 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| four-fujifilm-x-trans-iv-film-simulation-recipes-kodaneg-vc-nc--variant-2 / X-Trans IV 四连发配方 · 方案 2 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| four-fujifilm-x-trans-iv-film-simulation-recipes-kodaneg-vc-nc--variant-3 / X-Trans IV 四连发配方 · 方案 3 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| four-fujifilm-x-trans-iv-film-simulation-recipes-kodaneg-vc-nc--variant-4 / X-Trans IV 四连发配方 · 方案 4 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x-t30-x-t3-film-simulation-recipe-cinematic-negative / X-T30 / X-T3 · 电影感负片 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| fujifilm-x-e4-x-trans-iv-film-simulation-recipe-chrome-slide / X-Trans IV · X-E4 · Chrome 反转 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x-t30-x-t3-x-trans-iii-film-simulation-recipe-classic-kodak / X-Trans III · X-T30 / X-T3 · 经典柯达 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 2 |
| nostalgia-negative-my-first-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · Nostalgia 负片 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| 1970s-summer-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 70年代之夏 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| kodachrome-64-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 柯达克罗姆 64 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x100v-x-trans-iv-film-simulation-recipe-fujicolor-100-gold / X-Trans IV · X100V · 富士 100 Gold | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| timeless-negative-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 永恒负片 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| pacific-blues-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 太平洋蓝 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-x-trans-iii-x-t3-x-t30-film-simulation-recipe-mystery-chrome / X-Trans III · X-T30 / X-T3 · 神秘 Chrome | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 3 |
| superia-xtra-400-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · Superia Xtra 400 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| kodak-vericolor-warm-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 柯达 Vericolor 暖调 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x100v-x-trans-iv-film-simulation-recipe-timeless-negative / X-Trans IV · X100V · 永恒负片 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| kodak-portra-400-v2-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 柯达 Portra 400 v2 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| kodak-negative-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 柯达负片 | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 2 |
| ilford-fp4-plus-125-fujifilm-x-t5-x-trans-v-x-trans-iv-film-simulation-recipe / X-Trans IV · 伊尔福 FP4 Plus 125 | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 3 |
| creating-your-own-film-simulation-recipe-for-a-unique-look-emulsion-86-a-fujifilm-x-t5-x-trans-v-film-simulation-recipe / 自制富士胶片模拟配方 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| vintage-bronze-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 复古铜调 | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 2 |
| cinestill-400d-v1-a-fujifilm-x-trans-iv-v-film-simulation-recipe / X-Trans IV · CineStill 400D v1 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| cinestill-400d-v2-a-fujifilm-x-trans-iv-v-film-simulation-recipe / X-Trans IV · CineStill 400D v2 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| kodak-ultramax-400-a-film-simulation-recipe-for-the-fujifilm-x-t5-x-trans-v / X-Trans V · 柯达 Ultramax 400 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 3 |
| kodachrome-25-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 柯达克罗姆 25 | Off | 粗糙度：关 | 否 | 0100 | 2 |
| fujifilm-x-e4-x-trans-iv-film-simulation-recipe-superia-summer / X-Trans IV · X-E4 · Superia 之夏 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujifilm-x-trans-ii-film-simulation-recipe-provia-negative / X-Trans II · Provia 负片 | 未提供 | 未提供 | 否 | 不写入 | 2 |
| using-ai-to-create-film-simulation-recipes-urban-dreams-x100v-x-trans-iv-film-simulation-recipe / 用 AI 创造胶片模拟配方 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| summer-of-1960-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 1960 之夏 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| thommys-ektachrome-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · Thommy 的 Ektachrome | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| getting-a-wes-anderson-look-from-your-fujifilm-camera-4-new-film-simulation-recipes / 韦斯·安德森风格怎么拍 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 3 |
| getting-a-wes-anderson-look-from-your-fujifilm-camera-4-new-film-simulation-recipes--variant-2 / 韦斯·安德森风格怎么拍 · 方案 2 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 3 |
| getting-a-wes-anderson-look-from-your-fujifilm-camera-4-new-film-simulation-recipes--variant-3 / 韦斯·安德森风格怎么拍 · 方案 3 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| getting-a-wes-anderson-look-from-your-fujifilm-camera-4-new-film-simulation-recipes--variant-4 / 韦斯·安德森风格怎么拍 · 方案 4 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| can-ai-make-a-fujifilm-recipe-kodak-ektachrome-e100vs-two-fujifilm-x-t5-x-trans-v-x-trans-iv-film-simulation-recipes / AI 能否生成富士配方 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| can-ai-make-a-fujifilm-recipe-kodak-ektachrome-e100vs-two-fujifilm-x-t5-x-trans-v-x-trans-iv-film-simulation-recipes--variant-2 / AI 能否生成富士配方 · 方案 2 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujicolor-pro-fujifilm-x-trans-iii-x-t3-x-t30-film-simulation-recipe / X-Trans III · X-T30 / X-T3 · Fujicolor Pro | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 3 |
| kodak-t-max-p3200-a-fujifilm-film-simulation-recipe-for-x-trans-iv-v / X-Trans IV · 柯达 T-Max P3200 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 3 |
| expired-velvia-fujifilm-x-trans-iv-x-pro3-x100v-x-t4-x-s10-x-e4-x-t30-ii-film-simulation-recipe / X-Trans IV · X100V / X-T30 II 等多机型 · 过期 Velvia | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujicolor-superia-100-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 富士 Superia 100 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 3 |
| fujicolor-super-hg-v2-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 富士 Super HG v2 | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 2 |
| pushed-cinestill-800t-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 强化冲印 CineStill 800T | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| 1976-kodak-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 1976 柯达 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| pro-film-fujifilm-x70-x-trans-ii-film-simulation-recipe / X-Trans II · X70 · 专业胶片 | 未提供 | 未提供 | 否 | 不写入 | 2 |
| magenta-negative-fujifilm-x-e4-x-trans-iv-film-simulation-recipe / X-Trans IV · X-E4 · Magenta 负片 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujicolor-reala-100-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 富士 Reala 100 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| reala-ace-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · Reala Ace | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| eterna-bleach-bypass-fujifilm-x-e4-x-trans-iv-film-simulation-recipe / X-Trans IV · X-E4 · Eterna 漂白冲印 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| kodak-portra-160-fujifilm-x100v-x-trans-iv-film-simulation-recipe / X-Trans IV · X100V · 柯达 Portra 160 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| kodak-gold-200-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 柯达 Gold 200 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| kodak-portra-160-v2-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 柯达 Portra 160 v2 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 3 |
| xpro-fujifilm-x-trans-iii-x-t3-x-t30-film-simulation-recipe / X-Trans III · X-T30 / X-T3 · Xpro 冲印 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 3 |
| kodak-vision3-250d-fujifilm-x-e4-x-trans-iv-film-simulation-recipe / X-Trans IV · X-E4 · 柯达 Vision3 250D | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fluorescent-night-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 荧光之夜 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| kodak-vision3-250d-v2-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 柯达 Vision3 250D v2 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| vintage-print-fujifilm-x-e4-x-trans-iv-film-simulation-recipe / X-Trans IV · X-E4 · 复古冲印 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| mccurry-kodachrome-a-fujifilm-x-trans-iv-film-simulation-recipe / X-Trans IV · 麦卡里的柯达克罗姆 | Weak, Small — Weak for X-T3/X-T30 | 粗糙度：弱；尺寸：小 | 否 | 0200 | 4 |
| expired-ecn-2-100t-fujifilm-x-trans-iv-x-trans-v-film-simulation-recipe / X-Trans IV · 过期 ECN-2 100T | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 3 |
| vintage-eterna-fujifilm-x-trans-v-x-trans-iv-x-h1-film-simulation-recipes / X-Trans IV · X-H1 · 复古 Eterna | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 3 |
| vintage-eterna-fujifilm-x-trans-v-x-trans-iv-x-h1-film-simulation-recipes--variant-2 / X-Trans IV · X-H1 · 复古 Eterna · Vintage Eterna for Fujifilm X-Trans IV | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| vintage-eterna-fujifilm-x-trans-v-x-trans-iv-x-h1-film-simulation-recipes--variant-3 / X-Trans IV · X-H1 · 复古 Eterna · Vintage Eterna for Fujifilm X-Trans V | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| kodak-portra-800-v3-fujifilm-x-t5-x-trans-v-x-e4-x-trans-iv-film-simulation-recipe / X-Trans IV · X-E4 · 柯达 Portra 800 v3 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 3 |
| agfa-ultra-100-v2-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 爱克发 Ultra 100 v2 | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 2 |
| fujicolor-superia-1600-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 富士 Superia 1600 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujicolor-natura-1600-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 富士 Natura 1600 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| kodak-royal-gold-400-fujifilm-x-trans-iv-x-trans-v-film-simulation-recipe / X-Trans IV · 柯达皇家金 400 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 3 |
| kentmere-pan-400-fujifilm-x100v-x-trans-iv-v-film-simulation-recipe / X-Trans IV · X100V · 肯特米尔 Pan 400 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 3 |
| pro-negative-160c-fujifilm-x100vi-film-simulation-recipe / X100VI · PRO 负片 160C | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| pro-negative-160c-film-simulation-recipe-for-fujifilm-x-trans-iv-x-trans-v / PRO 负片 160C | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujicolor-100-industrial-fujifilm-x100vi-x-trans-v-film-simulation-recipe / X-Trans V · X100VI · 富士 100 工业风 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| eterna-summer-fujifilm-x-trans-iv-x-trans-v-film-simulation-recipe / X-Trans IV · Eterna 夏日 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 3 |
| provia-slide-fujifilm-x-pro2-x-trans-iii-film-simulation-recipe / X-Trans III · X-Pro2 · Provia 反转 | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 2 |
| cinestill-800t-fujifilm-x-trans-v-film-simulation-recipe / X-Trans V · CineStill 800T | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| classic-color-fujifilm-x-t5-x-trans-v-and-x-e4-x-trans-iv-film-simulation-recipe / X-Trans IV · X-E4 · 经典彩色 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 3 |
| nostalgic-americana-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 美式怀旧 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| fujifilm-x-t50-film-dial-settings-14-new-film-simulation-recipes-yes-14 / X-T50 转盘设置与 14 款新配方 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 3 |
| california-summer-fujifilm-x100vi-x-trans-v-film-simulation-recipe / X-Trans V · X100VI · 加州夏日 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| vintage-cinema-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 复古电影感 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| appalachian-negative-fujifilm-x100vi-x-trans-v-film-simulation-recipe / X-Trans V · X100VI · 阿巴拉契亚负片 | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 2 |
| easy-reala-ace-fujifilm-x100vi-x-trans-v-film-simulation-recipe / X-Trans V · X100VI · 轻松 Reala Ace | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| 1960-chrome-fujifilm-x-t5-x-trans-v-x-e4-x-trans-iv-film-simulation-recipe / X-Trans IV · X-E4 · 1960 Chrome | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 3 |
| pushed-analog-fujifilm-x-t50-x-trans-v-film-simulation-recipe / X-Trans V · X-T50 · 强化冲印仿胶片 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujicolor-film-fujifilm-x100vi-x-trans-v-film-simulation-recipe / X-Trans V · X100VI · 富士彩色胶片 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| kodak-t-max-100-hard-tone-a-film-simulation-recipe-for-fujifilm-x-trans-iv-x-trans-v-cameras-part-1 / X-Trans IV · 柯达 T-Max 100 硬调 | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 2 |
| kodak-t-max-100-soft-tone-a-film-simulation-recipe-for-fujifilm-x-trans-iv-x-trans-v-cameras-part-2 / X-Trans IV · 柯达 T-Max 100 柔调 | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 2 |
| nostalgic-emulsion-fujifilm-x-trans-iii-plus-x-t3-x-t30-film-simulation-recipe / X-Trans III · X-T30 / X-T3 · 怀旧乳剂 | Strong | 粗糙度：强；尺寸：小（尺寸按小补全） | 是 | 0300 | 2 |
| fujifilm-negative-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 富士负片 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| texas-sun-fujifilm-x-trans-v-film-simulation-recipe / X-Trans V · 德克萨斯阳光 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| kodak-gold-max-400-expired-fujifilm-x-trans-v-film-simulation-recipe / X-Trans V · 柯达 Gold Max 400 过期 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| 1981-kodak-fujifilm-x100v-x-trans-iv-film-simulation-recipe / X-Trans IV · X100V · 1981 柯达 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| redscale-fujifilm-x-trans-iv-v-film-simulation-recipe / X-Trans IV · 红移胶片 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| universal-negative-14-fujifilm-x100vi-x-trans-v-film-simulation-recipes-yes-14 / 通用负片（X100VI 十四连发） | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 3 |
| kodacolor-vr-200-fujifilm-x-trans-v-film-simulation-recipe / X-Trans V · Kodacolor VR 200 | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 2 |
| kodak-portra-do-sol-fujifilm-x-trans-iv-film-simulation-recipe / X-Trans IV · 柯达 Portra 日光 | Off | 粗糙度：关 | 否 | 0100 | 2 |
| kodachrome-blue-fujifilm-x-e4-x-trans-iv-film-simulation-recipe / X-Trans IV · X-E4 · 柯达克罗姆蓝调 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| summer-sun-fujifilm-x-e5-x-trans-v-film-simulation-recipe / X-Trans V · X-E5 · 夏日阳光 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| kodak-vericolor-vps-fujifilm-x-e5-x-trans-v-film-simulation-recipe / X-Trans V · X-E5 · 柯达 Vericolor VPS | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| pro-neg-fujifilm-x-t3-x-t30-x-trans-iii-film-simulation-recipe / X-Trans III · X-T30 / X-T3 · PRO Neg | Weak | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 3 |
| classic-bw-film-simulation-recipe / 经典 B W | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| kodak-pro-400-fujifilm-x-trans-v-film-simulation-recipe / X-Trans V · 柯达 Pro 400 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| kodak-plus-x-125-fujifilm-x-trans-iv-x-trans-v-film-simulation-recipe / X-Trans IV · 柯达 Plus-X 125 | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 3 |
| vivid-velvia-fujifilm-x-e5-x-trans-v-film-simulation-recipe / X-Trans V · X-E5 · 鲜艳 Velvia | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| classic-amber-fujifilm-x-t5-x-trans-v-film-simulation-recipe / X-Trans V · 经典 Amber | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 2 |
| frgmt-bw-a-fujifilm-film-simulation-recipe-by-hiroshi-fujiwara / 藤原浩 FRGMT 黑白 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 4 |
| kodak-farbwelt-200-expired-a-fujifilm-film-simulation-recipe-for-x-trans-v-cameras / X-Trans V · 柯达 Farbwelt 200 过期 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| expired-kodak-vision2-250d-a-film-simulation-recipe-for-fujifilm-x-trans-iv-x-trans-v-cameras / X-Trans IV · 过期柯达 Vision2 250D | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 4 |
| bewaremyvelvia-a-fujifilm-film-simulation-recipe-for-x-trans-iv-v / X-Trans IV · 小心我的 Velvia | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| fujicolor-c200-v2-fujifilm-x100v-x-trans-iv-film-simulation-recipe / X-Trans IV · X100V · 富士 C200 v2 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| kodak-vericolor-iii-160-a-fujifilm-recipe-for-x-trans-v-cameras / X-Trans V · 柯达 Vericolor III 160 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 3 |
| agfa-scala-fujifilm-recipe-for-x-trans-v-cameras / X-Trans V · 爱克发 Scala | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 3 |
| reggies-superia-a-fujifilm-recipe-for-x-trans-iv-v-cameras / X-Trans IV · 雷吉的 Superia | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| 1971-kodak-a-fujifilm-recipe-for-x-trans-v-cameras / X-Trans V · 1971 柯达 | Weak, Large | 粗糙度：弱；尺寸：大 | 否 | 0400 | 2 |
| vivid-chrome-a-fujifilm-recipe-for-x-and-gfx-cameras / 鲜艳 Chrome | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| nostalgic-air-a-fujifilm-recipe-for-x-trans-v-cameras / X-Trans V · 怀旧空气 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 3 |
| kodak-emulsion-a-fujifilm-recipe-for-x-trans-iv-cameras / X-Trans IV · 柯达乳剂 | Strong, Large | 粗糙度：强；尺寸：大 | 否 | 0500 | 2 |
| summer-of-59-a-fujifilm-recipe-for-fifth-generation-cameras / 1959 之夏 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| copenhagen-negative-a-fujifilm-recipe-for-fifth-generation-cameras / 哥本哈根负片 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| fujifilm-recipe-provia-positive / Provia 正片 | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| classic-retro-a-fujifilm-recipe-for-fifth-generation-cameras / 经典 Retro | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| retro-slide-a-fujifilm-recipe-for-5th-gen-x-trans-v-cameras / X-Trans V · 复古反转片 | Weak, Small | 粗糙度：弱；尺寸：小 | 否 | 0200 | 2 |
| cinestill-800t-v2-a-fujifilm-recipes-for-x-trans-v-cameras / CineStill 800T 第二版（X-Trans V） | Strong, Small | 粗糙度：强；尺寸：小 | 否 | 0300 | 2 |
| cur-1791104129310-rg19c / CC直闪人像 | 未提供 | 未提供 | 否 | 不写入 | 1 |
| cur-1790722151932-kpl7p / 美式西部牧场 | 弱 | 粗糙度：弱；尺寸：小（尺寸按小补全） | 是 | 0200 | 0 |
| cur-1790443274842-t43xi / 大理的秋天 | 未提供 | 未提供 | 否 | 不写入 | 0 |
| cur-1790440247386-cekyw / 夏天的尾声 | 关 | 粗糙度：关 | 否 | 0100 | 2 |
| cur-1790406567173-lfz37 / 黎黄陂路的一日约会 | 关 | 粗糙度：关 | 否 | 0100 | 1 |
| cur-1790405838321-x84wv / 落叶前的晚夏 | 关 | 粗糙度：关 | 否 | 0100 | 1 |
| cur-1790405089246-koanf / 秋日台剧感 | 关 | 粗糙度：关 | 否 | 0100 | 2 |
| cur-1790404257660-tn0c1 / 武汉轮渡 | 关 | 粗糙度：关 | 否 | 0100 | 1 |
| cur-1790186717391-6vzo7 / 雨天居酒屋 | 关 | 粗糙度：关 | 否 | 0100 | 2 |
| cur-1790186579609-abv07 / 和夏天告别 | 关 | 粗糙度：关 | 否 | 0100 | 1 |
| cur-1790186535180-b3e22 / 阴天窗边木质调 | 关 | 粗糙度：关 | 否 | 0100 | 1 |
| cur-1790186271918-rxk9r / 海滨日落 | 关 | 粗糙度：关 | 否 | 0100 | 0 |
| cur-1790186045483-26ao4 / CC奶白咖啡馆 | 关 | 粗糙度：关 | 否 | 0100 | 0 |
| cur-1790185411699-ila0u / CC暖调街拍 | 弱/小 | 粗糙度：弱；尺寸：小 | 否 | 0200 | 1 |
| cur-1790184721455-rd6qr / 圣诞暖调 | 未提供 | 未提供 | 否 | 不写入 | 0 |
| cur-1790176623376-uutjy / 咖啡静物 | 关 | 粗糙度：关 | 否 | 0100 | 2 |
| cur-1790172657265-8cmug / 海边白裙NC | 关 | 粗糙度：关 | 否 | 0100 | 0 |
| cur-1790172505583-mum98 / 海滨游艺 | 强 小 | 粗糙度：强；尺寸：小 | 否 | 0300 | 0 |
| cur-1790170786254-pmm5c / 海岛饮品 | 未提供 | 未提供 | 否 | 不写入 | 2 |
| cur-1790169853508-d5qkg / 暖调窗边 | 未提供 | 未提供 | 否 | 不写入 | 1 |
| cur-1790168804338-f8mrv / 大海蓝调 | 未提供 | 未提供 | 否 | 不写入 | 3 |
| cur-1790157982956-1f502 / 湖蓝粉调 | 未提供 | 未提供 | 否 | 不写入 | 1 |
| cur-1789151868110-hvoq8 / 海边白裙 | 关 | 粗糙度：关 | 否 | 0100 | 1 |
| cur-1789151097848-vjhsx / 绿意人像 | 关 | 粗糙度：关 | 否 | 0100 | 1 |
| cur-1789149569398-q69uw / CC 模仿理光 ② | 关 | 粗糙度：关 | 否 | 0100 | 1 |
| cur-1789147602539-1lyir / CC 模仿理光 | 弱/关 | 待核验 | 否 | 不写入 | 7 |
| cur-1788561695588-ykefg / 草原电影色调 | 关 | 粗糙度：关 | 否 | 0100 | 0 |
