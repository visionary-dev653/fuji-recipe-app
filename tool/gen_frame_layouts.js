#!/usr/bin/env node
/**
 * 把边框几何表从源仓库生成成 Dart 常量。
 *
 * 为什么生成而不手工转录：共 43 款（6 艺术 + 37 社交/拍立得）的几何数据，
 * 手工抄写必然出错，且源仓库一旦更新测量结果（例如窗口外接矩形重测）无法同步。
 * 生成成 Dart 常量而非 JSON 资产，是为了让测试能**同步**取用，不必走异步资源加载。
 *
 * ⚠️ 只读源仓库。输出 lib/core/frame_layouts.g.dart。
 *
 * 用法：node tool/gen_frame_layouts.js
 */

const fs = require('fs');
const path = require('path');

const ART = '/Users/xingchen/Documents/微信小程序大赛。/miniprogram/subpackages/capture/utils/artFrameLayouts.js';
const SOCIAL = '/Users/xingchen/Documents/微信小程序大赛。/miniprogram/subpackages/capture/utils/socialFrameLayouts.js';
const OUT = path.join(__dirname, '..', 'lib', 'core', 'frame_layouts.g.dart');

function dartLiteral(v, indent) {
  const pad = '  '.repeat(indent);
  if (v === null || v === undefined) return 'null';
  if (typeof v === 'number') return Number.isInteger(v) ? String(v) : String(v);
  if (typeof v === 'boolean') return String(v);
  if (typeof v === 'string') return "'" + v.split("'").join("\\'") + "'";

  if (Array.isArray(v)) {
    if (v.length === 0) return 'const <Object?>[]';
    const isNum = v.every((x) => typeof x === 'number');
    if (isNum) return '[' + v.join(', ') + ']';
    const isNumPairs = v.every(
      (x) => Array.isArray(x) && x.every((y) => typeof y === 'number')
    );
    if (isNumPairs) {
      const rows = v.map((x) => pad + '  [' + x.join(', ') + '],');
      return '[\n' + rows.join('\n') + '\n' + pad + ']';
    }
    const rows = v.map((x) => pad + '  ' + dartLiteral(x, indent + 1) + ',');
    return '[\n' + rows.join('\n') + '\n' + pad + ']';
  }

  const keys = Object.keys(v);
  if (keys.length === 0) return 'const <String, Object?>{}';
  const allScalar = keys.every((k) => typeof v[k] !== 'object' || v[k] === null);
  if (allScalar) {
    const parts = keys.map((k) => "'" + k + "': " + dartLiteral(v[k], 0));
    return '{' + parts.join(', ') + '}';
  }
  const rows = keys.map(
    (k) => pad + "  '" + k + "': " + dartLiteral(v[k], indent + 1) + ','
  );
  return '{\n' + rows.join('\n') + '\n' + pad + '}';
}

const art = require(ART);
const socialRaw = require(SOCIAL);
// socialFrameLayouts 直接导出对象本身
const social = socialRaw.layouts || socialRaw;

const header = `// GENERATED FILE — 不要手工编辑。
//
// 由 tool/gen_frame_layouts.js 从微信小程序仓库生成：
//   miniprogram/subpackages/capture/utils/artFrameLayouts.js     （6 款艺术边框）
//   miniprogram/subpackages/capture/utils/socialFrameLayouts.js  （37 款社交/拍立得）
//
// 生成成 Dart 常量而非 JSON 资产，是为了让测试能**同步**取用几何数据。
// 重新生成：node tool/gen_frame_layouts.js
//
// 几何含义见 lib/core/watermark.dart 的 buildArtFramePlan / buildSocialFramePlan。
library;

/// 艺术边框几何：key → \`{canvas:[w,h], win:{x,y,w,h,corner}, bg}\`。
const Map<String, Map<String, Object?>> artFrameLayouts = ${dartLiteral(art, 0)};

/// 社交/拍立得边框几何。三种 layoutMode（bands / fixed / float）字段不同，
/// 详见 lib/core/watermark.dart 的 buildSocialFramePlan。
const Map<String, Map<String, Object?>> socialFrameLayouts = ${dartLiteral(social, 0)};
`;

fs.writeFileSync(OUT, header, 'utf8');

console.log('✅ 已生成', OUT);
console.log('   art:', Object.keys(art).length, '款  social:', Object.keys(social).length, '款');
console.log('   文件大小:', (fs.statSync(OUT).size / 1024).toFixed(1) + 'KB');
