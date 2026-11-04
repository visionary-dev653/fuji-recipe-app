/// 配方参数「为什么」解释工具。
///
/// 逐行移植自小程序 `miniprogram/subpackages/detail/utils/recipeExplain.js`（S3，零耦合）。
/// 依据 `docs/02 完整参数系统·关键机制`（DR-ISO 绑定、WB SHIFT 色彩个性、负值阴影=抬黑位等）。
///
/// ⚠️ **适用范围（移植时最容易踩的坑）**：
/// 本文件的 key 是**引擎驼峰风格**（`filmSimulation` / `dynamicRange` / `wbShift`…），
/// 只适用于「引擎六层模式」的配方。配方库那 358 条的 params 用的是**展示风格 key**
/// （`"Dynamic Range"` / `"White Balance"`），拿 [groupParams] 去处理会得到 **0 组** ——
/// 这不是 bug，是源实现的真实行为，已在差分测试中固化。
/// 库内配方请改用 `library_view.dart` 的 `toLibraryView().paramList`。
library;

/// 参数分组（docs/02 推荐卡输出顺序：胶片模拟 → 白平衡+漂移 → 色调曲线 → DR → 颗粒 → 曝光/镜头）。
const List<({String key, String name, List<String> keys})> paramGroups = [
  (key: 'foundation', name: '色彩地基', keys: ['filmSimulation']),
  (key: 'whiteBalance', name: '白平衡', keys: ['whiteBalance', 'wbShift']),
  (key: 'toneCurve', name: '影调', keys: ['toneCurve']),
  (key: 'dynamicRange', name: '曝光范围', keys: ['dynamicRange']),
  (
    key: 'grain',
    name: '质感',
    keys: [
      'grain', 'colorChromeEffect', 'colorChromeFxBlue', 'color',
      'clarity', 'sharpening', 'noiseReduction',
    ]
  ),
  (
    key: 'shooting',
    name: '拍摄',
    keys: ['exposure', 'iso', 'exposureCompensation', 'shot']
  ),
];

/// 全参数扁平顺序，由 [paramGroups] 依序展开。
final List<String> paramOrder = [
  for (final g in paramGroups) ...g.keys,
];

int orderIndex(String key) {
  final i = paramOrder.indexOf(key);
  return i == -1 ? 999 : i;
}

/// 参数条目：`key` + `label` + `value`。
///
/// 源实现的 `params` 兼容两种形态：引擎配方是数组 `[{key,label,value}]`，
/// 配方库/云收录是对象映射 `{'Dynamic Range':'DR400'}`。见 [toParamEntries]。
class ParamEntry {
  const ParamEntry({required this.key, required this.label, required this.value});

  final String key;
  final String label;
  final Object? value;

  String get valueText => value == null ? '' : '$value';
}

/// 把两种形态的 params 归一为 [ParamEntry] 列表。
///
/// 源实现注释里点名的风险：对象形态若直接走 `params.filter` 会抛 TypeError。
List<ParamEntry> toParamEntries(Object? params) {
  if (params is List) {
    return params
        .whereType<Map>()
        .where((p) => p['key'] != null)
        .map((p) => ParamEntry(
              key: '${p['key']}',
              label: '${p['label'] ?? p['key']}',
              value: p['value'],
            ))
        .toList(growable: false);
  }
  if (params is Map) {
    return params.entries
        .map((e) => ParamEntry(key: '${e.key}', label: '${e.key}', value: e.value))
        .toList(growable: false);
  }
  return const [];
}

/// `key + value` → 一句「为什么」。
String explainParam(String key, Object? value) {
  final v = value == null ? '' : '$value';
  switch (key) {
    case 'filmSimulation':
      return '胶片模拟是整条配方的色彩地基，决定色调、对比与色相基调；其余参数围绕它做微调。';
    case 'whiteBalance':
      final kMatch = RegExp(r'K\s*[0-9]+').firstMatch(v);
      if (kMatch != null) {
        return '白平衡用固定 K 值（${kMatch[0]}）：数值越低色温越冷、越高越暖，用于锁定现场色彩倾向。';
      }
      return '白平衡决定整体色温倾向：自动·氛围优先会保留现场暖光，日光/K 值用于固定色温，避免画面整体偏色。';
    case 'wbShift':
      return '白平衡漂移是配方色彩个性的主要来源：R/B 微调可中和偏色（如 R+ 暖化肤色）、或强化特定氛围（如 B+ 冷调）。';
    case 'toneCurve':
      return '色调曲线控制高光与阴影：负值阴影会抬起黑位（「褪色/低光」感的本质），负值高光压住亮部更稳。';
    case 'dynamicRange':
      if (v.contains('DR400')) {
        return 'DR400 最保高光、也会抬中间调，代价是 ISO 必须 ≥640；适合高光极易溢出的场景。';
      }
      if (v.contains('DR200')) {
        return 'DR200 平衡高光与中间调，ISO 需 ≥320；适合逆光、反光等既有高光又有主体欠曝的场景。';
      }
      return 'DR100 不抬中间调、最低 ISO 只需 200，适合光线充足、需要最干净影调的场景。';
    case 'grain':
      if (v.contains('粗')) {
        return '粗颗粒强化银盐质感与年代感，适合复古/黑白题材；弱颗粒则更干净通透。';
      }
      return '颗粒效果分为粗糙度（强、弱、关）和尺寸（大、小）；两项分别设置，不能把弱当作小。旧机型可能没有尺寸选项。';
    case 'exposure':
    case 'exposureCompensation':
      if (v.startsWith('+')) {
        return '正曝光补偿提亮整体：主要用于逆光、背光主体欠曝时救回主体亮度。';
      }
      if (v.startsWith('-')) {
        return '负曝光补偿压住整体亮度：用于雪地、水面等强反光场景，防止高光溢出。';
      }
      return '曝光补偿 0 EV 表示交给相机测光；光线正常时最稳妥，避免过度干预。';
    case 'iso':
      return '感光度决定画质基线：ISO 越低画面越干净，暗光/夜景再按需提升；DR200/DR400 分别要求 ISO≥320/640，联动校正时本参数会同步。';
    case 'shot':
      return '光圈定景深（人像大光圈虚化、风光小光圈锐利），快门定动态凝固，ISO 保曝光并满足 DR 的 ISO 下限。';
    case 'colorChromeEffect':
      return '色彩效果（X-T4 口径）/彩色效果（GFX 口径）增强中间调的色彩深度与饱和度，弱提亮·增强质感，强更厚重；不适合大光比夜景。';
    case 'colorChromeFxBlue':
      return '彩色FX蓝色只影响天空、水面等蓝色调区域，弱/强可让蓝色更深沉；部分机型不支持此参数。';
    case 'color':
      return '色彩（饱和度）整体微调颜色浓郁度：正值更鲜艳，负值更淡雅，通常配合胶片模拟做边缘微调。';
    case 'clarity':
      return '清晰度影响局部反差的轮廓感：正值更锐利硬朗，负值会降低反差、更适合柔和肤质或雾感画面。';
    case 'sharpening':
      return '锐度控制边缘强化强度：风光/街拍可正向，人像建议 0 或负向避免皮肤纹理过锐。';
    case 'noiseReduction':
      return '高ISO降噪对暗部噪点做平滑处理：高 ISO 场景适当正向，需要保留细节时不可过量。';
    default:
      return '该参数用于完成当前场景的配方微调，具体数值可在相机内按需调整。';
  }
}

/// `recipe.params` → `{key: explain}`（展示层直接查表，Flutter 侧同理）。
Map<String, String> buildExplainMap(Object? params) {
  final map = <String, String>{};
  for (final p in toParamEntries(params)) {
    map[p.key] = explainParam(p.key, p.value);
  }
  return map;
}

/// 分组后的参数，用于详情页分区展示。
class ParamGroup {
  const ParamGroup({required this.name, required this.items});

  final String name;
  final List<ParamEntry> items;
}

/// `recipe.params` → 按 docs/02 顺序分组（只返回非空分组）。
///
/// ⚠️ 只认引擎驼峰 key。传入配方库的展示风格 params 会返回**空列表**，属预期行为。
List<ParamGroup> groupParams(Object? params) {
  final entries = toParamEntries(params);
  final groups = <ParamGroup>[];
  for (final g in paramGroups) {
    final items = entries.where((p) => g.keys.contains(p.key)).toList();
    // 同组内 key 的 orderIndex 必然互不相同（g.keys 均来自 PARAM_ORDER），
    // 因此这里不依赖 Dart sort 的稳定性。
    items.sort((a, b) => orderIndex(a.key).compareTo(orderIndex(b.key)));
    if (items.isNotEmpty) {
      groups.add(ParamGroup(name: g.name, items: items));
    }
  }
  return groups;
}
