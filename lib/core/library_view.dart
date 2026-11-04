/// 配方库条目 → 详情页展示结构。
///
/// 逐行移植自小程序 `miniprogram/subpackages/detail/utils/libraryView.js`（S6-3，纯函数）。
/// 这是**配方库模式详情页的主力路径** —— 358 条库内配方的参数名/参数值/分类都在这里中文化。
///
/// ⚠️ 与 [recipe_explain] 的分工（移植时最容易搞错的一点）：
///   - 库内配方（本文件）：params 是**展示风格 key**（`"Dynamic Range"`、`"White Balance"`），
///     走 [toLibraryView] 的 `paramList`。
///   - 引擎配方：[recipe_explain] 的 `groupParams` 才适用，它认的是**驼峰 key**
///     （`dynamicRange`）。拿它去处理库内配方会得到 **0 组**（已在差分测试中固化）。
///
/// 忠实性由 `test/library_view_golden_test.dart` 对原始 JS 输出做差分比对保证，
/// 因此本文件刻意保留了一些源实现里"看起来像 bug"的行为（见各处的 ⚠️ 注释）。
library;

import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import 'grain_menu.dart';
import 'ptp/param_keys.dart';

/// 配方库参数展示顺序（富士相机菜单习惯；未列出的键按原顺序放最后）。
const List<String> libParamOrder = [
  'Film Simulation',
  'Dynamic Range',
  'D-Range Priority',
  'D Range Priority',
  'Dynamic Range Priority',
  'Highlight',
  'Shadow',
  'Color',
  'Color Chrome Effect',
  'Color Chrome FX Blue',
  'Color Chrome Effect Blue',
  'Grain Effect',
  'Grain',
  'Grain Size',
  'Noise Reduction',
  'High ISO NR',
  'Sharpening',
  'Sharpness',
  'Clarity',
  'White Balance',
  'ISO',
  'Exposure Compensation',
  'Toning',
  'Interframe NR',
  'Monochromatic Color',
  'Filters',
  'Flash',
  'Image Quality',
  'Aspect Ratio',
];

/// 参数名：数据键 → 富士官方中文菜单术语（docs/02 6.1）。
const Map<String, String> paramLabelsCn = {
  'Film Simulation': '胶片模拟',
  'Dynamic Range': '动态范围',
  'D-Range Priority': 'D范围优先级',
  'D Range Priority': 'D范围优先级',
  'Dynamic Range Priority': 'D范围优先级',
  'Highlight': '高光色调',
  'Shadow': '阴影色调',
  // ⚠️ 官方中文菜单是「色彩」，不是「颜色」。
  //    源实现 libraryView.js 这里写的是 '颜色'，与它自己的
  //    docs/02《富士领域知识》第 142 行（`| Color | 色彩 | 官方 |`）矛盾 ——
  //    是源实现的一处笔误，差分测试忠实照搬了过来。
  //    用户对照机身菜单发现后修正：显示层用官方术语「色彩」。
  'Color': '色彩',
  'Color Chrome Effect': '色彩效果',
  'Color Chrome FX Blue': '彩色FX蓝色',
  'Color Chrome Effect Blue': '彩色FX蓝色',
  'Grain Effect': '颗粒效果',
  'Grain': '颗粒效果',
  'Grain Size': '颗粒尺寸',
  'Noise Reduction': '高ISO降噪',
  'High ISO NR': '高ISO降噪',
  'Sharpening': '锐度',
  'Sharpness': '锐度',
  'Clarity': '清晰度',
  'Smooth Skin Effect': '光滑皮肤效果',
  'Lens': '镜头',
  'White Balance': '白平衡',
  'ISO': '感光度',
  'Exposure Compensation': '曝光补偿',
  'Toning': '调色',
  'Interframe NR': '帧间降噪',
  'Monochromatic Color': '单色调',
  'Filters': '滤镜',
  'Flash': '闪光灯',
  'Image Quality': '图像质量',
  'Aspect Ratio': '纵横比',
};

/// 分类：英文 → 中文。
const Map<String, String> categoryCn = {
  'Bayer Recipes': 'Bayer 配方',
  'EXR-CMOS Recipes': 'EXR-CMOS 配方',
  'Full Spectrum Recipes': '全光谱配方',
  'GFX Recipes': 'GFX 中画幅配方',
  'Video Recipes': '视频配方',
  'X-Trans I Recipes': 'X-Trans I 配方',
  'X-Trans II Recipes': 'X-Trans II 配方',
  'X-Trans III Recipes': 'X-Trans III 配方',
  'X-Trans IV Recipes': 'X-Trans IV 配方',
  'X-Trans V Recipes': 'X-Trans V 配方',
};

/// 通用档位词 → 中文（值中文化用）。顺序与源实现一致，**顺序会影响结果**。
const Map<String, String> enCn = {
  'Off': '关',
  'Weak': '弱',
  'Strong': '强',
  'Small': '小',
  'Large': '大',
  'Auto': '自动',
  'Standard': '标准',
  'Normal': '标准',
  'STD': '标准',
  'Mid': '中',
  'Medium': '中',
  'Medium-Soft': '中柔',
  'Medium-Hard': '中硬',
  'Medium-Low': '中低',
  'Medium-High': '中高',
  'Hard': '硬',
  'Soft': '柔',
  'Light': '轻',
  'Low': '低',
  'High': '高',
  'Neutral': '中性',
  'typically': '通常',
  'N/A': '无此档',
};

/// 白平衡预设 → 中文（富士菜单口径）。
const Map<String, String> wbCn = {
  'Auto': '自动',
  'Daylight': '日光',
  'Fluorescent 1': '荧光灯1',
  'Fluorescent 2': '荧光灯2',
  'Fluorescent 3': '荧光灯3',
  'Incandescent': '白炽灯',
  'Underwater': '水下',
  'Shade': '阴天',
  'Custom': '自定义',
  'Kelvin': '色温',
};

/// 详情页参数条目。
class LibraryParamEntry {
  const LibraryParamEntry({
    required this.key,
    required this.label,
    required this.value,
  });

  /// 原始数据键，如 `Dynamic Range`。
  final String key;

  /// 中文菜单术语。
  final String label;

  /// 中文化后的参数值。
  final String value;

  Map<String, dynamic> toJson() => {'key': key, 'label': label, 'value': value};
}

/// 配方库条目的详情页展示结构。
class LibraryView {
  const LibraryView({
    required this.id,
    required this.title,
    required this.titleZh,
    required this.category,
    required this.date,
    required this.url,
    required this.models,
    required this.tags,
    required this.images,
    required this.paramList,
    required this.source,
  });

  final String id;
  final String title;
  final String titleZh;

  /// 已中文化的分类。
  final String category;
  final String date;
  final String url;

  /// 机型已 join 为 ` / ` 分隔的字符串（未标注时为空串）。
  final String models;
  final List<String> tags;
  final List<String> images;
  final List<LibraryParamEntry> paramList;
  final String source;
}

/// 清除原始数据里 Markdown 加粗等残留（Fuji X Weekly 原文携带）。
String cleanRaw(Object? v) {
  return (v == null ? '' : '$v')
      .replaceAll(RegExp('[*_]{2,}'), '')
      .replaceAll(RegExp('[\u0022\u201c\u201d]'), '')
      .replaceAll(RegExp('[\u00a0\u200b]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// 通用英文词 → 中文替换（括号档位/说明）。
///
/// ⚠️ 源实现里 `Medium` 排在 `Medium-Soft` 之前，而 `\bMedium\b` 能匹配到
/// `Medium-Soft` 的前半段，因此 `Medium-Soft` 那条规则实际**永远不生效**。
/// 这属于源实现的既有行为，移植时保留（差分测试会覆盖）。
String zhCommon(String v) {
  var out = v;
  out = out.replaceAllMapped(RegExp(r'\(([^)]*)\)'), (m) {
    final all = m[0]!;
    final inner = m[1]!;
    // 纯数值/符号的括号原样保留，不翻译
    if (RegExp(r'^[\d.+\-\s]*$').hasMatch(inner)) return all;
    final zhInner = inner
        .replaceAll(RegExp(r'N/A', caseSensitive: false), '无此档')
        .replaceAll(RegExp(r'\bOff\b', caseSensitive: false), '关')
        .replaceAll(RegExp(r'\bWeak\b', caseSensitive: false), '弱')
        .replaceAll(RegExp(r'\bStrong\b', caseSensitive: false), '强')
        .replaceAll(RegExp(r'\bSmall\b', caseSensitive: false), '小')
        .replaceAll(RegExp(r'\bLarge\b', caseSensitive: false), '大')
        .replaceAll(RegExp(r'\bAuto\b', caseSensitive: false), '自动')
        .replaceAll(RegExp(r'\btypically\b', caseSensitive: false), '通常')
        .replaceAll(RegExp(r'\bStandard\b', caseSensitive: false), '标准')
        .replaceAll(RegExp(r'\bNormal\b', caseSensitive: false), '标准')
        .replaceAll(RegExp(r'\bSTD\b', caseSensitive: false), '标准')
        .replaceAll(RegExp(r'\bMid\b', caseSensitive: false), '中')
        .replaceAll(RegExp(r'\bMedium\b', caseSensitive: false), '中')
        .replaceAll(RegExp(r'\bMedium-Soft\b', caseSensitive: false), '中柔')
        .replaceAll(RegExp(r'\bMedium-Hard\b', caseSensitive: false), '中硬')
        .replaceAll(RegExp(r'\bMedium-Low\b', caseSensitive: false), '中低')
        .replaceAll(RegExp(r'\bMedium-High\b', caseSensitive: false), '中高')
        .replaceAll(RegExp(r'\bHard\b', caseSensitive: false), '硬')
        .replaceAll(RegExp(r'\bSoft\b', caseSensitive: false), '柔')
        .replaceAll(RegExp(r'\bLight\b', caseSensitive: false), '轻')
        .replaceAll(RegExp(r'\bLow\b', caseSensitive: false), '低')
        .replaceAll(RegExp(r'\bHigh\b', caseSensitive: false), '高')
        .replaceAll(RegExp(r'\bNeutral\b', caseSensitive: false), '中性')
        .replaceAll(RegExp(r'\bwarm\b', caseSensitive: false), '暖调')
        .replaceAll(RegExp(r'\bcool\b', caseSensitive: false), '冷调');
    return '(${zhInner.isEmpty ? inner : zhInner})';
  });
  // 非括号的独立档位词
  enCn.forEach((en, zh) {
    out = out.replaceAll(RegExp('\\b$en\\b', caseSensitive: false), zh);
  });
  return out;
}

/// 白平衡值：Auto/Daylight… + 色温 + R/B 漂移。
String zhWhiteBalance(String v) {
  var out = cleanRaw(v);
  wbCn.forEach((en, zh) {
    out = out.replaceAll(RegExp('\\b$en\\b', caseSensitive: false), zh);
  });
  // 4200K, -2 Red & -5 Blue → 4200K，红 -2 · 蓝 -5
  out = out
      .replaceAll(RegExp(r'\s*\(R/CY\)\s*', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'\s*\(B/Ye\)\s*', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'\s*&\s*'), ' ')
      .replaceAll(RegExp(r'\s*,\s*'), '，')
      .replaceAllMapped(
        RegExp(r'([+-]?\d+)\s*Red\s*', caseSensitive: false),
        (m) => '红 ${m[1]} ',
      )
      .replaceAllMapped(
        RegExp(r'([+-]?\d+)\s*Blue\s*', caseSensitive: false),
        (m) => '蓝 ${m[1]} ',
      )
      .replaceAllMapped(
        RegExp(r'红\s*([+-]?\d+)\s*蓝\s*([+-]?\d+)'),
        (m) => '红 ${m[1]} · 蓝 ${m[2]}',
      )
      .replaceAll(RegExp('[，,]+'), '，')
      .replaceAll(RegExp(r'\s*·\s*'), ' · ')
      .replaceAll(RegExp(r'[，,]\s*$'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return out;
}

/// 曝光补偿：-1/3 to +1/3 (typically) → -1/3 至 +1/3 EV（通常）。
String zhExposure(String v) {
  var out = cleanRaw(v);
  out = out
      .replaceAll(RegExp(r'\bto\b', caseSensitive: false), '至')
      .replaceAll(RegExp(r'\(typically\)', caseSensitive: false), '（通常）');
  if (!RegExp('EV', caseSensitive: false).hasMatch(out)) out += ' EV';
  out = out
      .replaceAllMapped(RegExp(r'\([^)]*\)'), (m) => _globalZhBracket(m[0]!))
      .replaceAll(RegExp(r'（通常）\s*EV\s*$'), 'EV（通常）');
  return out.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// 单色/调色：WC +2 MG 0 / +1 (warm)。
String zhToning(String v) {
  var out = cleanRaw(v);
  out = out
      .replaceAll(RegExp(r'\bWC\b', caseSensitive: false), '暖冷')
      .replaceAll(RegExp(r'\bMG\b', caseSensitive: false), '品红')
      .replaceAll(RegExp(r'\bWarm\b', caseSensitive: false), '暖调')
      .replaceAll(RegExp(r'\bCold\b', caseSensitive: false), '冷调')
      .replaceAll(RegExp(r'\bOff\b', caseSensitive: false), '关')
      .replaceAllMapped(RegExp(r'\([^)]*\)'), (m) => _globalZhBracket(m[0]!))
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return out;
}

String _globalZhBracket(String m) {
  final inner = m.replaceAll(RegExp('[()]'), '');
  return '（${enCn[inner] ?? inner}）';
}

/// 滤镜：品牌保留，颜色/功能词译。
String zhFilters(String v) {
  final out = cleanRaw(v);
  return out
      .replaceAll(RegExp(r'\bIR Chrome\b', caseSensitive: false), '红外铬镜')
      .replaceAll(RegExp(r'\bYellow-Green\b', caseSensitive: false), '黄绿')
      .replaceAll(RegExp(r'\bYellow\b', caseSensitive: false), '黄')
      .replaceAll(RegExp(r'\bGreen\b', caseSensitive: false), '绿')
      .replaceAll(RegExp(r'\bBlue\b', caseSensitive: false), '蓝')
      .replaceAll(RegExp(r'\bOrange\b', caseSensitive: false), '橙')
      .replaceAll(RegExp(r'\bRed\b', caseSensitive: false), '红')
      .replaceAll(RegExp(r'\s*&\s*'), ' · ')
      .replaceAll(RegExp(r',\s*'), ' · ')
      .replaceAll(RegExp(r'·+\s*'), '· ')
      .replaceAll(RegExp(r'·+\s*·+'), ' · ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// 参数值中文化（保留数值、官方功能名、品牌名）。
String formatParamValue(String key, Object? value) {
  if (value == null || value == '') return '';
  var v = cleanRaw(value);
  if (v.isEmpty) return '';
  switch (key) {
    case 'White Balance':
      return zhWhiteBalance(v);
    case 'ISO':
      v = v
          .replaceAllMapped(
            RegExp(
              r'\bAuto\s*,?\s*(up\s+to\s+)?(ISO)?\s*(\d+)',
              caseSensitive: false,
            ),
            (m) => '自动，最高 ISO ${m[3]}',
          )
          .replaceAllMapped(
            RegExp(r'\bup\s+to\s+(ISO\s*)?(\d+)', caseSensitive: false),
            (m) => '最高 ISO ${m[2]}',
          )
          .replaceAll(RegExp(r'\bAuto\b', caseSensitive: false), '自动');
      return v;
    case 'Exposure Compensation':
      return zhExposure(v);
    case 'Toning':
    case 'Monochromatic Color':
      return zhToning(v);
    case 'Filters':
      return zhFilters(v);
    case 'Dynamic Range':
      v = v
          .replaceAllMapped(
            RegExp(
              r'\bD-Range Priority\s*(Auto|Strong|Weak)\b',
              caseSensitive: false,
            ),
            (m) => '范围优先·${m[1]}',
          )
          .replaceAll(
            RegExp(r'\bDR-P Strong\b', caseSensitive: false),
            '范围优先·强',
          );
      return v;
    case 'Grain Effect':
    case 'Grain':
      return parseGrainMenu(v, defaultMissingSize: true)?.menuText ?? v;
    case 'D-Range Priority':
    case 'D Range Priority':
    case 'Dynamic Range Priority':
      return globalCommon(dRangePriorityOption(v) ?? v);
    case 'Color Chrome Effect':
    case 'Color Chrome FX Blue':
    case 'Color Chrome Effect Blue':
      return globalCommon(v);
    case 'Film Simulation':
      return v; // 官方功能名保留
    default:
      final converted = globalCommon(v);
      return converted.isEmpty ? v : converted;
  }
}

/// 通用值清理（formatParamValue 的 default / 颗粒类分支）。
String globalCommon(String v) {
  final out = v
      .replaceAll(RegExp(r'\bN/A(?:\([^)]*\))?\b', caseSensitive: false), '无此档')
      .replaceAll(RegExp(r'\bOff\b', caseSensitive: false), '关')
      .replaceAll(RegExp(r'\bWeak\b', caseSensitive: false), '弱')
      .replaceAll(RegExp(r'\bStrong\b', caseSensitive: false), '强')
      .replaceAll(RegExp(r'\bSmall\b', caseSensitive: false), '小')
      .replaceAll(RegExp(r'\bLarge\b', caseSensitive: false), '大')
      .replaceAll(RegExp(r'\bAuto\b', caseSensitive: false), '自动')
      .replaceAll(RegExp(r'\btypically\b', caseSensitive: false), '通常')
      .replaceAll(RegExp(r'\bStandard\b', caseSensitive: false), '标准')
      .replaceAll(RegExp(r'\bNormal\b', caseSensitive: false), '标准')
      .replaceAll(RegExp(r'\bSTD\b', caseSensitive: false), '标准')
      .replaceAll(RegExp(r'\bMid\b', caseSensitive: false), '中')
      .replaceAll(RegExp(r'\bMedium\b', caseSensitive: false), '中')
      .replaceAll(RegExp(r'\bMedium-Soft\b', caseSensitive: false), '中柔')
      .replaceAll(RegExp(r'\bMedium-Hard\b', caseSensitive: false), '中硬')
      .replaceAll(RegExp(r'\bMedium-Low\b', caseSensitive: false), '中低')
      .replaceAll(RegExp(r'\bMedium-High\b', caseSensitive: false), '中高')
      .replaceAll(RegExp(r'\bHard\b', caseSensitive: false), '硬')
      .replaceAll(RegExp(r'\bSoft\b', caseSensitive: false), '柔')
      .replaceAll(RegExp(r'\bLow\b', caseSensitive: false), '低')
      .replaceAll(RegExp(r'\bHigh\b', caseSensitive: false), '高')
      .replaceAll(RegExp(r'\bNeutral\b', caseSensitive: false), '中性')
      .replaceAll(RegExp(r'\bwarm\b', caseSensitive: false), '暖')
      .replaceAll(RegExp(r'\bcool\b', caseSensitive: false), '冷')
      .replaceAll(RegExp(r'[,;]\s*$'), '')
      .replaceAll(RegExp('[—–-]{2,}'), '–')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return out;
}

/// 原站HTTPS引用原样保留；云相对路径仅在显式配置bucket时组装fileID。
/// 运行时的云图解析仍由cloud_images负责，无bucket时返回空串供占位显示。
String buildImageUrl(String rel, {String? cloudEnvId, String? cloudBucket}) {
  if (rel.startsWith('https://')) {
    final uri = Uri.tryParse(rel);
    return uri != null &&
            uri.hasAuthority &&
            uri.host.isNotEmpty &&
            uri.userInfo.isEmpty
        ? rel
        : '';
  }
  if (rel.isEmpty || cloudBucket == null || cloudBucket.isEmpty) return '';
  return 'cloud://${cloudEnvId ?? ''}.$cloudBucket/$rel';
}

/// 配方库条目 → 详情页展示结构。
///
/// [rawParams] 是原始 `params` 对象映射（如 `{'Dynamic Range': 'DR400'}`）。
LibraryView toLibraryView({
  required String id,
  String title = '',
  String titleZh = '',
  String category = '',
  String date = '',
  String url = '',
  List<String> models = const [],
  List<String> tags = const [],
  List<String> images = const [],
  Map<String, Object?> rawParams = const {},
  String? sourceName,
}) {
  final entries = _menuPresentationParams(rawParams);
  final hasSeparateGrainSize = entries.any(
    (e) => canonicalParamKey(e.key) == ParamKeys.grainSize,
  );

  // ⚠️ 源实现用的是 JS Array.sort（规范保证稳定）。Dart 的 List.sort **不保证稳定**，
  //    而这里未列入 LIB_PARAM_ORDER 的键全部并列 999 分，其相对顺序必须保持
  //    params 的原始插入顺序。因此显式带上原始下标做稳定排序，避免依赖算法实现。
  final indexed = <MapEntry<int, MapEntry<String, Object?>>>[
    for (var i = 0; i < entries.length; i++) MapEntry(i, entries[i]),
  ];
  indexed.sort((a, b) {
    int rank(String k) {
      final i = libParamOrder.indexOf(k);
      return i == -1 ? 999 : i;
    }

    final byRank = rank(a.value.key).compareTo(rank(b.value.key));
    return byRank != 0 ? byRank : a.key.compareTo(b.key);
  });

  final paramList = indexed
      .map((e) {
        final key = e.value.key;
        final grainKey = canonicalParamKey(key);
        final isGrain = grainKey == ParamKeys.grainEffect;
        final isSize = grainKey == ParamKeys.grainSize;
        return LibraryParamEntry(
          key: key,
          label: paramLabelsCn[isGrain || isSize ? grainKey : key] ?? key,
          // 明确给出但未能合并的尺寸仍在下一行展示，不能把它伪装成缺失并补小。
          value: isGrain && hasSeparateGrainSize
              ? parseGrainMenu(cleanRaw(e.value.value))?.menuText ??
                    cleanRaw(e.value.value)
              : formatParamValue(
                  isGrain ? ParamKeys.grainEffect : key,
                  e.value.value,
                ),
        );
      })
      .toList(growable: false);

  return LibraryView(
    id: id,
    title: titleZh.isNotEmpty ? titleZh : title,
    titleZh: titleZh.isNotEmpty ? titleZh : title,
    category: categoryCn[category] ?? category,
    date: date,
    url: url,
    models: models.join(' / '),
    tags: tags,
    images: images.map((rel) => buildImageUrl(rel)).toList(growable: false),
    paramList: paramList,
    source: sourceName ?? 'Fuji X Weekly 配方社区',
  );
}

/// 只处理本轮明确的菜单语义：颗粒粗糙度/尺寸、误放在DR字段的范围优先级。
/// 其余字段保留原键和插入顺序，不将显示需求写回配方原始事实。
List<MapEntry<String, Object?>> _menuPresentationParams(
  Map<String, Object?> raw,
) {
  final grains = raw.entries
      .where(
        (e) => const {
          ParamKeys.grainEffect,
          ParamKeys.grainSize,
        }.contains(canonicalParamKey(e.key)),
      )
      .toList();
  final canMergeGrain =
      grains
              .where((e) => canonicalParamKey(e.key) == ParamKeys.grainEffect)
              .length <=
          1 &&
      grains
              .where((e) => canonicalParamKey(e.key) == ParamKeys.grainSize)
              .length <=
          1;
  final normalizedGrain = canMergeGrain
      ? canonicalizeParams(Map.fromEntries(grains))
      : const <String, Object?>{};
  final result = <MapEntry<String, Object?>>[];
  var grainInserted = false;
  for (final entry in raw.entries) {
    final key = canonicalParamKey(entry.key);
    if (canMergeGrain &&
        (key == ParamKeys.grainEffect || key == ParamKeys.grainSize)) {
      if (grainInserted) continue;
      grainInserted = true;
      if (normalizedGrain.containsKey(ParamKeys.grainEffect)) {
        final displayKey = grains.any((e) => e.key == 'Grain')
            ? 'Grain'
            : ParamKeys.grainEffect;
        result.add(
          MapEntry(displayKey, normalizedGrain[ParamKeys.grainEffect]),
        );
      }
      if (normalizedGrain.containsKey(ParamKeys.grainSize)) {
        result.add(
          MapEntry(ParamKeys.grainSize, normalizedGrain[ParamKeys.grainSize]),
        );
      }
    } else if (key == ParamKeys.dynamicRange &&
        dRangePriorityOption(entry.value) != null) {
      result.add(MapEntry(ParamKeys.dRangePriority, entry.value));
    } else {
      result.add(entry);
    }
  }
  return result;
}

/// 从内置资产加载全部配方库展示结构。
///
/// 供详情页与差分测试使用；列表页仍走轻量索引，不调用本函数。
Future<List<LibraryView>> loadLibraryViewsFromAsset({
  String assetPath = 'assets/data/recipes.json',
}) async {
  final raw = jsonDecode(
    await rootBundle.loadString(assetPath),
  ) as Map<String, dynamic>;
  final list = raw['recipes'] as List<dynamic>? ?? const [];
  return list
      .whereType<Map<String, dynamic>>()
      .map((r) {
        final params = <String, Object?>{};
        final rawParams = r['params'];
        if (rawParams is Map) {
          rawParams.forEach((k, v) => params['$k'] = v);
        }
        return toLibraryView(
          id: r['id'] as String? ?? '',
          title: r['title'] as String? ?? '',
          titleZh: r['titleZh'] as String? ?? '',
          category: r['category'] as String? ?? '',
          date: r['date'] as String? ?? '',
          url: r['url'] as String? ?? '',
          models:
              (r['models'] as List?)?.whereType<String>().toList() ?? const [],
          tags: (r['tags'] as List?)?.whereType<String>().toList() ?? const [],
          images:
              (r['images'] as List?)?.whereType<String>().toList() ?? const [],
          rawParams: params,
        );
      })
      .toList(growable: false);
}
