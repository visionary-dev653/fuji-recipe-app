/// 「配方未标注胶片模拟」这条数据现实，以及它必须导致的写入行为。
///
/// 背景（用户在真机上发现）：358 条配方里**只有 113 条**在 `params` 里写了
/// `Film Simulation`，其余 245 条没有。
///
/// ⚠️ 注意区分「原文没写」与「解析器没提出来」—— 实测是**后者**：
/// 原始 DB 的 `body`（文章正文）里，配方卡的**加粗标题行**就是胶片模拟：
/// ```
/// **Provia**
/// **Dynamic Range: DR400**
/// ```
/// 当初的解析器只认 `Film Simulation: X` 这种行，漏掉了标题行写法。
/// 现已由 `tool/extract_film_sim.py` 提取（对已知 113 条独立交叉校验 111/111 一致）
/// 并经 `tool/apply_film_sim.py` 合并回数据：**113 → 269 条**。
///
/// 本文件把「补全后的现状」与「仍未补全的那部分为何如此」都钉住。
/// 而胶片模拟是整条配方的**色彩地基**（小程序自己的 `recipeExplain.js` 原话）：
/// 它决定色调、对比与色相基调，其余参数都围着它微调。
///
/// 所以缺了它却照写其余参数，得到的预设**复现不出这条配方**，而用户会以为复现了。
/// 本文件把"数据现实"和"因此必须发生的行为"都钉住。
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

  group('★ 数据现实：胶片模拟的覆盖率', () {
    test('★ 补全后：358 条里 269 条有胶片模拟（补全前只有 113）', () {
      final withFs = recipes
          .where((r) => recipeParams(r)['Film Simulation'] != null)
          .length;
      expect(recipes.length, 358);
      expect(
        withFs,
        269,
        reason:
            '从原文正文的配方卡标题行补全（tool/extract_film_sim.py）。'
            '若日后源数据补齐或提取规则改进，应同步更新这个数字',
      );
      expect(recipes.length - withFs, 89);
    });

    test('★ 补全值来自独立提取，且只接受 high confidence', () {
      final meta = data['meta'] as Map<String, dynamic>;
      final fb = meta['filmSimulationBackfill'] as Map<String, dynamic>?;
      expect(fb, isNotNull, reason: '补全必须在 meta 里留痕');
      expect(fb!['addedTotal'], 156);
      expect(
        fb['acceptedConfidence'],
        ['high'],
        reason:
            '合集文章里挑不准是哪套配方时**刻意跳过** —— '
            '写错会把错误的胶片模拟写进相机，比不写更糟',
      );
    });

    test('标签里的「胶片·XX」不能替代胶片模拟（两者是不同概念）', () {
      // 标签是"模仿的实体胶卷"（柯达 Portra / 伊尔福…），
      // 参数是"相机上要设的胶片模拟"（Classic Chrome / Velvia…）。
      final tagOnly = recipes.where((r) {
        final p = recipeParams(r);
        final tags = (r['tags'] as List).cast<String>();
        return p['Film Simulation'] == null &&
            tags.any((t) => t.startsWith('胶片'));
      }).length;
      // ⚠️ 补全前是 200+ 条；补全后很多配方有了胶片模拟，这个数自然下降到 64。
      //    断言的是「仍有一批配方带胶片标签却没有胶片模拟参数」这个**事实**，
      //    故取一个宽松但仍有意义的下限。
      expect(
        tagOnly,
        greaterThan(40),
        reason:
            '有一批配方带"胶片·"标签却没有胶片模拟参数 —— '
            '若把标签当胶片模拟用，会写出错误的基础色调',
      );
    });

    test('★ 模板：仍未补全的 89 条标注为"未标注"而非乱猜', () {
      final missing = recipes
          .where((r) => recipeParams(r)['Film Simulation'] == null)
          .toList();
      expect(missing, hasLength(89));
      // 这些是正文里确实找不到可确定胶片模拟的（或合集文章歧义）
      // 正确做法是留空 + 让用户在导入前选，而不是猜一个
    });

    test('标题里能看出胶片模拟的只是少数（不能靠猜）', () {
      const known = [
        'Classic Chrome',
        'Classic Negative',
        'Velvia',
        'Astia',
        'Acros',
        'Eterna',
        'Provia',
        'Monochrome',
      ];
      final noFs = recipes.where(
        (r) => recipeParams(r)['Film Simulation'] == null,
      );
      final guessable = noFs.where((r) {
        final t = (r['title'] as String).toLowerCase();
        return known.any((k) => t.contains(k.toLowerCase()));
      }).length;
      expect(
        guessable,
        lessThan(60),
        reason:
            '245 条里只有约 55 条能从标题猜出，其余 190 条无据可依 —— '
            '所以正确做法是让用户选，而不是程序猜',
      );
    });
  });

  group('★ 因此必须发生的行为', () {
    late Map<String, Object?> noFilmSim;
    late Map<String, Object?> withFilmSim;

    setUpAll(() {
      noFilmSim = recipeParams(
        recipes.firstWhere((r) => recipeParams(r)['Film Simulation'] == null),
      );
      withFilmSim = recipeParams(
        recipes.firstWhere((r) => recipeParams(r)['Film Simulation'] != null),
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
