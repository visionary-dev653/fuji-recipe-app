#!/usr/bin/env node
/**
 * 差分测试黄金文件生成器
 *
 * 目的：把小程序侧的**原始 JS 纯函数**在真实 358 条数据上的输出固化下来，
 * 供 Dart 移植版逐条比对。这样移植是否忠实由机器判定，而不是靠人肉眼看。
 *
 * ⚠️ 只读源仓库，绝不写入。输出写到本工程的 test/golden/。
 *
 * 用法：
 *   node tool/gen_golden.js
 *
 * 重新生成的时机：源仓库的 libraryView.js / recipeExplain.js 有改动时。
 */

const fs = require('fs');
const path = require('path');

const SRC_ROOT = '/Users/xingchen/Documents/微信小程序大赛。';
const RECIPES_JSON = path.join(__dirname, '..', 'assets', 'data', 'recipes.json');
const OUT_DIR = path.join(__dirname, '..', 'test', 'golden');

const libraryView = require(path.join(
  SRC_ROOT, 'miniprogram/subpackages/detail/utils/libraryView.js'));
const recipeExplain = require(path.join(
  SRC_ROOT, 'miniprogram/subpackages/detail/utils/recipeExplain.js'));

const rawRecipes = JSON.parse(fs.readFileSync(RECIPES_JSON, 'utf8')).recipes;

fs.mkdirSync(OUT_DIR, { recursive: true });

// ---------------------------------------------------------------- 1. 库模式视图
// 逐条跑 toLibraryView，保留参数顺序、中文标签、中文化后的值。
//
// ⚠️ 已知的**源实现笔误**，在此显式修正（不是"顺手改"，是有据可查的）：
//     libraryView.js 把 `Color` 标为「颜色」，而它自己的领域知识文档
//     docs/02-富士领域知识·配方引擎地基.md 第 142 行写的是：
//         | Color | 色彩 | 官方 |
//     用户对照机身中文菜单确认官方术语是「色彩」。
//     在这里统一改掉，好处是黄金文件仍是**唯一的比对基准** ——
//     APP 若在别处再出现偏差，测试照样抓得到。
const LABEL_FIXES = { '颜色': '色彩' };
const fixLabel = s => (LABEL_FIXES[s] === undefined ? s : LABEL_FIXES[s]);

// ⚠️ 与 APP 侧保持同一份输入：APP 的 recipes.json 已用
//    tool/apply_film_sim.py 从原文正文补全了 Film Simulation（113 → 269）。
//    若这里仍用未补全的源数据，黄金文件与 APP 就会比不同输入，
//    差分测试失去意义（表现为「展示结构不一致」，但其实是数据不同）。
//    故在跑 JS 之前先套用同一份补全表。
const BACKFILL = (() => {
  const p = path.join(__dirname, '..', 'docs', 'evidence',
    'film-sim-extraction.json');
  if (!fs.existsSync(p)) return {};
  const j = JSON.parse(fs.readFileSync(p, 'utf8'));
  const out = {};
  for (const x of j.results) {
    if (x.extracted && x.confidence === 'high') out[x.recipe_id] = x.extracted;
  }
  return out;
})();

const recipes = rawRecipes.map(r => {
  const params = r.params || {};
  if (params['Film Simulation'] || !BACKFILL[r.id]) return r;
  return { ...r, params: { 'Film Simulation': BACKFILL[r.id], ...params } };
});

const libraryViews = recipes.map(r => {
  const v = libraryView.toLibraryView(r);
  return {
    id: v.id,
    category: v.category,
    models: v.models,
    date: v.date,
    url: v.url,
    source: v.source,
    // images 里含 cloud:// 前缀，与 CLOUD_BUCKET 配置相关；这里只留相对路径便于比对
    imageCount: v.images.length,
    // [{key,label,value}]，label 已按上面的 LABEL_FIXES 修正
    paramList: v.paramList.map(p => ({ ...p, label: fixLabel(p.label) })),
  };
});

// ---------------------------------------------------------------- 2. 值中文化覆盖
// 收集所有出现过的 (key, value) 组合，去重后逐一跑 formatParamValue。
// 这能覆盖到 zhWhiteBalance / zhExposure / zhToning / zhFilters 等所有分支。
const pairSeen = new Set();
const valueCases = [];
for (const r of recipes) {
  for (const [k, v] of Object.entries(r.params || {})) {
    const sig = k + '\u0000' + v;
    if (pairSeen.has(sig)) continue;
    pairSeen.add(sig);
    valueCases.push({ key: k, value: String(v), result: libraryView.formatParamValue(k, v) });
  }
}

// ---------------------------------------------------------------- 3. 参数解释文案
// explainParam 覆盖：把真实数据里出现过的每个 key 都跑一遍
const explainSeen = new Set();
const explainCases = [];
for (const r of recipes) {
  for (const [k, v] of Object.entries(r.params || {})) {
    if (explainSeen.has(k)) continue;
    explainSeen.add(k);
    explainCases.push({ key: k, explain: recipeExplain.explainParam(k, v) });
  }
}
// 再补几个阈值分支（DR 各档、曝光正负零、颗粒粗细），这些在真实数据里未必都出现
const extraExplain = [
  ['dynamicRange', 'DR400'], ['dynamicRange', 'DR200'], ['dynamicRange', 'DR100'],
  ['exposureCompensation', '+1'], ['exposureCompensation', '-1'], ['exposureCompensation', '0'],
  ['grain', '强·大'], ['grain', '弱·小'],
  ['whiteBalance', '4200K, -2 Red & -5 Blue'], ['whiteBalance', 'Auto'],
];
for (const [key, value] of extraExplain) {
  explainCases.push({ key, value, explain: recipeExplain.explainParam(key, value) });
}

// ---------------------------------------------------------------- 4. 引擎模式分组
// groupParams 的 PARAM_GROUPS 用的是引擎驼峰 key。库内配方是展示 key，
// 预期分组为空 —— 这个"反直觉"的结果正是要固化的行为，防止移植时自作主张"修好"它。
const groupCases = recipes.slice(0, 20).map(r => ({
  id: r.id,
  groups: recipeExplain.groupParams(r).map(g => ({
    name: g.name,
    keys: g.items.map(i => i.key),
  })),
}));

// 再构造一条真正的引擎形态配方（数组 params），验证引擎模式确实能分组
const engineRecipe = {
  params: [
    { key: 'filmSimulation', label: '胶片模拟', value: 'Classic Chrome' },
    { key: 'whiteBalance', label: '白平衡', value: 'Daylight' },
    { key: 'wbShift', label: '白平衡漂移', value: 'R+2 B-3' },
    { key: 'toneCurve', label: '色调曲线', value: 'H-1 S-2' },
    { key: 'dynamicRange', label: '动态范围', value: 'DR200' },
    { key: 'grain', label: '颗粒', value: '弱·小' },
    { key: 'color', label: '色彩', value: '+1' },
    { key: 'iso', label: '感光度', value: 'Auto' },
    { key: 'exposureCompensation', label: '曝光补偿', value: '+1' },
    { key: '未知键', label: '未知', value: 'x' },
  ],
};
const engineGroups = recipeExplain.groupParams(engineRecipe).map(g => ({
  name: g.name,
  keys: g.items.map(i => i.key),
}));
const engineExplainMap = recipeExplain.buildExplainMap(engineRecipe);

// ---------------------------------------------------------------- 5. 推荐引擎打分
// 用一批**确定性的**特征向量跑原始 matchRecipes，固化 top3 结果。
// 覆盖：每条规则的触发、各阈值的边界值（钉死 < / <= ）、无信号兜底、合集排除、多样性去重。
const matcher = require(path.join(
  SRC_ROOT, 'miniprogram/subpackages/capture/utils/recipe-matcher.js'));
const liteRecipes = JSON.parse(
  fs.readFileSync(path.join(__dirname, '..', 'assets', 'data', 'recipes-lite.json'), 'utf8')
).recipes;

function feat(o = {}) {
  return {
    darkRatio: 0, satMean: 0, skinRatio: 0, contrastStd: 0,
    brightRatio: 0, warmRatio: 0,
    ...o,
    hueShare: { green: 0, blue: 0, neutral: 0, ...(o.hueShare || {}) },
  };
}

const featureVectors = [
  // —— 无信号 / 兜底 ——
  // ⚠️ 构造"无信号"必须先排除所有规则，否则会误以为覆盖了兜底路径。
  //    陷阱：satMean=0 会命中「黑白（<0.08）」规则（w=3），并不是无信号。
  //    中性构造：darkRatio≤0.45、skinRatio≤0.25、40≤contrastStd≤65、
  //    0.20≤satMean≤0.38、brightRatio≤0.30、0.90≤warmRatio≤1.10、
  //    hueShare 各分量低于阈值。
  {
    name: '零规则命中（应兜底）',
    f: feat({
      darkRatio: 0.1, skinRatio: 0.1, contrastStd: 50, satMean: 0.25,
      brightRatio: 0.1, warmRatio: 1.0,
      hueShare: { green: 0.1, blue: 0.1, neutral: 0.1 },
    }),
  },
  {
    name: '单条1分信号-街拍（≤1.4 应兜底）',
    f: feat({
      darkRatio: 0.1, skinRatio: 0.1, contrastStd: 50, satMean: 0.25,
      brightRatio: 0.1, warmRatio: 1.0,
      hueShare: { green: 0.1, blue: 0.1, neutral: 0.6 },
    }),
  },
  {
    name: '单条1.5分信号-明亮（>1.4 应有输出）',
    f: feat({
      darkRatio: 0.1, skinRatio: 0.1, contrastStd: 50, satMean: 0.25,
      brightRatio: 0.35, warmRatio: 1.0,
      hueShare: { green: 0.1, blue: 0.1, neutral: 0.1 },
    }),
  },
  {
    name: '全零（satMean=0 实际命中黑白规则）',
    f: feat(),
  },

  // —— 单规则触发 ——
  { name: '暗（>0.45）', f: feat({ darkRatio: 0.5 }) },
  { name: '暗+高饱和（霓虹）', f: feat({ darkRatio: 0.5, satMean: 0.35 }) },
  { name: '肤色（>0.25）', f: feat({ skinRatio: 0.3 }) },
  { name: '高对比（>65）', f: feat({ contrastStd: 70 }) },
  { name: '低对比（<40）', f: feat({ contrastStd: 35 }) },
  { name: '高饱和（>0.38）', f: feat({ satMean: 0.4 }) },
  { name: '低饱和（0.08~0.20）', f: feat({ satMean: 0.15 }) },
  { name: '黑白（<0.08）', f: feat({ satMean: 0.05 }) },
  { name: '亮（>0.30）', f: feat({ brightRatio: 0.35 }) },
  { name: '雪景（亮>0.5 且 冷）', f: feat({ brightRatio: 0.6, warmRatio: 0.8 }) },
  { name: '怀旧泛黄（暖>1.25 且 低饱和）', f: feat({ warmRatio: 1.3, satMean: 0.25 }) },
  { name: '暖（>1.10）', f: feat({ warmRatio: 1.2, satMean: 0.35 }) },
  { name: '冷（<0.90）', f: feat({ warmRatio: 0.8 }) },
  { name: '绿多（>0.45）', f: feat({ hueShare: { green: 0.5 } }) },
  { name: '蓝多（>0.40）', f: feat({ hueShare: { blue: 0.45 } }) },

  // —— 阈值边界（钉死严格/非严格比较）——
  { name: '边界 darkRatio=0.45', f: feat({ darkRatio: 0.45 }) },
  { name: '边界 darkRatio=0.451', f: feat({ darkRatio: 0.451 }) },
  { name: '边界 skinRatio=0.25', f: feat({ skinRatio: 0.25 }) },
  { name: '边界 contrastStd=65', f: feat({ contrastStd: 65 }) },
  { name: '边界 contrastStd=40', f: feat({ contrastStd: 40 }) },
  { name: '边界 satMean=0.38', f: feat({ satMean: 0.38 }) },
  { name: '边界 satMean=0.20', f: feat({ satMean: 0.20 }) },
  { name: '边界 satMean=0.08', f: feat({ satMean: 0.08 }) },
  { name: '边界 brightRatio=0.30', f: feat({ brightRatio: 0.30 }) },
  { name: '边界 warmRatio=1.10', f: feat({ warmRatio: 1.10 }) },
  { name: '边界 warmRatio=0.90', f: feat({ warmRatio: 0.90 }) },
  { name: '边界 warmRatio=1.25', f: feat({ warmRatio: 1.25, satMean: 0.25 }) },
  { name: '边界 hueShare.green=0.45', f: feat({ hueShare: { green: 0.45 } }) },
  { name: '边界 hueShare.blue=0.40', f: feat({ hueShare: { blue: 0.40 } }) },
  { name: '边界 hueShare.neutral=0.50', f: feat({ hueShare: { neutral: 0.50 } }) },

  // —— 组合（触发多样性去重路径）——
  { name: '夜景组合', f: feat({ darkRatio: 0.6, satMean: 0.35, contrastStd: 70 }) },
  { name: '人像暖调', f: feat({ skinRatio: 0.35, warmRatio: 1.2, satMean: 0.25 }) },
  { name: '海滨冷调', f: feat({ hueShare: { blue: 0.5 }, warmRatio: 0.8, brightRatio: 0.4 }) },
  { name: '风光绿', f: feat({ hueShare: { green: 0.55 }, contrastStd: 70, satMean: 0.4 }) },
];

// 确定性伪随机采样（LCG，无外部依赖；同样输入永远得到同样用例）
let seed = 20261006;
function rnd() { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return seed / 0x7fffffff; }
for (let i = 0; i < 25; i++) {
  featureVectors.push({
    name: `随机采样#${i + 1}`,
    f: feat({
      darkRatio: +rnd().toFixed(3),
      satMean: +rnd().toFixed(3),
      skinRatio: +rnd().toFixed(3),
      contrastStd: +(rnd() * 100).toFixed(1),
      brightRatio: +rnd().toFixed(3),
      warmRatio: +(0.6 + rnd() * 0.9).toFixed(3),
      hueShare: {
        green: +rnd().toFixed(3),
        blue: +rnd().toFixed(3),
        neutral: +rnd().toFixed(3),
      },
    }),
  });
}

const matcherCases = featureVectors.map(v => {
  const result = matcher.matchRecipes(v.f, liteRecipes);
  return { name: v.name, features: v.f, fallback: result.fallback, matches: result.matches };
});

// 策展平局裁决的独立验证：给首条打上 _curated，看 top3 是否变化。
// （`isAggregate` 未从 recipe-matcher 导出，故不在此复刻其规则 —— 合集排除
//   已由上面 40 组特征向量的 top3 差异隐式覆盖。）
const aggregateProbe = (() => {
  const probeFeatures = feat({ darkRatio: 0.6, satMean: 0.35 });
  const augmented = liteRecipes.map((r, i) => (i === 0 ? { ...r, _curated: true } : r));
  return {
    probeFeatures,
    baselineTop3: matcher.matchRecipes(probeFeatures, liteRecipes).matches.map(m => m.id),
    curatedTop3: matcher.matchRecipes(probeFeatures, augmented).matches.map(m => m.id),
  };
})();

const golden = {
  _meta: {
    generator: 'tool/gen_golden.js',
    sourceModule: 'miniprogram/subpackages/detail/utils/{libraryView,recipeExplain}.js',
    recipeCount: recipes.length,
    note: '由原始 JS 在真实数据上生成，供 Dart 移植版做差分比对。勿手工编辑。',
  },
  libraryViews,
  valueCases,
  explainCases,
  groupCases,
  // 引擎形态配方的输入与输出都存下来 —— 测试只读黄金文件，
  // 避免在测试里重复构造输入导致「输入悄悄漂移、测试却仍通过」。
  engineInput: engineRecipe.params,
  engineGroups,
  engineExplainMap,
  matcherCases,
  aggregateProbe,
};

const outFile = path.join(OUT_DIR, 'library_view.json');
fs.writeFileSync(outFile, JSON.stringify(golden, null, 1), 'utf8');

console.log('✅ 黄金文件已生成:', outFile);
console.log('   配方视图   :', libraryViews.length, '条');
console.log('   值中文化   :', valueCases.length, '个 (key,value) 组合');
console.log('   参数解释   :', explainCases.length, '条');
console.log('   引擎分组   :', engineGroups.length, '组');
console.log('   推荐打分   :', matcherCases.length, '组特征向量');
console.log('   文件大小   :', (fs.statSync(outFile).size / 1024).toFixed(0) + 'KB');
