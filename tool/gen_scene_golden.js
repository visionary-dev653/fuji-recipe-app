#!/usr/bin/env node
/**
 * 画面特征统计「黄金文件」生成器
 *
 * 直接 require 源仓库的 `subpackages/capture/utils/scene-analyzer.js`，
 * 在一批确定性像素输入上跑 `computeFeatures` 并固化结果，
 * 供 Dart 移植版做差分比对。
 *
 * 像素输入用**可复现的生成器**描述（常量 / LCG 伪随机），
 * 而不是把几十万字节塞进 JSON —— Dart 侧用同一套规则重建相同像素。
 *
 * ⚠️ 只读源仓库。输出写到本工程 test/golden/。
 *
 * 用法：node tool/gen_scene_golden.js
 */

const fs = require('fs');
const path = require('path');

const SRC = '/Users/xingchen/Documents/微信小程序大赛。/miniprogram/subpackages/capture/utils/scene-analyzer.js';
const OUT_DIR = path.join(__dirname, '..', 'test', 'golden');

const scene = require(SRC);

/** 与 Dart 侧共用的 LCG —— 必须逐位一致。 */
function makeLcg(seed) {
  let s = seed >>> 0;
  return () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s;
  };
}

/** 按生成器描述构造 RGBA 字节数组（与 Dart 侧同规则）。 */
function buildPixels(spec) {
  const { width, height } = spec;
  const total = width * height * 4;
  const out = new Uint8Array(total);

  if (spec.gen === 'const') {
    const [r, g, b, a] = spec.rgba;
    for (let i = 0; i < total; i += 4) {
      out[i] = r; out[i + 1] = g; out[i + 2] = b; out[i + 3] = a;
    }
    return out;
  }

  if (spec.gen === 'pattern') {
    // 按行/列变化，覆盖面更广且完全确定
    for (let y = 0; y < height; y++) {
      for (let x = 0; x < width; x++) {
        const i = (y * width + x) * 4;
        out[i] = (x * 37 + y * 11) & 0xFF;
        out[i + 1] = (x * 5 + y * 53) & 0xFF;
        out[i + 2] = (x * 97 + y * 3) & 0xFF;
        out[i + 3] = spec.alpha === undefined ? 255 : ((x + y) % 2 === 0 ? spec.alpha : 255);
      }
    }
    return out;
  }

  if (spec.gen === 'lcg') {
    const rand = makeLcg(spec.seed);
    for (let i = 0; i < total; i++) out[i] = (rand() >>> 24) & 0xFF;
    return out;
  }

  if (spec.gen === 'explicit') {
    out.set(spec.pixels, 0);
    return out;
  }

  throw new Error('未知生成器: ' + spec.gen);
}

const specs = [
  // —— 边界：没有任何有效像素 ——
  { name: '全透明（n=0 分支）', width: 4, height: 4, gen: 'const', rgba: [255, 0, 0, 0] },
  { name: '全透明 1px', width: 1, height: 1, gen: 'const', rgba: [0, 0, 0, 15] },
  { name: 'alpha=16 恰好计入', width: 2, height: 2, gen: 'const', rgba: [10, 20, 30, 16] },

  // —— 纯色 ——
  { name: '纯黑', width: 8, height: 8, gen: 'const', rgba: [0, 0, 0, 255] },
  { name: '纯白', width: 8, height: 8, gen: 'const', rgba: [255, 255, 255, 255] },
  { name: '中性灰 128', width: 8, height: 8, gen: 'const', rgba: [128, 128, 128, 255] },
  { name: '纯红（sumB=0 走极暖上界）', width: 8, height: 8, gen: 'const', rgba: [255, 0, 0, 255] },
  { name: '纯绿', width: 8, height: 8, gen: 'const', rgba: [0, 255, 0, 255] },
  { name: '纯蓝', width: 8, height: 8, gen: 'const', rgba: [0, 0, 255, 255] },
  { name: '暗部（y<40）', width: 6, height: 6, gen: 'const', rgba: [20, 20, 20, 255] },
  { name: '亮部（y>220）', width: 6, height: 6, gen: 'const', rgba: [240, 240, 240, 255] },
  { name: '肤色启发式命中', width: 6, height: 6, gen: 'const', rgba: [200, 150, 120, 255] },

  // —— 结构化图案 ——
  { name: '渐变图案 8x8', width: 8, height: 8, gen: 'pattern' },
  { name: '渐变图案 33x17', width: 33, height: 17, gen: 'pattern' },
  { name: '图案 + 隔行半透明', width: 16, height: 16, gen: 'pattern', alpha: 8 },

  // —— 伪随机（覆盖长尾）——
  { name: 'LCG seed=1 16x16', width: 16, height: 16, gen: 'lcg', seed: 1 },
  { name: 'LCG seed=12345 32x32', width: 32, height: 32, gen: 'lcg', seed: 12345 },
  { name: 'LCG seed=0xDEADBEEF 64x8', width: 64, height: 8, gen: 'lcg', seed: 0xdeadbeef },
  { name: 'LCG seed=7 1x1', width: 1, height: 1, gen: 'lcg', seed: 7 },
  { name: 'LCG seed=99 256x1', width: 256, height: 1, gen: 'lcg', seed: 99 },

  // —— 显式像素：精确控制分支 ——
  {
    name: '显式：4 个原色各 1px',
    width: 2, height: 2, gen: 'explicit',
    pixels: [255,0,0,255, 0,255,0,255, 0,0,255,255, 255,255,255,255],
  },
  {
    name: '显式：暗/亮/中 各 1px',
    width: 3, height: 1, gen: 'explicit',
    pixels: [10,10,10,255, 250,250,250,255, 128,128,128,255],
  },
  {
    name: '显式：接近 neutral 阈值 s=0.12',
    width: 4, height: 1, gen: 'explicit',
    pixels: [100,100,100,255, 112,100,100,255, 100,112,100,255, 100,100,112,255],
  },
  {
    name: '显式：肤色边界（r>95,g>40,b>20）',
    width: 5, height: 1, gen: 'explicit',
    pixels: [96,41,21,255, 95,41,21,255, 200,150,120,255, 200,215,120,255, 200,150,121,255],
  },
];

const golden = {
  _meta: {
    generator: 'tool/gen_scene_golden.js',
    source: 'miniprogram/subpackages/capture/utils/scene-analyzer.js（computeFeatures）',
    note: '由原始 JS 生成，供 Dart 移植版差分比对。像素用生成器描述，Dart 侧同规则重建。勿手工编辑。',
  },
  analyzeSize: scene.ANALYZE_SIZE,
  cases: specs.map((spec) => {
    const px = buildPixels(spec);
    return {
      name: spec.name,
      width: spec.width,
      height: spec.height,
      gen: spec.gen,
      rgba: spec.rgba,
      alpha: spec.alpha,
      seed: spec.seed,
      pixels: spec.pixels,
      out: scene.computeFeatures(px, spec.width, spec.height),
    };
  }),
};

fs.mkdirSync(OUT_DIR, { recursive: true });
const outFile = path.join(OUT_DIR, 'scene_features.json');
fs.writeFileSync(outFile, JSON.stringify(golden, null, 1), 'utf8');

console.log('✅ 画面特征黄金文件已生成:', outFile);
console.log('   ANALYZE_SIZE:', golden.analyzeSize);
console.log('   用例数:', golden.cases.length);
console.log('   文件大小:', (fs.statSync(outFile).size / 1024).toFixed(1) + 'KB');
console.log('\n抽查：');
golden.cases.slice(0, 4).forEach((c) =>
  console.log('  ', c.name, '→', JSON.stringify(c.out)));
const red = golden.cases.find((c) => c.name.includes('纯红'));
console.log('   纯红 warmRatio =', red.out.warmRatio, '(应为 2.5 上界)');
const green = golden.cases.find((c) => c.name.includes('纯绿'));
console.log('   纯绿 hueShare =', JSON.stringify(green.out.hueShare));
