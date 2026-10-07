/// `recipe_to_preset.dart` 的单元测试 + **真实配方覆盖度分析**。
///
/// 覆盖度决定了「配方导入机身预设槽」这个功能的实际可用边界：
/// 如果大量配方映射不出胶片模拟，那这条链路对用户就没意义。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/ptp/fuji_enums.dart';
import 'package:film_recipe_advisor/core/ptp/recipe_to_preset.dart';

void main() {
  group('文本归一化与数值解析', () {
    test('去掉 Markdown 残留与全角符号', () {
      expect(normalizeParamText('Nostalgic Neg**.'), 'Nostalgic Neg.');
      expect(normalizeParamText('**DR400'), 'DR400');
      expect(
        normalizeParamText('Acros **(including +Ye, +R, or +G)'),
        'Acros (including +Ye, +R, or +G)',
      );
      expect(normalizeParamText('−1'), '-1'); // U+2212 减号
    });

    test('带后缀的数值：忽略括号说明', () {
      expect(parseSignedNumber('+2 (Hard)'), 2);
      expect(parseSignedNumber('-1 (Medium-Soft)'), -1);
      expect(parseSignedNumber('-2 (Low)'), -2);
      expect(parseSignedNumber('+2.5'), 2.5);
      expect(parseSignedNumber('-1.5'), -1.5);
      expect(parseSignedNumber('1'), 1);
      expect(parseSignedNumber('-0'), 0);
      expect(parseSignedNumber('N/A'), isNull);
      expect(parseSignedNumber('Auto'), isNull);
    });
  });

  group('胶片模拟解析', () {
    test('常见写法', () {
      expect(parseFilmSimulation('Classic Chrome')!.$1, FilmSim.classicChrome);
      expect(parseFilmSimulation('Classic Negative')!.$1, FilmSim.classicNeg);
      expect(parseFilmSimulation('Classic Neg.')!.$1, FilmSim.classicNeg);
      expect(parseFilmSimulation('Provia/STD')!.$1, FilmSim.provia);
      expect(parseFilmSimulation('Reala Ace')!.$1, FilmSim.realaAce);
      expect(
        parseFilmSimulation('Eterna Bleach Bypass')!.$1,
        FilmSim.eternaBleach,
      );
      expect(parseFilmSimulation('PRO Neg. Hi')!.$1, FilmSim.proNegHi);
    });

    test('Markdown 残留仍能识别', () {
      expect(parseFilmSimulation('Nostalgic Neg**.')!.$1, FilmSim.nostalgicNeg);
    });

    test('带滤镜后缀', () {
      expect(parseFilmSimulation('Acros+G')!.$1, FilmSim.acrosG);
      expect(parseFilmSimulation('Acros + R')!.$1, FilmSim.acrosR);
      expect(parseFilmSimulation('Monochrome + Ye')!.$1, FilmSim.monochromeYe);
    });

    test('列举多个变体的 → 落到基础型并标记为模糊', () {
      final r = parseFilmSimulation('Acros **(including +Ye, +R, or +G)')!;
      expect(r.$1, FilmSim.acros);
      expect(r.$2, isTrue, reason: '应标记为模糊匹配，便于 UI 提示');
    });

    test('"Any (See Below)" 无法确定 → 返回 null 而不是乱猜', () {
      expect(parseFilmSimulation('Any** (See Below)'), isNull);
    });
  });

  group('动态范围', () {
    test('DR100/200/400', () {
      expect(parseDynamicRange('DR400'), DynRange.dr400);
      expect(parseDynamicRange('DR200'), DynRange.dr200);
      expect(parseDynamicRange('DR100'), DynRange.dr100);
    });

    test('带括注的仍取主值', () {
      expect(
        parseDynamicRange('DR400 (DR200 in low contrast situations)'),
        DynRange.dr400,
      );
    });

    test('DR-Auto 与范围优先不映射成 DR 枚举', () {
      expect(parseDynamicRange('DR-Auto'), isNull);
      expect(parseDynamicRange('D-Range Priority Auto'), isNull);
      expect(parseDynamicRange('DR-P Strong'), isNull);
      expect(parseDynamicRange('N/A'), isNull);
    });
  });

  group('白平衡', () {
    test('Auto + 漂移', () {
      final wb = parseWhiteBalance('Auto, +1 Red & -2 Blue')!;
      expect(wb.mode, WbMode.auto);
      expect(wb.shiftR, 1);
      expect(wb.shiftB, -2);
      expect(wb.colorTemp, isNull);
    });

    test('Daylight + 漂移', () {
      final wb = parseWhiteBalance('Daylight, +4 Red & -5 Blue')!;
      expect(wb.mode, WbMode.daylight);
      expect(wb.shiftR, 4);
      expect(wb.shiftB, -5);
    });

    test('色温 K 值', () {
      final wb = parseWhiteBalance('3200K, +8 Red & -8 Blue')!;
      expect(wb.mode, WbMode.colorTemp);
      expect(wb.colorTemp, 3200);
      expect(wb.shiftR, 8);
      expect(wb.shiftB, -8);
    });

    test('不带漂移', () {
      final wb = parseWhiteBalance('Auto')!;
      expect(wb.mode, WbMode.auto);
      expect(wb.shiftR, 0);
      expect(wb.shiftB, 0);
    });

    test('阴天 / 荧光灯 / 白炽灯', () {
      expect(parseWhiteBalance('Shade')!.mode, WbMode.shade);
      expect(parseWhiteBalance('Fluorescent 1')!.mode, WbMode.fluorescent1);
      expect(parseWhiteBalance('Incandescent')!.mode, WbMode.incandescent);
    });
  });

  group('颗粒与三态效果', () {
    test('颗粒四档', () {
      expect(parseGrain('Off'), GrainEffect.off);
      expect(parseGrain('Weak Small'), GrainEffect.weakSmall);
      expect(parseGrain('Strong Small'), GrainEffect.strongSmall);
      expect(parseGrain('Weak Large'), GrainEffect.weakLarge);
      expect(parseGrain('Strong Large'), GrainEffect.strongLarge);
    });

    test('只给强度的颗粒 → 标为未决项，让用户选大小', () {
      expect(parseGrain('Strong'), isNull, reason: '不完整就不该给出组合值');
      expect(parseGrainDetailed('Strong')!.strengthOnly, '强');
      expect(parseGrainDetailed('Weak')!.strengthOnly, '弱');

      final r = mapRecipeParamsToPreset({'Grain Effect': 'Strong'});
      expect(r.unmapped, hasLength(1));
      expect(r.unmapped.first.isPendingChoice, isTrue);
      expect(r.unmapped.first.choices, ['小', '大']);
    });

    test('三态', () {
      expect(parseTriState('Off'), 0);
      expect(parseTriState('Weak'), 1);
      expect(parseTriState('Strong'), 2);
      expect(parseTriState('N/A'), isNull);
    });
  });

  group('端到端：单条配方映射', () {
    test('典型配方能映射出主要字段', () {
      final r = mapRecipeParamsToPreset({
        'Film Simulation': 'Classic Chrome',
        'Dynamic Range': 'DR400',
        'Highlight': '+1',
        'Shadow': '-2',
        'Color': '+2',
        'Noise Reduction': '-4',
        'Sharpening': '0',
        'White Balance': '4200K, -2 Red & -5 Blue',
        'ISO': 'Auto, up to ISO 6400',
        'Exposure Compensation': '-1/3 to +1/3 (typically)',
      });
      expect(r.isUsable, isTrue);
      expect(r.values.filmSimulation, FilmSim.classicChrome);
      expect(r.values.dynamicRange, DynRange.dr400);
      expect(r.values.highlightTone, 1);
      expect(r.values.shadowTone, -2);
      expect(r.values.color, 2);
      expect(r.values.noiseReduction, -4);
      expect(r.values.whiteBalance, WbMode.colorTemp);
      expect(r.values.wbColorTemp, 4200);
      expect(r.values.wbShiftR, -2);
      expect(r.values.wbShiftB, -5);
      // ISO 与曝光补偿必须被标为「非预设参数」，而不是静默丢弃
      expect(
        r.unmapped.map((u) => u.label),
        containsAll(['ISO', 'Exposure Compensation']),
      );
    });
  });

  group('真实配方覆盖度（358 条）', () {
    test('统计并输出覆盖率', () {
      final raw = jsonDecode(
        File('assets/data/recipes.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final recipes = (raw['recipes'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .toList(growable: false);

      var withSim = 0;
      var mappedSim = 0;
      var ambiguousSim = 0;
      var pendingChoiceCount = 0;
      final pendingExamples = <String, String>{};
      final unmappedByKey = <String, Map<String, int>>{};
      final recipesWithoutSim = <String>[];

      for (final rec in recipes) {
        final params = (rec['params'] as Map?)?.cast<String, Object?>() ?? {};
        final r = mapRecipeParamsToPreset(params);

        if (params.containsKey('Film Simulation')) {
          withSim++;
          if (r.hasFilmSimulation) {
            mappedSim++;
            final detail = r.mapped
                .firstWhere((m) => m.label == 'Film Simulation')
                .detail;
            if (detail.contains('列举了多个变体')) ambiguousSim++;
          } else {
            recipesWithoutSim.add(rec['id'] as String);
          }
        }

        for (final u in r.unmapped) {
          if (u.isPendingChoice) {
            pendingChoiceCount++;
            pendingExamples.putIfAbsent(
              u.label,
              () => '"${u.rawValue}"(${u.choices.join("/")})',
            );
            continue;
          }
          final m = unmappedByKey.putIfAbsent(u.label, () => {});
          m[u.rawValue] = (m[u.rawValue] ?? 0) + 1;
        }
      }

      // ── 输出报告（flutter test --reporter expanded 可见）──
      // ignore: avoid_print
      print('\n══════ 配方 → 机身预设 映射覆盖度 ══════');
      // ignore: avoid_print
      print('配方总数                : ${recipes.length}');
      // ignore: avoid_print
      print('含 Film Simulation 的   : $withSim');
      // ignore: avoid_print
      print(
        '  其中成功映射          : $mappedSim'
        '（${withSim == 0 ? 0 : (mappedSim * 100 / withSim).toStringAsFixed(1)}%）',
      );
      // ignore: avoid_print
      print('  其中模糊匹配          : $ambiguousSim');
      // ignore: avoid_print
      print('  未能映射              : ${recipesWithoutSim.length}');
      for (final id in recipesWithoutSim.take(8)) {
        // ignore: avoid_print
        print('      · $id');
      }
      // ignore: avoid_print
      print('\n── 未决项（可由用户选择补齐，不算失败）──');
      // ignore: avoid_print
      print(
        '  合计 $pendingChoiceCount 处；'
        '${pendingExamples.entries.map((e) => "${e.key}: ${e.value}").join(' | ')}',
      );

      // ignore: avoid_print
      print('\n── 未映射项 Top（按参数名）──');
      final keys = unmappedByKey.keys.toList()
        ..sort(
          (a, b) => unmappedByKey[b]!.values
              .fold<int>(0, (s, v) => s + v)
              .compareTo(
                unmappedByKey[a]!.values.fold<int>(0, (s, v) => s + v),
              ),
        );
      for (final k in keys) {
        final m = unmappedByKey[k]!;
        final total = m.values.fold<int>(0, (s, v) => s + v);
        final top =
            (m.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
                .take(3)
                .map((e) => '"${e.key}"×${e.value}')
                .join(', ');
        // ignore: avoid_print
        print('  ${k.padRight(24)} $total 次  例: $top');
      }
      // ignore: avoid_print
      print('══════════════════════════════════════\n');

      // ── 断言 ──
      // 胶片模拟是最关键的字段：能识别出的比例必须够高，否则功能没意义
      expect(withSim, greaterThan(100), reason: '应有 100 条以上配方带胶片模拟');
      expect(
        mappedSim / withSim,
        greaterThan(0.85),
        reason: '胶片模拟识别率过低（$mappedSim/$withSim），需要补映射规则',
      );

      // 动态范围：只要写的是 DRxxx 就应该能映射
      var drTotal = 0, drMapped = 0;
      for (final rec in recipes) {
        final params = (rec['params'] as Map?)?.cast<String, Object?>() ?? {};
        final dr = params['Dynamic Range'];
        if (dr == null) continue;
        drTotal++;
        if (parseDynamicRange('$dr') != null) drMapped++;
      }
      // ignore: avoid_print
      print('动态范围可映射：$drMapped/$drTotal');
      expect(
        drMapped / drTotal,
        greaterThan(0.9),
        reason: 'DR 映射率过低（$drMapped/$drTotal）',
      );
    });
  });
}
