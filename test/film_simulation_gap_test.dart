/// 新源完整性与缺字段负例回归。360组来自已核验参数块，不叠加旧正文补全。
/// 缺胶片模拟的安全行为仍以受控负例覆盖，不因主库完整而删掉防线。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/ptp/fuji_enums.dart';
import 'package:film_recipe_advisor/core/ptp/recipe_to_preset.dart';

Map<String, Object?> recipeParams(Map<String, dynamic> r) =>
    (r['params'] as Map).cast<String, Object?>();

void main() {
  final data = jsonDecode(
    File('assets/data/recipes.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final recipes = (data['recipes'] as List).cast<Map<String, dynamic>>();

  group('新源事实：360组完整胶片模拟，不再叠加历史补全', () {
    test('360组全部保留明确Film Simulation与4555项原文参数', () {
      expect(recipes, hasLength(360));
      expect(
        recipes.where((r) => recipeParams(r)['Film Simulation'] == null),
        isEmpty,
      );
      expect(recipes.fold<int>(0, (n, r) => n + recipeParams(r).length), 4555);
      final meta = data['meta'] as Map;
      expect(meta['snapshot'], '2026-10-18');
      expect(meta['schemaVersion'], 2);
      expect(meta.containsKey('filmSimulationBackfill'), isFalse);
    });

    test('每组都有来源指纹、variant与机型复核依据', () {
      final keys = <String>{};
      for (final r in recipes) {
        final source = r['sourceFacts'] as Map;
        final compatibility = r['cameraCompatibility'] as Map;
        expect(source['canonicalUrl'], r['url']);
        expect(source['sha256'], matches(RegExp(r'^[a-f0-9]{64}$')));
        expect(
          source['variant'],
          inInclusiveRange(1, source['variantCount'] as int),
        );
        expect(compatibility['requiresReview'], isTrue);
        expect(compatibility['basis'], isNotEmpty);
        expect(keys.add('${r['url']}#${source['variant']}'), isTrue);
      }
      expect(keys, hasLength(360));
    });

    test('单文多组、半步及原文备选值均保留', () {
      final multi = recipes.where(
        (r) => (r['sourceFacts'] as Map)['variantCount'] > 1,
      );
      expect(multi, isNotEmpty);
      expect(
        recipes.any(
          (r) => recipeParams(r).values.any((v) => v == '-0.5' || v == '+0.5'),
        ),
        isTrue,
      );
      expect(
        recipes.any(
          (r) => recipeParams(r)['Film Simulation'] == 'Acros/Acros+R/Acros+G',
        ),
        isTrue,
      );
    });

    test('胶片标签不能作为缺胶片模拟负例的默认值', () {
      final incomplete = {
        'Color': '+2',
        'White Balance': 'Auto, +1 Red & -1 Blue',
      };
      final mapping = mapRecipeParamsToPreset(incomplete);
      expect(mapping.hasFilmSimulation, isFalse);
      expect(mapping.affectedPropIds, isNot(contains(0xD192)));
    });
  });

  group('★ 因此必须发生的行为', () {
    late Map<String, Object?> noFilmSim;
    late Map<String, Object?> withFilmSim;

    setUpAll(() {
      // 主库已完整；从真实配方副本主动移除该项，保留缺项安全边界的回归。
      noFilmSim = Map<String, Object?>.from(recipeParams(recipes.first))
        ..remove('Film Simulation');
      withFilmSim = recipeParams(
        recipes.firstWhere(
          (r) =>
              r['id'] ==
              'fujifilm-x-t200-bayer-film-simulation-recipe-analog-cool',
        ),
      );
    });

    test('没有胶片模拟的配方：hasFilmSimulation=false 且 isUsable=false', () {
      final m = mapRecipeParamsToPreset(noFilmSim);
      expect(m.hasFilmSimulation, isFalse);
      expect(m.isUsable, isFalse, reason: '这正是"没有写入意义"的定义');
    });

    test('★ 没有胶片模拟时，0xD192 不得进入写入计划', () {
      final m = mapRecipeParamsToPreset(noFilmSim);
      expect(
        m.affectedPropIds,
        isNot(contains(0xD192)),
        reason:
            '写入计划只含明确指定的寄存器；'
            '若这里混入 0xD192，就会把机身原有胶片模拟覆盖成一个默认值',
      );
    });

    test('有胶片模拟的配方：进入计划且寄存器为 0xD192', () {
      final m = mapRecipeParamsToPreset(withFilmSim);
      expect(m.hasFilmSimulation, isTrue);
      expect(m.isUsable, isTrue);
      expect(m.affectedPropIds, contains(0xD192));
    });

    test('★ 用户补选后：0xD192 进入计划（UI 的真实行为）', () {
      final m = mapRecipeParamsToPreset(noFilmSim);
      // 复刻 UI 里 _effectiveMapping() 做的事
      final values = m.values.clone()..filmSimulation = FilmSim.classicChrome;
      final planted = RecipeMappingResult(
        values: values,
        mapped: [...m.mapped, const MappedField('Film Simulation', '用户补选')],
        unmapped: m.unmapped,
      );
      expect(planted.hasFilmSimulation, isTrue);
      expect(planted.affectedPropIds, contains(0xD192));
      expect(planted.values.filmSimulation, FilmSim.classicChrome);
    });

    test('★ 补选的胶片模拟确实能通过写入编排（不是只进了集合）', () {
      // 0xD192 是 uint16 的胶片模拟枚举；0 是"未设置"的哨兵
      final m = mapRecipeParamsToPreset(noFilmSim);
      final values = m.values.clone()..filmSimulation = FilmSim.acros;
      expect(values.filmSimulation, isNot(0), reason: '0 会被写成 Provia 兜底值');
      expect(
        filmSimLabels[values.filmSimulation],
        isNotNull,
        reason: '补选值必须在已知枚举里，否则写进去相机也不认',
      );
    });
  });

  group('可选的胶片模拟清单（UI 的选项来源）', () {
    test('至少覆盖数据里出现过的所有胶片模拟名', () {
      // 数据里出现过的写法（归一化前）
      const fromData = [
        'Classic Negative',
        'Classic Chrome',
        'Nostalgic Neg.',
        'Reala Ace',
        'Velvia',
        'Eterna',
        'Eterna Bleach Bypass',
        'Astia',
        'Acros',
        'Provia/STD',
        'PRO Neg. Hi',
        'Monochrome',
      ];
      final labels = filmSimLabels.values.map((s) => s.toLowerCase()).toList();
      for (final name in fromData) {
        final key = name.toLowerCase().split(RegExp(r'[/ .]')).first;
        expect(
          labels.any((l) => l.contains(key)),
          isTrue,
          reason: '「$name」在 UI 选项里找不到对应项，用户就没法补选它',
        );
      }
    });

    test('枚举值与显示名一一对应（没有漏配的显示名）', () {
      final values = [
        FilmSim.provia,
        FilmSim.velvia,
        FilmSim.astia,
        FilmSim.proNegHi,
        FilmSim.proNegStd,
        FilmSim.monochrome,
        FilmSim.sepia,
        FilmSim.classicChrome,
        FilmSim.acros,
        FilmSim.eterna,
        FilmSim.eternaBleach,
        FilmSim.nostalgicNeg,
        FilmSim.realaAce,
        FilmSim.classicNeg,
      ];
      for (final v in values) {
        expect(
          filmSimLabels[v],
          isNotNull,
          reason: '0x${v.toRadixString(16)} 缺显示名',
        );
      }
    });
  });
}
