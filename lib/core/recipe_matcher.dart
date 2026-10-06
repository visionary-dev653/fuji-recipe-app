/// 画面特征 → 标签加权 → 库内配方打分（决策 22 · docs/02「三之二」）。
///
/// 逐行移植自小程序 `miniprogram/subpackages/capture/utils/recipe-matcher.js`（零微信耦合）。
/// 输出库内真实配方 top3，点击进「库模式」详情页。
/// 规则与阈值以 `docs/02「三之二」映射表` 为真源，本文件按表实现；调参后两处需同步。
///
/// 忠实性由 `test/recipe_matcher_golden_test.dart` 对原始 JS 输出做差分比对保证。
library;

import 'models.dart';

/// 单条 1.5 分信号（海滨/冷调/人像/Gold）视为有效输出；
/// ≤1.4（如单条街拍 1 分）视为无信号，走兜底。
const double fallbackScoreBar = 1.4;

/// 合集/索引类条目不进推荐池：单配方标签一般 ≤6，≥8 即合集
/// （一篇文挂多款配方的标签全集，会蹭任何特征的分）。
const int aggregateTagMin = 8;

/// 标题模式线（连发/合集/N 款/转盘设置——全库命中 6 条经人工复核均为合集类，零误伤）。
final RegExp aggregateTitle = RegExp('连发|合集|款新配方|\\d+\\s*款|转盘设置');

/// 色相占比。
class HueShare {
  const HueShare({this.green = 0, this.blue = 0, this.neutral = 0});

  final double green;
  final double blue;
  final double neutral;
}

/// 画面统计特征，由 `scene-analyzer` 产出。
class SceneFeatures {
  const SceneFeatures({
    this.darkRatio = 0,
    this.satMean = 0,
    this.skinRatio = 0,
    this.contrastStd = 0,
    this.brightRatio = 0,
    this.warmRatio = 0,
    this.hueShare = const HueShare(),
  });

  /// 暗部像素占比。
  final double darkRatio;

  /// 平均饱和度。
  final double satMean;

  /// 肤色像素占比。
  final double skinRatio;

  /// 对比度标准差。
  final double contrastStd;

  /// 亮部像素占比。
  final double brightRatio;

  /// 暖色比（>1 偏暖，<1 偏冷）。
  final double warmRatio;

  final HueShare hueShare;
}

/// 一条加权规则：特征满足 [when] 时，给 [tags] 各加 [w] 分。
class MatchRule {
  const MatchRule({required this.when, required this.tags, required this.w});

  final bool Function(SceneFeatures f) when;
  final List<String> tags;
  final double w;
}

/// 特征命中 → 标签加权规则表。
///
/// 阈值 2026-09-24 按 51 张收录样图实测分布标定（docs/02 三之二）。
/// **顺序与源实现一致**；虽然各规则彼此独立累加、顺序不影响结果，仍按原序保留便于对照。
final List<MatchRule> matchRules = [
  MatchRule(when: (f) => f.darkRatio > 0.45, tags: ['场景 · 夜景'], w: 4),
  MatchRule(when: (f) => f.darkRatio > 0.45 && f.satMean > 0.30, tags: ['风格 · 霓虹夜色'], w: 2),
  // 弱线索，防误判压低权重
  MatchRule(when: (f) => f.skinRatio > 0.25, tags: ['场景 · 人像'], w: 1.5),
  MatchRule(when: (f) => f.contrastStd > 65, tags: ['风格 · 高对比'], w: 2),
  MatchRule(when: (f) => f.contrastStd < 40, tags: ['风格 · 低对比'], w: 2),
  MatchRule(when: (f) => f.satMean > 0.38, tags: ['风格 · 高饱和'], w: 2),
  MatchRule(when: (f) => f.satMean < 0.20 && f.satMean >= 0.08, tags: ['风格 · 低饱和'], w: 2),
  MatchRule(
    when: (f) => f.satMean < 0.08,
    tags: ['胶片·富士 Acros', '胶片·柯达 Tri-X', '胶片·柯达 T-Max', '胶片·Ilford'],
    w: 3,
  ),
  MatchRule(when: (f) => f.brightRatio > 0.30, tags: ['风格 · 明亮'], w: 1.5),
  MatchRule(when: (f) => f.brightRatio > 0.5 && f.warmRatio < 0.95, tags: ['场景 · 雪景'], w: 2),
  MatchRule(when: (f) => f.warmRatio > 1.25 && f.satMean < 0.30, tags: ['风格 · 怀旧泛黄'], w: 2),
  MatchRule(when: (f) => f.warmRatio > 1.10, tags: ['胶片·柯达 Portra'], w: 1),
  MatchRule(when: (f) => f.warmRatio > 1.10, tags: ['胶片·柯达 Gold'], w: 1.5),
  // 冷调（样图实测：蓝调场景 warmRatio 0.68~0.92）
  MatchRule(when: (f) => f.warmRatio < 0.90, tags: ['胶片·富士 Reala'], w: 1.5),
  MatchRule(when: (f) => f.hueShare.green > 0.45, tags: ['胶片·富士 Velvia'], w: 1.5),
  MatchRule(when: (f) => f.hueShare.green > 0.45, tags: ['场景 · 风光'], w: 1),
  MatchRule(when: (f) => f.hueShare.green > 0.45, tags: ['场景 · 花卉'], w: 1),
  MatchRule(when: (f) => f.hueShare.blue > 0.40, tags: ['场景 · 海滨'], w: 2),
  MatchRule(when: (f) => f.hueShare.neutral > 0.50, tags: ['场景 · 街拍'], w: 1),
];

/// 是否为合集/索引类条目（不进推荐池，但**仍可搜索/浏览**）。
bool isAggregate(RecipeLite recipe) {
  final title = recipe.titleZh.isNotEmpty ? recipe.titleZh : recipe.title;
  // 策展收录条目豁免条数线（合并特征标签后单配方 tags 可达 8+，非合集）；
  // 标题模式线仍适用 —— 用户收录合集文时标题同样带「合集/N款」字样。
  if (recipe.curated) return aggregateTitle.hasMatch(title);
  return recipe.tags.length >= aggregateTagMin || aggregateTitle.hasMatch(title);
}

/// 汇总激活标签：标签 → 累计权重。
Map<String, double> collectTagWeights(SceneFeatures features) {
  final weights = <String, double>{};
  for (final rule in matchRules) {
    if (!rule.when(features)) continue;
    for (final tag in rule.tags) {
      weights[tag] = (weights[tag] ?? 0) + rule.w;
    }
  }
  return weights;
}

/// 提取展示用胶片系名：`胶片·富士 Provia` → `富士 Provia`。
String extractFilm(List<String> tags) {
  for (final t in tags) {
    if (t.startsWith('胶片·')) return t.substring(3);
  }
  return '';
}

/// 一条推荐结果。
class RecipeMatch {
  const RecipeMatch({
    required this.id,
    required this.titleZh,
    required this.film,
    required this.matchedTags,
    required this.score,
  });

  final String id;
  final String titleZh;
  final String film;
  final List<String> matchedTags;

  /// 保留一位小数（对应源实现的 `Math.round(score*10)/10`）。
  final double score;
}

/// 推荐结果。[fallback] 为 true 表示无有效信号，走的是通用性兜底。
class MatchResult {
  const MatchResult({required this.fallback, required this.matches});

  final bool fallback;
  final List<RecipeMatch> matches;
}

class _Scored {
  _Scored(this.recipe, this.score, this.matchedTags);

  final RecipeLite recipe;
  final double score;
  final List<String> matchedTags;
}

RecipeMatch _toMatch(RecipeLite recipe, double score, List<String> matchedTags) {
  return RecipeMatch(
    id: recipe.id,
    titleZh: recipe.titleZh.isNotEmpty
        ? recipe.titleZh
        : (recipe.title.isNotEmpty ? recipe.title : recipe.id),
    film: extractFilm(recipe.tags),
    matchedTags: matchedTags,
    // 源实现 Math.round（正数下与 Dart round() 一致）
    score: (score * 10).round() / 10,
  );
}

/// 主入口：按特征在库内打分，返回 top3。
///
/// 多样性策略（2026-09-24 评测驱动）：
/// ① 同分时命中标签多者优先（贴合度）；
/// ② top3 逐个选入时跳过「命中标签集与已选完全一致」的候选 —— 保证三条推荐的
///    「为什么推荐」各不相同；不足 3 条再从剩余候选按分补足。
MatchResult matchRecipes(SceneFeatures features, List<RecipeLite> recipes) {
  final tagWeights = collectTagWeights(features);

  final scored = <_Scored>[];
  for (final recipe in recipes) {
    var score = 0.0;
    final matchedTags = <String>[];
    for (final tag in recipe.tags) {
      final w = tagWeights[tag];
      if (w != null && w != 0) {
        score += w;
        matchedTags.add(tag);
      }
    }
    scored.add(_Scored(recipe, score, matchedTags));
  }

  // ⚠️ 源实现依赖 JS Array.sort 的**稳定性**来兜底「分数/收录/命中数全相同」的情形。
  //    Dart 的 List.sort 不保证稳定，因此这里显式带上原始下标做最终裁决，
  //    使排序结果与源实现逐条一致（差分测试覆盖）。
  final indexedPool = <MapEntry<int, _Scored>>[];
  for (var i = 0; i < scored.length; i++) {
    final s = scored[i];
    if (s.score > 0 && !isAggregate(s.recipe)) {
      indexedPool.add(MapEntry(i, s));
    }
  }
  // 平局裁决（2026-09-24 策展偏置）：总分相同时收录条目（curated）排前 ——
  // 不做分数加成，避免收录条目垄断 top3 牺牲多样性；收录条目仍须真的匹配画面。
  indexedPool.sort((a, b) {
    final byScore = b.value.score.compareTo(a.value.score);
    if (byScore != 0) return byScore;
    final byCurated =
        (b.value.recipe.curated ? 1 : 0) - (a.value.recipe.curated ? 1 : 0);
    if (byCurated != 0) return byCurated;
    final byTagCount =
        b.value.matchedTags.length.compareTo(a.value.matchedTags.length);
    if (byTagCount != 0) return byTagCount;
    return a.key.compareTo(b.key);
  });
  final pool = indexedPool.map((e) => e.value).toList(growable: false);

  if (pool.isEmpty || pool.first.score <= fallbackScoreBar) {
    return _fallbackPick(recipes);
  }

  // 主选：命中标签集互不重复
  final seenSets = <String>[];
  final matches = <_Scored>[];
  for (final cand in pool) {
    if (matches.length >= 3) break;
    final key = (cand.matchedTags.toList()..sort()).join('|');
    if (seenSets.contains(key)) continue;
    seenSets.add(key);
    matches.add(cand);
  }
  // 补足：剩余高分候选（含同标签集）
  for (final cand in pool) {
    if (matches.length >= 3) break;
    if (matches.contains(cand)) continue;
    matches.add(cand);
  }

  return MatchResult(
    fallback: false,
    matches: matches
        .map((s) => _toMatch(s.recipe, s.score, s.matchedTags))
        .toList(growable: false),
  );
}

/// 无有效信号兜底：通用性最高的标准配方（Provia 系优先、标签精简优先），
/// 稳定排序；合集条目同样排除。
MatchResult _fallbackPick(List<RecipeLite> recipes) {
  final eligible = <MapEntry<int, RecipeLite>>[];
  for (var i = 0; i < recipes.length; i++) {
    if (!isAggregate(recipes[i])) eligible.add(MapEntry(i, recipes[i]));
  }

  final scored = eligible.map((e) {
    return (
      index: e.key,
      recipe: e.value,
      score: e.value.tags.contains('胶片·富士 Provia') ? 1 : 0,
      tagCount: e.value.tags.length,
    );
  }).toList();

  scored.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    if (byScore != 0) return byScore;
    final byTagCount = a.tagCount.compareTo(b.tagCount);
    if (byTagCount != 0) return byTagCount;
    return a.index.compareTo(b.index); // 稳定排序等价物
  });

  final matches = scored
      .take(3)
      .map((s) => _toMatch(s.recipe, s.score.toDouble(), const []))
      .toList(growable: false);

  return MatchResult(fallback: true, matches: matches);
}
