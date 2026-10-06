#!/usr/bin/env node
/**
 * 水印边框计划「黄金文件」生成器
 *
 * 直接 require 源仓库的 `miniprogram/utils/watermark.js`（零 wx 依赖，纯版面计算），
 * 在一批确定性输入上跑出计划并固化，供 Dart 移植版做差分比对。
 *
 * ⚠️ `buildWatermarkPlan` 内部调用 `new Date()` 生成日期文案 ——
 * 为了可复现，本脚本会**临时替换全局 Date** 到固定时刻，跑完再还原。
 * Dart 侧对应地接受一个可注入的 `now`。
 *
 * ⚠️ 只读源仓库。输出写到本工程 test/golden/。
 *
 * 用法：node tool/gen_watermark_golden.js
 */

const fs = require('fs');
const path = require('path');

const SRC = '/Users/xingchen/Documents/微信小程序大赛。/miniprogram/utils/watermark.js';
const OUT_DIR = path.join(__dirname, '..', 'test', 'golden');

/** 固定时刻：2026-10-06 23:45:07 本地时间。 */
const FIXED_ISO_LOCAL = [2026, 10, 6, 23, 45, 7];

const RealDate = Date;
function withFixedDate(fn) {
  const fixed = new RealDate(
    FIXED_ISO_LOCAL[0], FIXED_ISO_LOCAL[1] - 1, FIXED_ISO_LOCAL[2],
    FIXED_ISO_LOCAL[3], FIXED_ISO_LOCAL[4], FIXED_ISO_LOCAL[5]
  );
  const ms = fixed.getTime();
  class FrozenDate extends RealDate {
    constructor(...args) {
      if (args.length === 0) super(ms);
      else super(...args);
    }
    static now() { return ms; }
  }
  global.Date = FrozenDate;
  try {
    return fn();
  } finally {
    global.Date = RealDate;
  }
}

const wm = withFixedDate(() => require(SRC));

const cases = [];
function add(name, options, fn) {
  cases.push({ name, options, fn: fn || 'buildWatermarkPlan' });
}

// ── 基本尺寸 ───────────────────────────────────────────────────────────
add('横图 4000x3000 中边框', {
  borderWidth: 'medium', sourceWidth: 4000, sourceHeight: 3000,
  authorName: '张三', cameraModel: 'X-T30 III', paramsText: 'Provia · DR400',
  showTime: true, showParams: true, sourceType: 'jpg', sourceOrientation: 'up',
});
add('竖图 3000x4000 窄边框', {
  borderWidth: 'narrow', sourceWidth: 3000, sourceHeight: 4000,
  authorName: 'A', cameraModel: 'X100VI', paramsText: 'Classic Chrome',
});
add('方图 2000x2000 宽边框', {
  borderWidth: 'wide', sourceWidth: 2000, sourceHeight: 2000,
});
add('小图 600x600 窄边框（designScale=1）', {
  borderWidth: 'narrow', sourceWidth: 600, sourceHeight: 600,
});
add('极小图 100x80（触发各最小尺寸下限）', {
  borderWidth: 'wide', sourceWidth: 100, sourceHeight: 80,
});
add('1x1（极端）', { borderWidth: 'narrow', sourceWidth: 1, sourceHeight: 1 });

// ── 方向（8 种）────────────────────────────────────────────────────────
['up', 'up-mirrored', 'down', 'down-mirrored', 'right', 'left', 'right-mirrored', 'left-mirrored']
  .forEach((o) => add(`方向 ${o}`, {
    borderWidth: 'medium', sourceWidth: 4000, sourceHeight: 3000, sourceOrientation: o,
  }));
add('★ 非法方向回落 up', {
  borderWidth: 'medium', sourceWidth: 4000, sourceHeight: 3000, sourceOrientation: 'sideways',
});

// ── 开关与文本清洗 ─────────────────────────────────────────────────────
add('隐藏时间', {
  borderWidth: 'medium', sourceWidth: 4000, sourceHeight: 3000, showTime: false,
});
add('隐藏参数', {
  borderWidth: 'medium', sourceWidth: 4000, sourceHeight: 3000, showParams: false,
});
add('全隐藏 + 无相机无作者 → hasFooterInfo=false', {
  borderWidth: 'medium', sourceWidth: 4000, sourceHeight: 3000,
  showTime: false, showParams: false,
});
add('★ 长文本按上限截断（作者 20 / 机型 20 / 参数 40）', {
  borderWidth: 'medium', sourceWidth: 4000, sourceHeight: 3000,
  authorName: '一二三四五六七八九十一二三四五六七八九十一二三四五',
  cameraModel: 'ABCDEFGHIJKLMNOPQRSTUVWXYZ',
  paramsText: '参数'.repeat(30),
});
add('★ 空白折叠与去首尾空格', {
  borderWidth: 'medium', sourceWidth: 4000, sourceHeight: 3000,
  authorName: '  张   三  ', cameraModel: '\tX-T30\n III ',
});
add('空字符串与 null/undefined', {
  borderWidth: 'medium', sourceWidth: 4000, sourceHeight: 3000,
  authorName: '', cameraModel: null, paramsText: undefined,
});

// ── 文件类型 ───────────────────────────────────────────────────────────
['jpg', 'jpeg', 'png', 'JPG', 'PNG', 'webp', '', undefined, null].forEach((t, i) =>
  add(`sourceType=${JSON.stringify(t)}`, {
    borderWidth: 'medium', sourceWidth: 4000, sourceHeight: 3000, sourceType: t,
  }));

// ── ★ 缩放路径：触发 MAX_CANVAS_DIMENSION / MAX_CANVAS_PIXELS ──────────
add('★ 巨图触发单边上限（20000x3000）', {
  borderWidth: 'narrow', sourceWidth: 20000, sourceHeight: 3000,
});
add('★ 巨图触发面积上限（8000x8000）', {
  borderWidth: 'medium', sourceWidth: 8000, sourceHeight: 8000,
});
add('★ 巨图触发面积上限（12000x9000 宽边框）', {
  borderWidth: 'wide', sourceWidth: 12000, sourceHeight: 9000,
});
add('★ 刚好不触发（4096x4096 窄边框）', {
  borderWidth: 'narrow', sourceWidth: 4096, sourceHeight: 4096,
});
add('★ 非整数尺寸', {
  borderWidth: 'medium', sourceWidth: 4001.7, sourceHeight: 2999.2,
});

// ── 抛错分支 ───────────────────────────────────────────────────────────
cases.push({ name: '★ 边框无效 → 抛错', options: { borderWidth: 'xlarge', sourceWidth: 100, sourceHeight: 100 }, throwExpected: true });
cases.push({ name: '★ 尺寸缺失 → 抛错', options: { borderWidth: 'medium' }, throwExpected: true });
cases.push({ name: '★ 尺寸为 0 → 抛错', options: { borderWidth: 'medium', sourceWidth: 0, sourceHeight: 100 }, throwExpected: true });
cases.push({ name: '★ 尺寸为负 → 抛错', options: { borderWidth: 'medium', sourceWidth: -5, sourceHeight: 100 }, throwExpected: true });
cases.push({ name: '★ 尺寸为字符串数字 → 可接受', options: { borderWidth: 'medium', sourceWidth: '1200', sourceHeight: '900' } });
cases.push({ name: '★ 尺寸为 NaN 字符串 → 抛错', options: { borderWidth: 'medium', sourceWidth: 'abc', sourceHeight: 900 }, throwExpected: true });

const golden = {
  _meta: {
    generator: 'tool/gen_watermark_golden.js',
    source: 'miniprogram/utils/watermark.js（buildWatermarkPlan）',
    note: '由原始 JS 生成，供 Dart 移植版差分比对。日期已固定为本地 2026-10-06 23:45:07。勿手工编辑。',
  },
  fixedDate: { y: FIXED_ISO_LOCAL[0], m: FIXED_ISO_LOCAL[1], d: FIXED_ISO_LOCAL[2], hh: FIXED_ISO_LOCAL[3], mm: FIXED_ISO_LOCAL[4], ss: FIXED_ISO_LOCAL[5] },
  constants: {
    CARD_WIDTH: wm.CARD_WIDTH,
    MAX_CANVAS_DIMENSION: wm.MAX_CANVAS_DIMENSION,
    MAX_CANVAS_PIXELS: wm.MAX_CANVAS_PIXELS,
    TARGET_PAGE: wm.TARGET_PAGE,
    OUTPUT_FILE_TYPES: wm.OUTPUT_FILE_TYPES,
    BORDER_WIDTHS: wm.BORDER_WIDTHS,
  },
  cases: withFixedDate(() =>
    cases.map((c) => {
      const out = { name: c.name, options: c.options };
      if (c.throwExpected) {
        try {
          wm[c.fn || 'buildWatermarkPlan'](c.options);
          out.threw = false;
          out.result = null;
        } catch (e) {
          out.threw = true;
          out.error = e.message;
        }
      } else {
        try {
          out.threw = false;
          out.result = wm[c.fn || 'buildWatermarkPlan'](c.options);
        } catch (e) {
          out.threw = true;
          out.error = e.message;
        }
      }
      return out;
    })
  ),
  // 附带的纯工具函数
  orientationTransforms: withFixedDate(() =>
    ['up', 'up-mirrored', 'down', 'down-mirrored', 'right', 'left', 'right-mirrored', 'left-mirrored', 'unknown']
      .map((o) => ({ o, t: wm.buildWatermarkPlan({ borderWidth: 'narrow', sourceWidth: 400, sourceHeight: 300, sourceOrientation: o }).orientationTransform }))
  ),
  shareTarget: wm.buildShareTarget(),
  decodedScenes: [
    { scene: 'q=%E4%B8%AD%E6%96%87', },
    { scene: 'a=1&q=hello+world&b=2' },
    { scene: 'q=' },
  ].map((c) => {
    let out;
    try { out = { ok: true, value: wm.decodeScene(c.scene) }; }
    catch (e) { out = { ok: false, error: e.message }; }
    return { scene: c.scene, out };
  }),
  decodeSceneErrors: [{ scene: 'no-code' }, { scene: '' }].map((c) => {
    let out;
    try { out = { ok: true, value: wm.decodeScene(c.scene) }; }
    catch (e) { out = { ok: false, error: e.message }; }
    return { scene: c.scene, out };
  }),
};

fs.mkdirSync(OUT_DIR, { recursive: true });
const outFile = path.join(OUT_DIR, 'watermark_plan.json');
fs.writeFileSync(outFile, JSON.stringify(golden, null, 1), 'utf8');

console.log('✅ 水印计划黄金文件已生成:', outFile);
console.log('   用例数:', golden.cases.length,
  '（抛错', golden.cases.filter(c => c.threw).length, '例）');
console.log('   文件大小:', (fs.statSync(outFile).size / 1024).toFixed(1) + 'KB');
console.log('\n抽查：');
const a = golden.cases[0];
console.log('  ', a.name);
console.log('    canvasWidth/Height =', a.result.canvasWidth, '/', a.result.canvasHeight);
console.log('    padding/qrSize/bottom =', a.result.padding, a.result.qrSize, a.result.bottom);
console.log('    dateTimeText =', a.result.dateTimeText);
const big = golden.cases.find(c => c.name.includes('面积上限（8000x8000）'));
console.log('  ', big.name);
console.log('    outputScale =', big.result.outputScale,
  ' canvas =', big.result.canvasWidth, 'x', big.result.canvasHeight,
  ' 面积 =', (big.result.canvasWidth * big.result.canvasHeight / 1e6).toFixed(2) + 'MP');
console.log('    面积上限 =', (golden.constants.MAX_CANVAS_PIXELS / 1e6).toFixed(1) + 'MP');
