#!/usr/bin/env node
/**
 * 收藏逻辑「黄金文件」生成器
 *
 * 直接 require 源仓库的 `utils/favorites.js`（零依赖 CommonJS），
 * 在一批输入上跑出结果并固化，供 Dart 移植版做差分比对。
 *
 * ⚠️ 只读源仓库。输出写到本工程 test/golden/。
 *
 * 用法：node tool/gen_favorites_golden.js
 */

const fs = require('fs');
const path = require('path');

const SRC = '/Users/xingchen/Documents/微信小程序大赛。/miniprogram/utils/favorites.js';
const RECIPES = path.join(__dirname, '..', 'assets', 'data', 'recipes-lite.json');
const OUT_DIR = path.join(__dirname, '..', 'test', 'golden');

const fav = require(SRC);
const recipes = JSON.parse(fs.readFileSync(RECIPES, 'utf8')).recipes;
const byId = new Map(recipes.map((r) => [r.id, r]));

const golden = {
  _meta: {
    generator: 'tool/gen_favorites_golden.js',
    source: 'miniprogram/utils/favorites.js（S6-5 纯函数，无 wx 依赖）',
    note: '由原始 JS 生成，供 Dart 移植版差分比对。勿手工编辑。',
  },
  cases: {},
};

// ── normalizeList ───────────────────────────────────────────────────────
golden.cases.normalizeList = [
  { name: '空数组', input: [] },
  { name: '非数组', input: null },
  { name: '非数组(对象)', input: { a: 1 } },
  { name: '缺 id 的条目被丢弃', input: [{ type: 'library' }, { id: 'x', type: 'library' }] },
  { name: 'null 元素被丢弃', input: [null, { id: 'y', type: 'engine' }] },
  {
    name: 'library 条目保留 type/savedAt/recipe/snap',
    input: [{ id: 'a', type: 'library', savedAt: 123, recipe: null, snap: { titleZh: 'T' } }],
  },
  {
    name: 'engine 条目保留 recipe',
    input: [{ id: 'b', type: 'engine', savedAt: 456, recipe: { id: 'b', name: 'N' }, snap: null }],
  },
  {
    name: '★ 旧结构（无 type）→ 视为 engine 且整条即 recipe，savedAt 归零',
    input: [{ id: 'old', name: '旧配方' }],
  },
  {
    name: 'savedAt 非法 → 归零',
    input: [{ id: 'c', type: 'library', savedAt: 'abc' }, { id: 'd', type: 'library', savedAt: null }],
  },
  {
    name: '未知 type → 走旧结构分支',
    input: [{ id: 'e', type: 'weird', name: 'X' }],
  },
  {
    name: 'snap/recipe 缺省 → null',
    input: [{ id: 'f', type: 'library' }],
  },
].map((c) => ({ ...c, out: fav.normalizeList(c.input) }));

// ── buildSnapshot ───────────────────────────────────────────────────────
golden.cases.buildSnapshot = [
  { name: 'null', input: null },
  { name: '非对象', input: 'x' },
  {
    name: '只取白名单字段',
    input: {
      id: 'z', titleZh: '中文名', title: 'EN', name: 'N', coverRel: 'p/c.jpg',
      category: 'C', filmSimulation: 'Provia', models: ['X-T5'],
      无关字段: '不该出现', params: { a: 1 },
    },
  },
  {
    name: 'models 截断到 8 个',
    input: { id: 'z', titleZh: 'T', models: ['a','b','c','d','e','f','g','h','i','j'] },
  },
  {
    name: '★ coverRel 缺失时用 images[0] 兜底',
    input: { id: 'z', titleZh: 'T', images: ['recipes/x/y.jpg', 'second.jpg'] },
  },
  {
    name: 'coverRel 已存在则不覆盖',
    input: { id: 'z', coverRel: 'keep.jpg', images: ['other.jpg'] },
  },
  {
    name: '无可渲染字段 → null（不写空对象占位）',
    input: { id: 'z' },
  },
  {
    name: 'null 值字段不写入快照',
    input: { id: 'z', titleZh: null, title: '', coverRel: null },
  },
].map((c) => ({ ...c, out: fav.buildSnapshot(c.input) }));

// ── toCardFields ────────────────────────────────────────────────────────
golden.cases.toCardFields = [
  { name: 'null recipe', recipe: null, id: 'abc' },
  { name: 'titleZh 优先', recipe: { titleZh: '中', title: 'EN', name: 'N' }, id: 'i' },
  { name: '退到 title', recipe: { title: 'EN', name: 'N' }, id: 'i' },
  { name: '退到 name', recipe: { name: 'N' }, id: 'i' },
  { name: '退到 id', recipe: {}, id: 'i' },
  { name: 'models 数组 join', recipe: { titleZh: '中', models: ['A', 'B'] }, id: 'i' },
  { name: 'models 字符串', recipe: { titleZh: '中', models: 'X-T5' }, id: 'i' },
  { name: '退到 category', recipe: { titleZh: '中', category: 'C' }, id: 'i' },
  { name: '退到 filmSimulation', recipe: { titleZh: '中', filmSimulation: 'Provia' }, id: 'i' },
  { name: '全空 → 通用', recipe: { titleZh: '中' }, id: 'i' },
].map((c) => ({ ...c, out: fav.toCardFields(c.recipe, c.id) }));

// ── hasId ───────────────────────────────────────────────────────────────
golden.cases.hasId = [
  { name: '命中', raw: [{ id: 'a', type: 'library' }], id: 'a' },
  { name: '未命中', raw: [{ id: 'a', type: 'library' }], id: 'b' },
  { name: '空', raw: [], id: 'a' },
  { name: '旧结构也算命中', raw: [{ id: 'old' }], id: 'old' },
].map((c) => ({ ...c, out: fav.hasId(c.raw, c.id) }));

// ── addEntry ────────────────────────────────────────────────────────────
golden.cases.addEntry = [
  {
    name: '新增 library 条目（不带 recipe）',
    raw: [], id: 'a', type: 'library', recipe: null, savedAt: 111, snap: { titleZh: 'T' },
  },
  {
    name: '新增 engine 条目（带 recipe）',
    raw: [], id: 'b', type: 'engine', recipe: { id: 'b', name: 'N' }, savedAt: 222, snap: null,
  },
  {
    name: '★ 重复收藏 → added=false 且列表不变',
    raw: [{ id: 'a', type: 'library', savedAt: 1 }],
    id: 'a', type: 'library', recipe: null, savedAt: 999, snap: null,
  },
  {
    name: 'library 不带 snap → 条目里没有 snap 字段',
    raw: [], id: 'c', type: 'library', recipe: null, savedAt: 333, snap: null,
  },
  // 注意：不再包含「savedAt 为空 → 用 Date.now()」的用例 ——
  // 那个输出依赖运行时刻，无法做确定性差分比对。
].map((c) => {
  const out = fav.addEntry(c.raw, c.id, c.type, c.recipe, c.savedAt, c.snap);
  return {
    name: c.name, raw: c.raw, id: c.id, type: c.type,
    recipe: c.recipe, snap: c.snap, savedAt: c.savedAt, out,
  };
});

// ── removeByIds ─────────────────────────────────────────────────────────
golden.cases.removeByIds = [
  { name: '删单个', raw: [{ id: 'a' }, { id: 'b' }], ids: ['a'] },
  { name: '删多个', raw: [{ id: 'a' }, { id: 'b' }, { id: 'c' }], ids: ['a', 'c'] },
  { name: 'ids 为空 → 原样（但会归一化）', raw: [{ id: 'a', type: 'library' }], ids: [] },
  { name: 'ids 为 null', raw: [{ id: 'a', type: 'library' }], ids: null },
  { name: '删不存在的 id', raw: [{ id: 'a' }], ids: ['zzz'] },
].map((c) => ({ ...c, out: fav.removeByIds(c.raw, c.ids) }));

// ── resolveList（核心：三级取数 + staleIds）────────────────────────────
const libId = recipes[0].id;
const lib = byId.get(libId);
const libId2 = recipes[1].id;

const resolveCases = [
  {
    name: '库配方走静态索引',
    raw: [{ id: libId, type: 'library', savedAt: 10 }],
  },
  {
    name: '引擎配方走存下的 recipe',
    raw: [{ id: 'eng-1', type: 'engine', savedAt: 20, recipe: { id: 'eng-1', name: 'E' } }],
  },
  {
    name: '★ 云收录配方（不在索引）走 snap 快照 —— 绝不能判为失效',
    raw: [{ id: 'cur-abc', type: 'library', savedAt: 30, snap: { titleZh: '云收录', coverRel: 'c.jpg' } }],
  },
  {
    name: '★ 三者皆无 → staleIds（但不得据此删除）',
    raw: [{ id: 'ghost', type: 'library', savedAt: 40 }],
  },
  {
    name: '★ 混合：索引 + snap + stale 同时存在',
    raw: [
      { id: libId, type: 'library', savedAt: 1 },
      { id: 'cur-x', type: 'library', savedAt: 2, snap: { titleZh: 'S' } },
      { id: 'ghost', type: 'library', savedAt: 3 },
      { id: libId2, type: 'library', savedAt: 4 },
    ],
  },
  {
    name: '★ 按 savedAt 倒序',
    raw: [
      { id: libId, type: 'library', savedAt: 100 },
      { id: libId2, type: 'library', savedAt: 300 },
    ],
  },
  {
    name: '空列表',
    raw: [],
  },
  {
    name: '旧结构（整条即 recipe）也能渲染',
    raw: [{ id: 'old-1', name: '旧收藏' }],
  },
  {
    name: '★ 索引缺失时退到存下的 recipe（library 类型）',
    raw: [{ id: 'lib-gone', type: 'library', savedAt: 5, recipe: { id: 'lib-gone', name: 'R' } }],
  },
];
golden.cases.resolveList = resolveCases.map((c) => {
  const out = fav.resolveList(c.raw, recipes);
  return { name: c.name, raw: c.raw, out };
});

golden.cases.clearList = [{ name: '清空 → 空数组', out: fav.clearList() }];

// ── 真实数据规模（供 Dart 侧断言）──────────────────────────────────────
golden.meta = { recipeCount: recipes.length, firstLibId: libId, secondLibId: libId2 };

fs.mkdirSync(OUT_DIR, { recursive: true });
const outFile = path.join(OUT_DIR, 'favorites.json');
fs.writeFileSync(outFile, JSON.stringify(golden, null, 1), 'utf8');

const total = Object.values(golden.cases).reduce((s, a) => s + a.length, 0);
console.log('✅ 收藏逻辑黄金文件已生成:', outFile);
console.log('   用例总数:', total);
Object.entries(golden.cases).forEach(([k, v]) => console.log(`   ${k.padEnd(16)} ${v.length}`));
console.log('   文件大小:', (fs.statSync(outFile).size / 1024).toFixed(0) + 'KB');
