#!/usr/bin/env node
/**
 * PTP 预设编码「黄金文件」生成器
 *
 * 用 esbuild 把 **FilmKit 原始 TypeScript**（MIT, eggricesoy）打包成 ESM，
 * 在真实输入上跑它的编码/解码函数，把输出固化成黄金文件，
 * 供 Dart 移植版做差分比对。
 *
 * ⚠️ 只读 FilmKit 源码，不写入对方目录。输出写到本工程 test/golden/。
 *
 * 用法：
 *   node tool/gen_ptp_golden.mjs
 *
 * 前置：需要 esbuild（借用 WorkBuddy 工程的 node_modules）。
 */

import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { tmpdir } from 'node:os';

const __dirname = dirname(fileURLToPath(import.meta.url));
const ROOT = join(__dirname, '..');

const FILMKIT_SRC = '/Users/xingchen/WorkBuddy/2026-10-01-10-20-28/filmkit-research/filmkit/src';
const ESBUILD = '/Users/xingchen/WorkBuddy/2026-10-01-10-20-28/film-recipe-app/node_modules/.bin/esbuild';
const OUT_DIR = join(ROOT, 'test', 'golden');
const BUNDLE = join(tmpdir(), 'fk-preset-translate.mjs');

if (!existsSync(FILMKIT_SRC)) {
  console.error('❌ 找不到 FilmKit 源码：', FILMKIT_SRC);
  process.exit(1);
}
if (!existsSync(ESBUILD)) {
  console.error('❌ 找不到 esbuild：', ESBUILD);
  process.exit(1);
}

// ── 1. 打包 FilmKit（只读）──────────────────────────────────────────────
execFileSync(ESBUILD, [
  join(FILMKIT_SRC, 'profile', 'preset-translate.ts'),
  '--bundle', '--format=esm', '--platform=node', `--outfile=${BUNDLE}`,
], { stdio: ['ignore', 'ignore', 'inherit'] });

const fk = await import(pathToFileURL(BUNDLE).href);

// ── 2. 工具：构造 RawProp ───────────────────────────────────────────────
const u16 = (v) => [v & 0xFF, (v >> 8) & 0xFF];
const i16 = (v) => u16(v < 0 ? v + 0x10000 : v);
const raw = (id, bytes) => ({ id, name: '', bytes: Uint8Array.from(bytes), value: 0 });

/** 一份「从相机扫回来的」基线预设，用于覆盖 makeRaw 的 base 回退分支 */
const BASE_PROPS = [
  raw(0xD18E, u16(7)), raw(0xD18F, u16(4)), raw(0xD190, u16(400)),
  raw(0xD191, u16(0)), raw(0xD192, u16(0x0C)), raw(0xD193, i16(20)),
  raw(0xD194, i16(-10)), raw(0xD195, u16(3)), raw(0xD196, u16(2)),
  raw(0xD197, u16(1)), raw(0xD198, u16(1)), raw(0xD199, u16(0x8007)),
  raw(0xD19C, u16(4200)), raw(0xD19A, i16(2)), raw(0xD19B, i16(-5)),
  raw(0xD19D, i16(10)), raw(0xD19E, i16(-10)), raw(0xD19F, i16(20)),
  raw(0xD1A0, i16(0)), raw(0xD1A1, u16(0x4000)), raw(0xD1A2, i16(0)),
  raw(0xD1A3, u16(1)), raw(0xD1A4, u16(1)), raw(0xD1A5, u16(7)),
];

const DEFAULTS = { ...fk.PRESET_DEFAULTS };
const withValues = (patch) => ({ ...DEFAULTS, ...patch });

// ── 3. 生成 UI → 寄存器 用例 ────────────────────────────────────────────
const uiToPresetCases = [];
const addUI = (name, values, base) => {
  const out = fk.translateUIToPresetProps(values, base);
  uiToPresetCases.push({
    name,
    // 只记录非默认字段，减小黄金文件体积
    values: Object.fromEntries(Object.entries(values).filter(([k, v]) => v !== DEFAULTS[k])),
    hasBase: !!base,
    out: out.map((p) => ({ id: p.id, bytes: Array.from(p.bytes) })),
  });
};

// 基线：全默认 + 有/无 base
addUI('全默认 + 有 base', withValues({}), BASE_PROPS);
addUI('全默认 + 无 base', withValues({}), undefined);

// 胶片模拟：全部 20 个值 × 单色/彩色两类
for (const sim of [1, 2, 3, 4, 5, 6, 7, 8, 9, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x10, 0x11, 0x12, 0x13, 0x14]) {
  addUI(`胶片模拟=${sim}`, withValues({ filmSimulation: sim }), BASE_PROPS);
}
// 胶片模拟 = 0（应回退到 1）
addUI('胶片模拟=0（回退 1）', withValues({ filmSimulation: 0 }), BASE_PROPS);

// 单色系 + 单色微调（D193/D194 条件写入）
for (const sim of [6, 0x0A, 0x0C, 0x0F]) {
  for (const wc of [0, 3, -3, 9, -9]) {
    addUI(`单色 sim=${sim} WC=${wc}`, withValues({ filmSimulation: sim, monoWC: wc, monoMG: -wc }), BASE_PROPS);
  }
}
// 彩色系带 monoWC → 不应写 D193/D194
addUI('彩色 sim + monoWC≠0（不应写 D193）', withValues({ filmSimulation: 1, monoWC: 5, monoMG: 5 }), BASE_PROPS);

// 动态范围
for (const dr of [0, 1, 2, 3, 99]) {
  addUI(`动态范围=${dr}`, withValues({ dynamicRange: dr }), BASE_PROPS);
}

// 颗粒（5 档 + 非法值）
for (const g of [0x0000, 0x0002, 0x0003, 0x0102, 0x0103, 0x9999]) {
  addUI(`颗粒=0x${g.toString(16)}`, withValues({ grainEffect: g }), BASE_PROPS);
}

// 三个 1-indexed 效果
for (const v of [0, 1, 2]) {
  addUI(`ColorChrome=${v}`, withValues({ colorChrome: v }), BASE_PROPS);
  addUI(`CCFxBlue=${v}`, withValues({ colorChromeFxBlue: v }), BASE_PROPS);
  addUI(`SmoothSkin=${v}`, withValues({ smoothSkin: v }), BASE_PROPS);
}

// 白平衡：全部模式 + 色温
for (const wb of [0x0000, 0x0002, 0x0004, 0x0006, 0x0008, 0x8001, 0x8002, 0x8003, 0x8006, 0x8007, 0x8021]) {
  addUI(`WB=0x${wb.toString(16)}`, withValues({ whiteBalance: wb }), BASE_PROPS);
}
for (const ct of [0, 2500, 4200, 6500, 10000]) {
  addUI(
    `WB=色温 ${ct}`,
    withValues({ whiteBalance: 0x8007, wbColorTemp: ct }),
    BASE_PROPS,
  );
}
// 非色温 WB + 有 K 值 → 不应写 D19C
addUI('WB=Auto + K值（不应写 D19C）', withValues({ whiteBalance: 0x0002, wbColorTemp: 5000 }), BASE_PROPS);

// WB 漂移
for (const s of [-9, -5, 0, 2, 9]) {
  addUI(`WB漂移 R=${s} B=${-s}`, withValues({ wbShiftR: s, wbShiftB: -s }), BASE_PROPS);
}

// 影调（含半档）
for (const t of [-2, -1.5, -1, -0.5, 0, 0.5, 1, 2, 4]) {
  addUI(`高光=${t} 阴影=${-t}`, withValues({ highlightTone: t, shadowTone: -t }), BASE_PROPS);
}

// 色彩 / 锐度 / 清晰度
for (const v of [-4, -1, 0, 1, 4]) {
  addUI(`色彩=${v}`, withValues({ color: v }), BASE_PROPS);
  addUI(`锐度=${v}`, withValues({ sharpness: v }), BASE_PROPS);
  addUI(`清晰度=${v}`, withValues({ clarity: v }), BASE_PROPS);
}

// 高 ISO 降噪：全 9 档（专有编码，最易错）
for (const nr of [-4, -3, -2, -1, 0, 1, 2, 3, 4]) {
  addUI(`高ISO降噪=${nr}`, withValues({ noiseReduction: nr }), BASE_PROPS);
}
// 越界值 → 应回退 base
for (const nr of [-9, 9, 100]) {
  addUI(`高ISO降噪越界=${nr}`, withValues({ noiseReduction: nr }), BASE_PROPS);
}

// 组合用例（贴近真实配方）
addUI('组合：ClassicChrome 暖调', withValues({
  filmSimulation: 0x0B, dynamicRange: 2, grainEffect: 0x0003, colorChrome: 2,
  colorChromeFxBlue: 1, whiteBalance: 0x8007, wbColorTemp: 4200,
  wbShiftR: 2, wbShiftB: -5, highlightTone: -1, shadowTone: -1,
  color: 2, sharpness: 0, noiseReduction: -2, clarity: 0,
}), BASE_PROPS);
addUI('组合：Acros 黑白', withValues({
  filmSimulation: 0x0C, dynamicRange: 3, grainEffect: 0x0103,
  whiteBalance: 0x0002, highlightTone: 1, shadowTone: -2,
  sharpness: 1, noiseReduction: -4, clarity: 2,
  monoWC: 4, monoMG: -2,
}), BASE_PROPS);

// ── 4. 生成 寄存器 → UI 用例 ────────────────────────────────────────────
const presetToUICases = [];
const addToUI = (name, settings) => {
  const out = fk.translatePresetToUI(settings);
  presetToUICases.push({
    name,
    settings: settings.map((s) => ({ id: s.id, value: s.value })),
    out,
  });
};
const s = (id, value) => ({ id, name: '', bytes: new Uint8Array(0), value });

addToUI('空设置（全默认）', []);
addToUI('典型彩色预设', [
  s(0xD190, 400), s(0xD192, 0x0B), s(0xD195, 3), s(0xD196, 2), s(0xD197, 1),
  s(0xD198, 1), s(0xD199, 0x8007), s(0xD19A, 2), s(0xD19B, -5), s(0xD19C, 4200),
  s(0xD19D, 10), s(0xD19E, -10), s(0xD19F, 20), s(0xD1A0, 0),
  s(0xD1A1, 0x4000), s(0xD1A2, 0),
]);
addToUI('单色预设（D193/D194 生效）', [
  s(0xD192, 0x0C), s(0xD193, 20), s(0xD194, -10), s(0xD19F, 0x8000),
]);
addToUI('彩色预设（D193/D194 应被忽略）', [
  s(0xD192, 1), s(0xD193, 20), s(0xD194, -10),
]);
// 哨兵值
addToUI('×10 哨兵 0x8000', [s(0xD19D, 0x8000), s(0xD19E, -32768), s(0xD19F, 0x8000), s(0xD1A0, 0x8000)]);
// WB 以 int16 读出 → 需 &0xFFFF
addToUI('WB 以负数读出（0x8007 → -32761）', [s(0xD199, 0x8007 - 0x10000)]);
addToUI('WB 以正数读出', [s(0xD199, 0x8007)]);
addToUI('WB = 0x8021 环境优先', [s(0xD199, 0x8021 - 0x10000)]);
// 色温 ≤0 → 不覆盖默认
addToUI('色温=0（应保持默认 6500）', [s(0xD19C, 0)]);
addToUI('色温=负数', [s(0xD19C, -5)]);
// DR 非法百分比
for (const dr of [100, 200, 400, 50, 800, 0]) {
  addToUI(`DR=${dr}`, [s(0xD190, dr)]);
}
// 颗粒完整映射
for (const g of [1, 2, 3, 4, 5, 0, 6]) {
  addToUI(`颗粒枚举=${g}`, [s(0xD195, g)]);
}
// 效果 1-indexed 解码
for (const v of [0, 1, 2, 3]) {
  addToUI(`CC=${v}`, [s(0xD196, v)]);
  addToUI(`CCFxBlue=${v}`, [s(0xD197, v)]);
  addToUI(`SmoothSkin=${v}`, [s(0xD198, v)]);
}
// 高ISO降噪全部编码
for (const nr of [0x8000, 0x7000, 0x4000, 0x3000, 0x2000, 0x1000, 0x0000, 0x6000, 0x5000, 0x1234]) {
  addToUI(`NR=0x${nr.toString(16)}`, [s(0xD1A1, nr)]);
}
// 非数值 value 应被忽略
addToUI('非数值 value 被忽略', [{ id: 0xD192, name: '', bytes: new Uint8Array(0), value: 'x' }]);

// ── 5. 常量表固化 ───────────────────────────────────────────────────────
const constants = {
  PRESET_DEFAULTS: DEFAULTS,
  NR_ENCODE: fk.NR_ENCODE,
};

const golden = {
  _meta: {
    generator: 'tool/gen_ptp_golden.mjs',
    source: 'FilmKit v0.3.0 src/profile/preset-translate.ts + enums.ts (MIT, Copyright (c) 2026 eggricesoy)',
    note: '由原始 TS 编译后在真实输入上生成，供 Dart 移植版差分比对。勿手工编辑。',
    uiToPresetCount: uiToPresetCases.length,
    presetToUICount: presetToUICases.length,
  },
  constants,
  // base 的原始字节必须一并存下来 —— 未知寄存器的回退依赖它，
  // 若在测试里另行构造，就成了「输入悄悄漂移、测试却仍通过」。
  baseProps: BASE_PROPS.map((p) => ({ id: p.id, bytes: Array.from(p.bytes) })),
  uiToPreset: uiToPresetCases,
  presetToUI: presetToUICases,
};

mkdirSync(OUT_DIR, { recursive: true });
const outFile = join(OUT_DIR, 'ptp_preset.json');
writeFileSync(outFile, JSON.stringify(golden, null, 1), 'utf8');

console.log('✅ PTP 黄金文件已生成:', outFile);
console.log('   UI→寄存器 :', uiToPresetCases.length, '例');
console.log('   寄存器→UI :', presetToUICases.length, '例');
console.log('   文件大小  :', (Buffer.byteLength(JSON.stringify(golden)) / 1024).toFixed(0) + 'KB');
