/// `recipe_matcher.dart` 对原始 JS 的**差分测试**。
///
/// 黄金文件里的 63 组特征向量由原始 `recipe-matcher.js` 在真实 360 条库上生成，
/// 覆盖每条规则、各阈值边界、兜底路径、策展平局裁决。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/models.dart';
import 'package:film_recipe_advisor/core/recipe_matcher.dart';
import 'package:film_recipe_advisor/core/scene_analyzer.dart';

SceneFeatures _features(Map<String, dynamic> j) {
  final hue = (j['hueShare'] as Map).cast<String, Object?>();
  double d(Object? v) => (v as num?)?.toDouble() ?? 0;
  // 特征类型已统一为 scene_analyzer.SceneFeatures（产出方）。
  // 向量里没有的字段按 0 补：规则不读它们，不影响比对结果。
  return SceneFeatures(
    brightnessMean: d(j['brightnessMean']),
    darkRatio: d(j['darkRatio']),
    brightRatio: d(j['brightRatio']),
    contrastStd: d(j['contrastStd']),
    warmRatio: d(j['warmRatio']),
    satMean: d(j['satMean']),
    hueShare: HueShare(
      warm: d(hue['warm']),
      green: d(hue['green']),
      blue: d(hue['blue']),
      neutral: d(hue['neutral']),
    ),
    skinRatio: d(j['skinRatio']),
    sampleCount: (j['sampleCount'] as num?)?.toInt() ?? 0,
  );
}

List<RecipeLite> _liteRecipes() {
  final raw = jsonDecode(
    File('assets/data/recipes-lite.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  return (raw['recipes'] as List<dynamic>)
      .cast<Map<String, dynamic>>()
      .map(RecipeLite.fromJson)
      .toList(growable: false);
}

void main() {
  late Map<String, dynamic> golden;
  late List<RecipeLite> recipes;

  setUpAll(() {
    golden = jsonDecode(
      File('test/golden/library_view.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    recipes = _liteRecipes();
  });

  group('matchRecipes 逐组比对', () {
    test('63 组特征向量的 top3 与原始 JS 完全一致', () {
      final cases = (golden['matcherCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(cases, hasLength(63));
      expect(recipes, hasLength(360));

      final mismatches = <String>[];
      for (final c in cases) {
        final expected = c;
        final actual = matchRecipes(
          _features(c['features'] as Map<String, dynamic>),
          recipes,
        );

        if (actual.fallback != expected['fallback']) {
          mismatches.add(
            '[${c['name']}] fallback 期望 ${expected['fallback']} 实际 ${actual.fallback}',
          );
          continue;
        }

        final expMatches = (expected['matches'] as List<dynamic>)
            .cast<Map<String, dynamic>>();
        if (actual.matches.length != expMatches.length) {
          mismatches.add(
            '[${c['name']}] 条数 期望 ${expMatches.length} 实际 ${actual.matches.length}',
          );
          continue;
        }
        for (var i = 0; i < expMatches.length; i++) {
          final e = expMatches[i];
          final a = actual.matches[i];
          final expScore = (e['score'] as num).toDouble();
          final expTags = (e['matchedTags'] as List<dynamic>).cast<String>();
          if (a.id != e['id'] ||
              a.titleZh != e['titleZh'] ||
              a.film != e['film'] ||
              a.score != expScore ||
              !_listEq(a.matchedTags, expTags)) {
            mismatches.add(
              '[${c['name']}] 第 $i 位\n'
              '  期望: ${e['id']} | ${e['titleZh']} | film=${e['film']} | '
              'score=$expScore | tags=$expTags\n'
              '  实际: ${a.id} | ${a.titleZh} | film=${a.film} | '
              'score=${a.score} | tags=${a.matchedTags}',
            );
          }
        }
      }
      expect(
        mismatches,
        isEmpty,
        reason: '${mismatches.length} 组不一致：\n${mismatches.take(3).join('\n')}',
      );
    });
  });

  group('覆盖度自检（防止用例悄悄失效）', () {
    test('兜底路径确实被触发（≥2 组）', () {
      final cases = (golden['matcherCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final fallbackCount = cases.where((c) => c['fallback'] == true).length;
      expect(
        fallbackCount,
        greaterThanOrEqualTo(2),
        reason:
            '若为 0，说明「无信号」用例被其它规则抢占，兜底路径失去覆盖。'
            '构造无信号向量时必须让 satMean ∈ [0.20,0.38]，否则会命中黑白规则。',
      );
    });

    test('「零规则命中」用例确实不产生任何标签权重', () {
      final cases = (golden['matcherCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final zero = cases.firstWhere(
        (c) => (c['name'] as String).startsWith('零规则命中'),
      );
      final weights = collectTagWeights(
        _features(zero['features'] as Map<String, dynamic>),
      );
      expect(weights, isEmpty);
    });
  });

  group('策展平局裁决', () {
    test('给首条打上 curated 后，top3 与原始 JS 一致', () {
      final probe = golden['aggregateProbe'] as Map<String, dynamic>;
      final features = _features(
        probe['probeFeatures'] as Map<String, dynamic>,
      );

      final baseline = matchRecipes(
        features,
        recipes,
      ).matches.map((m) => m.id).toList();
      expect(baseline, (probe['baselineTop3'] as List<dynamic>).cast<String>());

      final augmented = [
        for (var i = 0; i < recipes.length; i++)
          i == 0 ? recipes[i].copyWith(curated: true) : recipes[i],
      ];
      final curated = matchRecipes(
        features,
        augmented,
      ).matches.map((m) => m.id).toList();
      expect(curated, (probe['curatedTop3'] as List<dynamic>).cast<String>());
    });
  });

  group('规则与工具函数', () {
    test('规则表条目数与非 JS 一致（19 条）', () {
      expect(matchRules, hasLength(19));
      expect(fallbackScoreBar, 1.4);
      expect(aggregateTagMin, 8);
    });

    test('extractFilm 取首个「胶片·」前缀并去掉前缀', () {
      expect(extractFilm(['场景 · 夜景', '胶片·富士 Provia']), '富士 Provia');
      expect(extractFilm(['胶片·柯达 Portra']), '柯达 Portra');
      expect(extractFilm(['场景 · 夜景']), '');
      expect(extractFilm([]), '');
    });

    test('isAggregate：标签数 ≥8 或标题含合集特征', () {
      RecipeLite make({required List<String> tags, String titleZh = '普通配方'}) =>
          RecipeLite(
            id: 'x',
            title: 'x',
            titleZh: titleZh,
            category: 'c',
            models: const [],
            tags: tags,
            coverRel: 'r',
          );
      expect(isAggregate(make(tags: List.filled(8, 't'))), isTrue);
      expect(isAggregate(make(tags: List.filled(7, 't'))), isFalse);
      expect(isAggregate(make(tags: const [], titleZh: '三款新配方合集')), isTrue);
      expect(isAggregate(make(tags: const [], titleZh: '12 款配方')), isTrue);
    });

    test('兜底走 Provia 优先、标签数精简优先，且不带命中标签', () {
      // ⚠️ 不能用 const SceneFeatures()（全零）：satMean=0 会命中「黑白（<0.08）」
      //    规则，那就不是无信号了。必须用中性构造。
      const neutral = SceneFeatures(
        brightnessMean: 128,
        darkRatio: 0.1,
        skinRatio: 0.1,
        contrastStd: 50,
        satMean: 0.25,
        brightRatio: 0.1,
        warmRatio: 1.0,
        hueShare: HueShare(warm: 0.1, green: 0.1, blue: 0.1, neutral: 0.1),
        sampleCount: 1000,
      );
      final result = matchRecipes(neutral, recipes);
      expect(result.fallback, isTrue);
      expect(result.matches, hasLength(3));
      for (final m in result.matches) {
        expect(m.matchedTags, isEmpty, reason: '兜底结果不应带命中标签');
        expect(m.score, 1, reason: '兜底命中 Provia 记 1 分');
        final recipe = recipes.firstWhere((r) => r.id == m.id);
        expect(recipe.tags, contains('胶片·富士 Provia'));
      }
    });
  });
}

bool _listEq(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
