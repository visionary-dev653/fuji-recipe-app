#!/usr/bin/env node
/**
 * 社交/拍立得边框计划「黄金文件」生成器
 *
 * 直接 require 源仓库 `watermark.js` 的 `buildSocialFramePlan`，
 * 并喂入真实 `socialFrameLayouts.js` 几何表（37 款：12 分区贴图 / 24 整幅 / 1 悬浮）。
 *
 * 三种 layoutMode 各覆盖到，且特殊字段都有实例：
 *   overlayFrame    → pol10-slide-frame
 *   occluderPolygon → pol19-wide-tape
 *   textLayer       → pol20-write-dingge
 *
 * ⚠️ 只读源仓库。输出写到本工程 test/golden/。
 *
 * 用法：node tool/gen_socialframe_golden.js
 */

const fs = require('fs');
const path = require('path');

const SRC = '/Users/xingchen/Documents/微信小程序大赛。/miniprogram/utils/watermark.js';
const LAYOUTS_PATH = '/Users/xingchen/Documents/微信小程序大赛。/miniprogram/subpackages/capture/utils/socialFrameLayouts.js';
const OUT_DIR = path.join(__dirname, '..', 'test', 'golden');

const wm = require(SRC);
const layouts = require(LAYOUTS_PATH);

// 只有同时出现在 SOCIAL_FRAMES 与布局表里的款才可用
const usable = wm.SOCIAL_FRAMES.filter((f) => layouts[f.key]);
const missingLayout = wm.SOCIAL_FRAMES.filter((f) => !layouts[f.key]).map((f) => f.key);

const cases = [];
function add(name, options, throwExpected) {
  cases.push({ name, options, throwExpected: !!throwExpected });
}

const SIZES = [
  ['横 4000x3000', 4000, 3000],
  ['竖 3000x4000', 3000, 4000],
  ['方 3000x3000', 3000, 3000],
];

// ── 每一款：三档照片比例各一次 ─────────────────────────────────────────
usable.forEach((f) => {
  SIZES.forEach(([label, w, h]) => {
    add(`${f.key} · ${label}`, {
      frameKey: f.key,
      frameLayout: layouts[f.key],
      sourceWidth: w,
      sourceHeight: h,
    });
  });
});

// ── 8 种方向（取一款 fixed 与一款 bands）───────────────────────────────
const fixedKey = usable.find((f) => layouts[f.key].layoutMode === 'fixed').key;
const bandKey = usable.find((f) => !layouts[f.key].layoutMode).key;
const floatKey = usable.find((f) => layouts[f.key].layoutMode === 'float').key;

['up', 'up-mirrored', 'down', 'down-mirrored', 'right', 'left', 'right-mirrored', 'left-mirrored']
  .forEach((o) => {
    add(`方向 ${o} · fixed`, {
      frameKey: fixedKey, frameLayout: layouts[fixedKey],
      sourceWidth: 4000, sourceHeight: 3000, sourceOrientation: o,
    });
    add(`方向 ${o} · bands`, {
      frameKey: bandKey, frameLayout: layouts[bandKey],
      sourceWidth: 4000, sourceHeight: 3000, sourceOrientation: o,
    });
  });
add('★ 非法方向回落 up', {
  frameKey: bandKey, frameLayout: layouts[bandKey],
  sourceWidth: 4000, sourceHeight: 3000, sourceOrientation: 'sideways',
});

// ── panX / panY ────────────────────────────────────────────────────────
[[0, 0], [0.3, -0.3], [0.9, -0.9], [-2, 5]].forEach(([px, py], i) => {
  add(`pan #${i} (${px},${py}) · fixed`, {
    frameKey: fixedKey, frameLayout: layouts[fixedKey],
    sourceWidth: 4000, sourceHeight: 3000, panX: px, panY: py,
  });
  add(`pan #${i} (${px},${py}) · float`, {
    frameKey: floatKey, frameLayout: layouts[floatKey],
    sourceWidth: 4000, sourceHeight: 3000, panX: px, panY: py,
  });
});

// ── 悬浮款的极端照片比例（画布固定 3:4，相纸受 maxCardHeight 收缩）────
if (floatKey) {
  [[1000, 8000], [8000, 1000], [1, 1], [12000, 9000], [20000, 3000]].forEach(([w, h]) => {
    add(`★ 悬浮 ${w}x${h}`, {
      frameKey: floatKey, frameLayout: layouts[floatKey],
      sourceWidth: w, sourceHeight: h,
    });
  });
}

// ── ★ 画布上限（三种模式各来一发巨图）────────────────────────────────
[[20000, 3000], [8000, 8000], [12000, 9000]].forEach(([w, h]) => {
  add(`★ 巨图 ${w}x${h} · fixed`, {
    frameKey: fixedKey, frameLayout: layouts[fixedKey], sourceWidth: w, sourceHeight: h,
  });
  add(`★ 巨图 ${w}x${h} · bands`, {
    frameKey: bandKey, frameLayout: layouts[bandKey], sourceWidth: w, sourceHeight: h,
  });
});

// ── 抛错分支 ───────────────────────────────────────────────────────────
add('★ frameKey 无效 → 抛错', { frameKey: 'nope', frameLayout: layouts[bandKey], sourceWidth: 100, sourceHeight: 100 }, true);
add('★ frameLayout 缺失 → 抛错', { frameKey: bandKey, sourceWidth: 100, sourceHeight: 100 }, true);
add('★ frameLayout 缺 canvas → 抛错', { frameKey: bandKey, frameLayout: { win: layouts[bandKey].win }, sourceWidth: 100, sourceHeight: 100 }, true);
add('★ 尺寸缺失 → 抛错', { frameKey: bandKey, frameLayout: layouts[bandKey] }, true);
add('★ 尺寸为 0 → 抛错', { frameKey: bandKey, frameLayout: layouts[bandKey], sourceWidth: 0, sourceHeight: 100 }, true);

// 窗口越界
{
  const bad = JSON.parse(JSON.stringify(layouts[bandKey]));
  bad.win.x = bad.canvas[0];
  add('★ 窗口越出素材 → 抛错', { frameKey: bandKey, frameLayout: bad, sourceWidth: 100, sourceHeight: 100 }, true);
}
// overlay 参数非法
{
  const okKey = usable.find((f) => layouts[f.key].overlayFrame)?.key;
  if (okKey) {
    const bad = JSON.parse(JSON.stringify(layouts[okKey]));
    bad.overlayBleed = 99;
    add('★ overlayBleed 超范围 → 抛错', { frameKey: okKey, frameLayout: bad, sourceWidth: 100, sourceHeight: 100 }, true);
  }
}
// 悬浮参数非法
if (floatKey) {
  const bad = JSON.parse(JSON.stringify(layouts[floatKey]));
  bad.cardScale = 2;
  add('★ 悬浮 cardScale 超范围 → 抛错', { frameKey: floatKey, frameLayout: bad, sourceWidth: 100, sourceHeight: 100 }, true);

  const bad2 = JSON.parse(JSON.stringify(layouts[floatKey]));
  bad2.maxCardHeight = 0.1;
  add('★ 悬浮 maxCardHeight 超范围 → 抛错', { frameKey: floatKey, frameLayout: bad2, sourceWidth: 100, sourceHeight: 100 }, true);
}
// 文字层：有 baseFile 无 textLayer
{
  const okKey = usable.find((f) => layouts[f.key].textLayer)?.key;
  if (okKey) {
    const bad = JSON.parse(JSON.stringify(layouts[okKey]));
    delete bad.textLayer;
    add('★ 有底图无文字层 → 抛错', { frameKey: okKey, frameLayout: bad, sourceWidth: 100, sourceHeight: 100 }, true);
  }
}
// 四边形窗口点数不对
{
  const okKey = usable.find((f) => layouts[f.key].layoutMode === 'fixed')?.key;
  const bad = JSON.parse(JSON.stringify(layouts[okKey]));
  bad.windowPolygon = [[0, 0], [1, 1]];
  add('★ 四边形窗口点数不对 → 抛错', { frameKey: okKey, frameLayout: bad, sourceWidth: 100, sourceHeight: 100 }, true);
}

const golden = {
  _meta: {
    generator: 'tool/gen_socialframe_golden.js',
    source: 'miniprogram/utils/watermark.js（buildSocialFramePlan）+ socialFrameLayouts.js',
    note: '由原始 JS 生成，供 Dart 移植版差分比对。勿手工编辑。',
  },
  constants: {
    MAX_CANVAS_DIMENSION: wm.MAX_CANVAS_DIMENSION,
    MAX_CANVAS_PIXELS: wm.MAX_CANVAS_PIXELS,
  },
  frames: wm.SOCIAL_FRAMES,
  layouts,          // 全量 37 款，供 Dart 侧校验解析
  usableKeys: usable.map((f) => f.key),
  missingLayout,
  cases: cases.map((c) => {
    const out = { name: c.name, options: c.options, throwExpected: c.throwExpected };
    try {
      out.threw = false;
      out.result = wm.buildSocialFramePlan(c.options);
    } catch (e) {
      out.threw = true;
      out.error = e.message;
    }
    return out;
  }),
};

fs.mkdirSync(OUT_DIR, { recursive: true });
const outFile = path.join(OUT_DIR, 'socialframe_plan.json');
fs.writeFileSync(outFile, JSON.stringify(golden, null, 1), 'utf8');

console.log('✅ 社交/拍立得边框黄金文件已生成:', outFile);
console.log('   条款数:', golden.frames.length, ' 有布局:', usable.length,
  ' 无布局:', missingLayout.length, missingLayout.length ? `(${missingLayout.join(',')})` : '');
console.log('   用例数:', golden.cases.length, '（抛错', golden.cases.filter((c) => c.threw).length, '例）');
console.log('   文件大小:', (fs.statSync(outFile).size / 1024).toFixed(1) + 'KB');
console.log('\n三种模式抽查：');
[fixedKey, bandKey, floatKey].forEach((k) => {
  const c = golden.cases.find((x) => x.name === `${k} · 横 4000x3000`);
  if (c) console.log(`  ${k} → mode=${c.result.layoutMode || '(bands)'} canvas=${c.result.canvasWidth}x${c.result.canvasHeight} photoRatio=${c.result.photoRatio.toFixed(4)}`);
});
const big = golden.cases.find((c) => c.name.includes('巨图 8000x8000 · fixed'));
console.log('  ★ 巨图 fixed → outputScale', big.result.outputScale.toFixed(5),
  ' canvas', big.result.canvasWidth, 'x', big.result.canvasHeight,
  ' 面积', (big.result.canvasWidth * big.result.canvasHeight / 1e6).toFixed(2) + 'MP');
