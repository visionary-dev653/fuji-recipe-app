#!/usr/bin/env node
/**
 * 艺术边框计划「黄金文件」生成器
 *
 * 直接 require 源仓库的 `miniprogram/utils/watermark.js` 的 `buildArtFramePlan`，
 * 并喂入真实的 `artFrameLayouts.js` 几何表，在一批确定性输入上跑出计划并固化，
 * 供 Dart 移植版做差分比对。
 *
 * ⚠️ 只读源仓库。输出写到本工程 test/golden/。
 *
 * 用法：node tool/gen_artframe_golden.js
 */

const fs = require('fs');
const path = require('path');

const SRC = '/Users/xingchen/Documents/微信小程序大赛。/miniprogram/utils/watermark.js';
const LAYOUTS = '/Users/xingchen/Documents/微信小程序大赛。/miniprogram/subpackages/capture/utils/artFrameLayouts.js';
const OUT_DIR = path.join(__dirname, '..', 'test', 'golden');

const wm = require(SRC);
const layouts = require(LAYOUTS);

const cases = [];
function add(name, options) {
  cases.push({ name, options });
}

const ALL_KEYS = wm.ART_FRAMES.map((f) => f.key);

// ── 每个款一个基础用例 ─────────────────────────────────────────────────
ALL_KEYS.forEach((key) => {
  add(`款 ${key}`, {
    frameKey: key,
    frameLayout: layouts[key],
    sourceWidth: 4000,
    sourceHeight: 3000,
    sourceOrientation: 'up',
  });
});

// ── 同一款 × 各种照片比例（窗口比例夹逼 0.75~1.33 的边界）──────────────
const first = ALL_KEYS[0];
const ratioCases = [
  ['超宽 3:1', 6000, 2000],
  ['宽 4:3', 4000, 3000],
  ['方 1:1', 3000, 3000],
  ['竖 3:4', 3000, 4000],
  ['超竖 1:3', 2000, 6000],
  ['极小 40x30', 40, 30],
  ['1x1', 1, 1],
];
ratioCases.forEach(([label, w, h]) => {
  add(`${label} ${w}x${h}`, {
    frameKey: first,
    frameLayout: layouts[first],
    sourceWidth: w,
    sourceHeight: h,
  });
});

// ── windowMode ─────────────────────────────────────────────────────────
['square', 'adaptive', 'weird', undefined].forEach((mode) => {
  add(`windowMode=${JSON.stringify(mode)}`, {
    frameKey: first,
    frameLayout: layouts[first],
    sourceWidth: 4000,
    sourceHeight: 3000,
    windowMode: mode,
  });
});

// ── panX / panY 夹逼到 [-0.5, 0.5] ────────────────────────────────────
[[0, 0], [0.25, -0.25], [0.9, -0.9], [-2, 5], ['abc', null], [undefined, undefined]].forEach(
  ([px, py], i) => {
    add(`pan #${i} pan=(${JSON.stringify(px)},${JSON.stringify(py)})`, {
      frameKey: first,
      frameLayout: layouts[first],
      sourceWidth: 4000,
      sourceHeight: 3000,
      panX: px,
      panY: py,
    });
  }
);

// ── 8 种方向 ───────────────────────────────────────────────────────────
['up', 'up-mirrored', 'down', 'down-mirrored', 'right', 'left', 'right-mirrored', 'left-mirrored']
  .forEach((o) => add(`方向 ${o}`, {
    frameKey: first,
    frameLayout: layouts[first],
    sourceWidth: 4000,
    sourceHeight: 3000,
    sourceOrientation: o,
  }));
add('★ 非法方向回落 up', {
  frameKey: first, frameLayout: layouts[first],
  sourceWidth: 4000, sourceHeight: 3000, sourceOrientation: 'sideways',
});

// ── ★ 画布上限（单边 + 面积双约束）────────────────────────────────────
[
  ['巨图 20000x3000', 20000, 3000],
  ['巨图 8000x8000', 8000, 8000],
  ['巨图 12000x9000', 12000, 9000],
  ['刚好不触发 4096x4096', 4096, 4096],
].forEach(([label, w, h]) => {
  add(`★ ${label}`, {
    frameKey: first, frameLayout: layouts[first],
    sourceWidth: w, sourceHeight: h,
  });
});

// ── 抛错分支 ───────────────────────────────────────────────────────────
cases.push({ name: '★ frameKey 无效 → 抛错', options: { frameKey: 'nope', frameLayout: layouts[first], sourceWidth: 100, sourceHeight: 100 }, throwExpected: true });
cases.push({ name: '★ frameLayout 缺失 → 抛错', options: { frameKey: first, sourceWidth: 100, sourceHeight: 100 }, throwExpected: true });
cases.push({ name: '★ frameLayout 缺 win → 抛错', options: { frameKey: first, frameLayout: { canvas: [10, 10] }, sourceWidth: 100, sourceHeight: 100 }, throwExpected: true });
cases.push({ name: '★ 尺寸缺失 → 抛错', options: { frameKey: first, frameLayout: layouts[first] }, throwExpected: true });
cases.push({ name: '★ 尺寸为 0 → 抛错', options: { frameKey: first, frameLayout: layouts[first], sourceWidth: 0, sourceHeight: 100 }, throwExpected: true });

const golden = {
  _meta: {
    generator: 'tool/gen_artframe_golden.js',
    source: 'miniprogram/utils/watermark.js（buildArtFramePlan）+ artFrameLayouts.js',
    note: '由原始 JS 生成，供 Dart 移植版差分比对。勿手工编辑。',
  },
  constants: {
    MAX_CANVAS_DIMENSION: wm.MAX_CANVAS_DIMENSION,
    MAX_CANVAS_PIXELS: wm.MAX_CANVAS_PIXELS,
  },
  frames: wm.ART_FRAMES,
  layouts,
  cases: cases.map((c) => {
    const out = { name: c.name, options: c.options };
    try {
      out.threw = false;
      out.result = wm.buildArtFramePlan(c.options);
    } catch (e) {
      out.threw = true;
      out.error = e.message;
    }
    return out;
  }),
};

fs.mkdirSync(OUT_DIR, { recursive: true });
const outFile = path.join(OUT_DIR, 'artframe_plan.json');
fs.writeFileSync(outFile, JSON.stringify(golden, null, 1), 'utf8');

console.log('✅ 艺术边框黄金文件已生成:', outFile);
console.log('   款式数:', golden.frames.length, ' 用例数:', golden.cases.length,
  '（抛错', golden.cases.filter((c) => c.threw).length, '例）');
console.log('   文件大小:', (fs.statSync(outFile).size / 1024).toFixed(1) + 'KB');
console.log('\n抽查：');
const a = golden.cases[0];
console.log('  ', a.name, '→ canvas', a.result.canvasWidth, 'x', a.result.canvasHeight,
  ' win', a.result.winW, 'x', a.result.winH, ' artScale', a.result.artScale.toFixed(5));
const big = golden.cases.find((c) => c.name.includes('8000x8000'));
console.log('  ', big.name, '→ outputScale', big.result.outputScale.toFixed(5),
  ' canvas', big.result.canvasWidth, 'x', big.result.canvasHeight,
  ' 面积', (big.result.canvasWidth * big.result.canvasHeight / 1e6).toFixed(2) + 'MP');
const wide = golden.cases.find((c) => c.name.includes('超宽 3:1'));
console.log('  ', wide.name, '→ photoRatio', wide.result.photoRatio, '(夹逼上限 1.33)');
const tall = golden.cases.find((c) => c.name.includes('超竖 1:3'));
console.log('  ', tall.name, '→ photoRatio', tall.result.photoRatio, '(夹逼下限 0.75)');
