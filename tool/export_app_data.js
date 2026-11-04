#!/usr/bin/env node
/** 小程序已核验静态配方 → APP资产。先校验全部输入，再逐文件原子替换；不碰个人收录。
 * node tool/export_app_data.js [源项目] [输出目录] [--image-size-facts 补充尺寸JSON]
 */
'use strict';
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const assert = require('assert/strict');
const APP = path.resolve(__dirname, '..');
const TARGETS = [
  ['recipes.json', 'miniprogram/subpackages/detail/data/recipes.js'],
  ['recipes-lite.json', 'miniprogram/data/recipes-lite.js'],
  ['image-sizes.json', 'miniprogram/subpackages/detail/data/imageSizes.js'],
  ['mock-recipes.json', 'miniprogram/subpackages/detail/data/mockRecipes.js']
];
const digest = value => crypto.createHash('sha256').update(value).digest('hex');
function load(source, relative) {
  const file = path.join(source, relative);
  delete require.cache[require.resolve(file)];
  return require(file);
}
function requireThat(condition, message) { if (!condition) throw new Error(message); }
function imageReference(value) {
  if (typeof value !== 'string' || !value) return false;
  if (value.startsWith('https://')) {
    try { const u = new URL(value); return !!u.hostname && !u.username && !u.password; } catch (_) { return false; }
  }
  return !/^[\/\\]|[:\\?#]/.test(value) && !value.split('/').some(part => part === '.' || part === '..' || !part);
}
function build(source, factsPath) {
  const full = load(source, TARGETS[0][1]);
  const lite = load(source, TARGETS[1][1]);
  const originalSizes = load(source, TARGETS[2][1]);
  const mocks = load(source, TARGETS[3][1]).MOCK_RECIPES;
  requireThat(full.meta?.schemaVersion === 2 && full.meta.scope === 'unmodified-still-photo-X-T-and-GFX', '源数据必须是已核验常规X-T/GFX schemaVersion=2');
  requireThat(Array.isArray(full.recipes) && full.recipes.length === full.meta.count, '全量库与meta.count不一致');
  requireThat(Array.isArray(lite.recipes) && lite.recipes.length === full.recipes.length, 'full/lite条数不一致');
  const byId = new Map();
  for (const r of full.recipes) {
    requireThat(typeof r.id === 'string' && r.id && !byId.has(r.id), '全量库ID缺失/重复');
    byId.set(r.id, r);
    requireThat(typeof r.params?.['Film Simulation'] === 'string' && r.params['Film Simulation'].trim(), `${r.id}缺Film Simulation`);
    requireThat(r.sourceFacts?.canonicalUrl === r.url && /^[a-f0-9]{64}$/.test(r.sourceFacts?.sha256 || ''), `${r.id}缺来源指纹`);
    requireThat(Number.isInteger(r.sourceFacts.variant) && r.sourceFacts.variant >= 1 && r.sourceFacts.variant <= r.sourceFacts.variantCount, `${r.id}variant无效`);
    requireThat(r.cameraCompatibility?.requiresReview === true && r.cameraCompatibility.basis?.length > 0, `${r.id}缺兼容复核依据`);
    requireThat(r.models.length > 0 && r.models.every(m => /^(?:X-T[0-9]{1,3}(?: II| III)?|GFX(?:50S|50R|100 II|100S II|100RF))$/.test(m)), `${r.id}超出X-T/GFX范围`);
    requireThat(!/infrared|full[ -]spectrum|extended[ -]spectrum|video recipes|exr[ -]cmos/i.test(r.title+' '+r.url+' '+r.category), `${r.id}混入特殊/视频配方`);
    requireThat(Array.isArray(r.images) && r.images.length <= 3 && r.images.every(imageReference), `${r.id}图片引用非法`);
    requireThat(!('body' in r), `${r.id}不得打包正文`);
  }
  const variants = new Set(full.recipes.map(r => r.url+'#'+r.sourceFacts.variant));
  requireThat(variants.size === full.recipes.length, '同源variant重复');
  const seenLite = new Set();
  for (const r of lite.recipes) {
    const f = byId.get(r.id);
    requireThat(f && !seenLite.has(r.id), 'lite ID缺失/重复'); seenLite.add(r.id);
    for (const key of ['title','titleZh','category','models','tags']) assert.deepEqual(r[key], f[key], `${r.id}的${key}未与full对齐`);
    requireThat(r.coverRel === (f.images[0] || ''), `${r.id}封面未与full对齐`);
  }
  requireThat(lite.meta.count === full.meta.count && lite.meta.snapshot === full.meta.snapshot, 'lite元信息未与full对齐');
  const sizeInput = JSON.parse(fs.readFileSync(factsPath, 'utf8'));
  requireThat(Array.isArray(sizeInput.facts), '补充尺寸必须有facts数组');
  const sizes = { ...originalSizes };
  const usedFacts = [];
  const byUrl = new Map(full.recipes.map(r => [r.url, r]));
  for (const fact of sizeInput.facts) {
    const article = byUrl.get(fact.articleUrl);
    requireThat(article?.sourceFacts.sha256 === fact.htmlSha256 && article.images.includes(fact.url), '补充尺寸来源HTML指纹/图片引用不匹配');
    requireThat(Number.isInteger(fact.width) && fact.width > 0 && Number.isInteger(fact.height) && fact.height > 0, '补充尺寸非法');
    if (sizes[fact.url]) assert.deepEqual(sizes[fact.url], [fact.width, fact.height], '尺寸事实冲突');
    else { sizes[fact.url] = [fact.width, fact.height]; usedFacts.push(fact); }
  }
  requireThat(lite.recipes.every(r => !r.coverRel || Array.isArray(sizes[r.coverRel])), '封面尺寸缺失；请提供有来源依据的尺寸补充');
  requireThat(Array.isArray(mocks), 'MOCK_RECIPES缺失');
  const payloads = new Map([
    ['recipes.json', full], ['recipes-lite.json', lite], ['image-sizes.json', sizes], ['mock-recipes.json', mocks]
  ]);
  // 保留来源快照和历史ID；展示规则独立派生，避免清理卡片破坏已有收藏参数。
  const grouped = new Map();
  for (const r of full.recipes) {
    if (!grouped.has(r.url)) grouped.set(r.url, []);
    grouped.get(r.url).push(r);
  }
  requireThat([...grouped.values()].every(rows => rows.filter(r => r.sourceFacts.variant === 1).length === 1), '每个来源必须有唯一第一套参数');
  const selected = full.recipes.filter(r => r.sourceFacts.variant === 1);
  const hidden = full.recipes.filter(r => r.sourceFacts.variant !== 1);
  const selection = {
    rule: 'first-source-variant-v1', sourceCount: full.recipes.length, count: selected.length,
    selectedIds: selected.map(r => r.id), hiddenIds: hidden.map(r => r.id),
    titleOverrides: Object.fromEntries(selected.filter(r => /新配方（7 篇）/.test(r.titleZh))
      .map(r => [r.id, r.titleZh.replace('新配方（7 篇）', '（标准版）').replace(/\s+（/, '（')])),
    groups: [...grouped].filter(([,rows]) => rows.length > 1).map(([url,rows]) => ({
      url, keptId: rows.find(r => r.sourceFacts.variant === 1).id,
      hiddenIds: rows.filter(r => r.sourceFacts.variant !== 1).map(r => r.id),
    })),
  };
  payloads.set('recipe-selection.json', selection);
  const buffers = new Map([...payloads].map(([name, payload]) => [name, Buffer.from(JSON.stringify(payload))]));
  const files = TARGETS.map(([name, relative]) => ({file:name, source:relative,
    sourceBytes:fs.statSync(path.join(source,relative)).size, outputBytes:buffers.get(name).length,
    count:name.startsWith('recipes')?payloads.get(name).recipes.length:name==='image-sizes.json'?Object.keys(sizes).length:mocks.length,
    sha256:digest(buffers.get(name))}));
  files.push({file:'recipe-selection.json', generator:'tool/export_app_data.js',
    outputBytes:buffers.get('recipe-selection.json').length, count:selected.length,
    sha256:digest(buffers.get('recipe-selection.json'))});
  const manifest = {
    generator:'tool/export_app_data.js', snapshot:full.meta.snapshot,
    source:{project:'微信小程序「胶片配方顾问」',recipeSource:full.meta.source,recipeSnapshot:full.meta.snapshot,schemaVersion:full.meta.schemaVersion,scope:full.meta.scope},
    files,
    facets:{categories:[...new Set(lite.recipes.map(r=>r.category))].sort(),models:[...new Set(lite.recipes.flatMap(r=>r.models))].sort(),tags:[...new Set(lite.recipes.flatMap(r=>r.tags))].sort()},
    imageSizes:{sourceCount:Object.keys(originalSizes).length,supplementalCount:usedFacts.length,supplementInput:'tool/fxw_image_sizes.json',facts:usedFacts},
    selection:{rule:selection.rule,sourceCount:full.recipes.length,count:selected.length,hiddenCount:hidden.length},
    checks:['full/lite/meta一致','ID/variant不重复','Film Simulation完整','常规X-T/GFX范围','来源与兼容依据保留','图片引用/封面尺寸完整','无正文'],
    allPassed:true,
    note:'来源快照与小程序源逐字段一致；列表每篇只展示第一套参数，其余ID仅供历史收藏详情。不改个人收录、收藏或相机写入状态。'
  };
  buffers.set('manifest.json', Buffer.from(JSON.stringify(manifest)));
  return buffers;
}
function exportData(source, out, factsPath) {
  // build在创建/替换目标文件前完成全部验证，失败不会破坏现有资产。
  const buffers = build(source, factsPath);
  fs.mkdirSync(path.dirname(out), {recursive:true});
  const staging = fs.mkdtempSync(path.join(path.dirname(out), '.recipe-export-'));
  try {
    for (const [name, buffer] of buffers) fs.writeFileSync(path.join(staging,name), buffer);
    fs.mkdirSync(out,{recursive:true});
    for (const [name, buffer] of buffers) {
      const destination = path.join(out,name);
      if (fs.existsSync(destination) && fs.readFileSync(destination).equals(buffer)) continue;
      fs.renameSync(path.join(staging,name),destination);
    }
  } finally { fs.rmSync(staging,{recursive:true,force:true}); }
  return [...buffers].map(([name,buffer])=>({file:name,bytes:buffer.length,sha256:digest(buffer)}));
}
if (require.main === module) {
  try {
    const args=process.argv.slice(2); const pos=[];let facts=path.join(__dirname,'fxw_image_sizes.json');
    for(let i=0;i<args.length;i++){if(args[i]==='--image-size-facts'){requireThat(args[i+1], '缺少尺寸补充路径');facts=path.resolve(args[++i]);}else pos.push(args[i]);}
    const source=path.resolve(pos[0] || path.join(APP,'..','微信小程序大赛。'));
    const out=path.resolve(pos[1] || path.join(APP,'assets/data'));
    const files=exportData(source,out,facts);
    console.log(JSON.stringify({source,out,files},null,2));
  } catch(error) { console.error('导出失败，未通过输入校验或文件写入：',error.message);process.exitCode=1; }
}
module.exports={build,exportData};
