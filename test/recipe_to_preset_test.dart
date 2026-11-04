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
import 'package:film_recipe_advisor/core/ptp/preset_translate.dart';

void main() {
  group('文本归一化与数值解析', () {
    test('带斜杠的手写数值不截成第一个整数写入', () {
      expect(parseSignedNumber('-2/3'), isNull);
      expect(parseSignedNumber('-2/4'), isNull);
      expect(parseSignedNumber('-1/2'), isNull);
    });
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
    test('未经证明的Neo Classic不猜成Classic Chrome，明确别名仍可映射', () {
      expect(parseFilmSimulation('Neo Classic'), isNull);
      expect(parseFilmSimulation('Classic Chrome')!.$1, FilmSim.classicChrome);
      expect(parseFilmSimulation('CC')!.$1, FilmSim.classicChrome);
      final mapping = mapRecipeParamsToPreset({
        'Film Simulation': 'Neo Classic',
      });
      expect(mapping.affectedPropIds, isNot(contains(0xD192)));
      expect(mapping.unmapped.single.rawValue, 'Neo Classic');
    });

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

    test('列举多个变体不得自动落到基础型', () {
      expect(parseFilmSimulation('Acros **(including +Ye, +R, or +G)'), isNull);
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

    test('包含不同场景备选值时先交给用户确定', () {
      expect(
        parseDynamicRange('DR400 (DR200 in low contrast situations)'),
        isNull,
      );
    });

    test('DR-Auto 与范围优先不映射成 DR 枚举', () {
      expect(parseDynamicRange('DR-Auto'), isNull);
      expect(parseDynamicRange('D-Range Priority Auto'), isNull);
      expect(parseDynamicRange('DR-P Strong'), isNull);
      expect(parseDynamicRange('N/A'), isNull);
    });
  });

  group('与小程序一致的明确值与待复核边界', () {
    test('HTML标点空白和明确WB同义菜单不再漏认或误认', () {
      expect(parseFilmSimulation('Nostalgic Neg .')!.$1, FilmSim.nostalgicNeg);
      const cases = {
        'AWB': WbMode.auto,
        'Daylight Fluorescent (1)': WbMode.fluorescent1,
        'Warm-White Fluorescent (2)': WbMode.fluorescent2,
        'Fluorescent 1 (Daylight Fluorescent)': WbMode.fluorescent1,
        'Fluorescent 3 (“Cool White Fluorescent”)': WbMode.fluorescent3,
      };
      for (final e in cases.entries) {
        final wb = parseWhiteBalance('${e.key}, -2 Red & +4 Blue');
        expect(wb, isNotNull, reason: e.key);
        expect(wb!.mode, e.value, reason: e.key);
        expect(wb.shiftR, -2);
        expect(wb.shiftB, 4);
      }
    });

    test('多选黑白、OffNA、机型条件均保留原文且不产生该属性', () {
      const cases = [
        ('Film Simulation', 'Acros (Acros+Y, Acros+R, Acros+G)', 0xD192),
        ('Film Simulation', 'Acros + R or G', 0xD192),
        ('Color Chrome Effect', 'Off or N/A', 0xD196),
        ('Color Chrome Effect', 'Off/NA', 0xD196),
        (
          'Color Chrome FX Blue',
          'Strong (X-Trans IV), Weak (X-Trans V)',
          0xD197,
        ),
        (
          'Grain Effect',
          'Strong, Small (Strong for cameras without Grain Size)',
          0xD195,
        ),
        ('Highlight', '+3 (+2 when there is a bright light source)', 0xD19D),
        ('Clarity', '0 — N/A for X-T3/X-T30', 0xD1A2),
      ];
      for (final (key, raw, prop) in cases) {
        final mapping = mapRecipeParamsToPreset({key: raw});
        expect(mapping.affectedPropIds, isNot(contains(prop)), reason: raw);
        expect(
          mapping.unmapped.any((u) => u.rawValue == raw),
          isTrue,
          reason: raw,
        );
      }
    });

    test('数值必须是机身候选范围内的单一档位', () {
      const cases = [
        ('High ISO NR', '-2.5', 0xD1A1),
        ('Highlight', '0.25', 0xD19D),
        ('Shadow', '+5', 0xD19E),
        ('Color', '1.5', 0xD19F),
        ('Sharpness', '-5', 0xD1A0),
        ('Clarity', '+6', 0xD1A2),
      ];
      for (final (key, raw, prop) in cases) {
        final mapping = mapRecipeParamsToPreset({key: raw});
        expect(
          mapping.affectedPropIds,
          isNot(contains(prop)),
          reason: '$key=$raw',
        );
        expect(mapping.unmapped, isNotEmpty);
      }
      expect(
        mapRecipeParamsToPreset({'Highlight': '-1.5'}).values.highlightTone,
        -1.5,
      );
    });

    test('WB缺失偏移不覆盖机身当前偏移，元数据透传后仍保持', () {
      final mapping = mapRecipeParamsToPreset({'White Balance': 'Auto'});
      expect(mapping.affectedPropIds, {0xD199});
      final cloned = RecipeMappingResult(
        values: mapping.values.clone(),
        mapped: [...mapping.mapped],
        unmapped: [...mapping.unmapped],
      );
      expect(cloned.affectedPropIds, {0xD199});
      expect(
        mapRecipeParamsToPreset({'White Balance': '3200K'}).affectedPropIds,
        {0xD199, 0xD19C},
      );
      expect(
        mapRecipeParamsToPreset({'White Balance': 'Auto, R+1'}).affectedPropIds,
        {0xD199, 0xD19A},
      );
    });

    test('WB区间、分数、自定义测量和机型条件不能自动猜测', () {
      for (final raw in [
        '5100-5300K, R-2, B+2',
        'Auto, R-2/3, B+2',
        'Custom, +2 Red & -5 Blue',
        'Auto White Priority (X100V: Auto), R+1, B-2',
        'Auto, R+10, B-1',
        'Auto, Rfoo',
        '2400K',
      ]) {
        final mapping = mapRecipeParamsToPreset({'White Balance': raw});
        expect(mapping.affectedPropIds, isEmpty, reason: raw);
        expect(mapping.unmapped.single.rawValue, raw);
      }
    });

    test('范围优先与DR曲线冲突时不编译这三个属性', () {
      final mapping = mapRecipeParamsToPreset({
        'D-Range Priority': 'Strong',
        'Dynamic Range': 'DR400',
        'Highlight': '-1',
        'Shadow': '+1',
        'Color': '+2',
      });
      expect(
        mapping.affectedPropIds.intersection({0xD190, 0xD19D, 0xD19E}),
        isEmpty,
      );
      expect(mapping.affectedPropIds, contains(0xD19F));
      expect(
        mapping.unmapped.map((u) => u.rawValue),
        containsAll(['Strong', 'DR400', '-1', '+1']),
      );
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

    test('严格颗粒解析不猜大小，配方映射按已确认策略补小并保留强度', () {
      expect(parseGrain('Strong'), isNull, reason: '不完整就不该给出组合值');
      expect(parseGrainDetailed('Strong')!.strengthOnly, '强');
      expect(parseGrainDetailed('Weak')!.strengthOnly, '弱');

      final r = mapRecipeParamsToPreset({'Grain Effect': 'Strong'});
      expect(r.unmapped, isEmpty);
      expect(r.values.grainEffect, GrainEffect.strongSmall);
      expect(r.affectedPropIds, contains(0xD195));
      expect(r.mapped.single.detail, contains('Strong → 粗糙度：强；尺寸：小（尺寸按小补全）'));
    });

    test('按小补全通过现有PTP转换，内部组合值不直接作为D195发送', () {
      const cases = {
        'Weak': (GrainEffect.weakSmall, 2, true),
        'Strong': (GrainEffect.strongSmall, 3, true),
        'Weak, Large': (GrainEffect.weakLarge, 4, false),
        'Strong, Large': (GrainEffect.strongLarge, 5, false),
        'Off': (GrainEffect.off, 1, false),
      };
      for (final e in cases.entries) {
        final mapping = mapRecipeParamsToPreset({'Grain Effect': e.key});
        expect(mapping.values.grainEffect, e.value.$1, reason: e.key);
        final wire = translateUIToPresetProps(
          mapping.values,
          [],
        ).singleWhere((p) => p.id == 0xD195);
        expect(wire.bytes, [e.value.$2, 0], reason: e.key);
        expect(
          mapping.mapped.single.detail.contains('按小补全'),
          e.value.$3,
          reason: e.key,
        );
      }
      expect(
        mapRecipeParamsToPreset({'Color': '+2'}).affectedPropIds,
        isNot(contains(0xD195)),
      );
    });

    test('官方颗粒菜单和两条已知兼容说明可完整写入，其他条件继续保留原文', () {
      const explicit = [
        '粗糙度：强，尺寸：小',
        'Strong, Small ( Strong for those cameras without Grain Size)',
        'Weak, Small — Weak for X-T3/X-T30',
      ];
      for (final raw in explicit) {
        final mapping = mapRecipeParamsToPreset({'Grain Effect': raw});
        expect(mapping.unmapped, isEmpty, reason: raw);
        expect(mapping.affectedPropIds, contains(0xD195));
        expect(mapping.mapped.single.detail, startsWith('$raw → '));
        expect(mapping.mapped.single.detail, isNot(contains('按小补全')));
      }
      final invalid = mapRecipeParamsToPreset({'Grain Effect': '弱/关'});
      expect(invalid.affectedPropIds, isNot(contains(0xD195)));
      expect(invalid.unmapped.single.rawValue, '弱/关');
    });

    test('残留非法分列尺寸阻止D195，不得按缺尺寸补小', () {
      for (final size in ['Small or Large', '小/大', 'Medium']) {
        final mapping = mapRecipeParamsToPreset({
          'Grain Effect': 'Weak',
          'Grain Size': size,
        });
        expect(mapping.affectedPropIds, isNot(contains(0xD195)), reason: size);
        expect(
          mapping.unmapped.any(
            (u) => u.label == 'Grain Size' && u.reason.contains('尺寸'),
          ),
          isTrue,
          reason: size,
        );
      }
    });

    test('多个颗粒别名给出不同强度时不只采用第一项', () {
      final mapping = mapRecipeParamsToPreset({
        'Grain Effect': 'Weak',
        '颗粒效果': 'Strong',
      });
      expect(mapping.affectedPropIds, isNot(contains(0xD195)));
      expect(
        mapping.unmapped.any(
          (u) => u.reason.contains('强度') && u.reason.contains('冲突'),
        ),
        isTrue,
      );
    });

    test('多个别名中明确的大尺寸不能被第一项缺尺寸补小覆盖', () {
      final mapping = mapRecipeParamsToPreset({
        'Grain Effect': 'Weak',
        '颗粒效果': 'Weak, Large',
      });
      expect(mapping.affectedPropIds, isNot(contains(0xD195)));
      expect(mapping.unmapped.any((u) => u.reason.contains('冲突')), isTrue);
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
