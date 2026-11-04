/// `recipe_explain.dart` 对原始 JS 的**差分测试**。
///
/// 黄金文件由 `tool/gen_golden.js` 调用源仓库的原始 `recipeExplain.js` 生成。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/recipe_explain.dart';

const _officialGrainExplanation =
    '颗粒效果分为粗糙度（强、弱、关）和尺寸（大、小）；两项分别设置，不能把弱当作小。旧机型可能没有尺寸选项。';

void main() {
  late Map<String, dynamic> golden;
  late Map<String, Map<String, Object?>> allParams;

  setUpAll(() {
    golden = jsonDecode(
      File('test/golden/library_view.json').readAsStringSync(),
    ) as Map<String, dynamic>;

    final recipes =
        (jsonDecode(File('assets/data/recipes.json').readAsStringSync())
                as Map<String, dynamic>)['recipes']
            as List<dynamic>;
    allParams = {
      for (final r in recipes.cast<Map<String, dynamic>>())
        r['id'] as String: (r['params'] as Map).cast<String, Object?>(),
    };
  });

  group('explainParam 文案比对', () {
    test('黄金文件里的 34 条 key/value 组合全部一致', () {
      final cases = (golden['explainCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(cases, hasLength(34));

      final mismatches = <String>[];
      for (final c in cases) {
        final actual = explainParam(c['key'] as String, c['value']);
        final expected = c['key'] == 'grain' && !'${c['value']}'.contains('粗')
            ? _officialGrainExplanation
            : c['explain'];
        if (actual != expected) {
          mismatches.add(
            'key=${c['key']} value=${c['value']}\n'
            '  期望: ${c['explain']}\n  实际: $actual',
          );
        }
      }
      expect(
        mismatches,
        isEmpty,
        reason: '${mismatches.length} 条不一致：\n${mismatches.take(5).join('\n')}',
      );
    });

    test('未登记的 key 走通用兜底文案', () {
      expect(explainParam('某个未知参数', 'x'), contains('可在相机内按需调整'));
    });
  });

  group('groupParams 适用范围（反直觉行为的防回归）', () {
    test('库内配方（展示风格 key）必须得到 0 组 —— 这是源实现的真实行为', () {
      final cases = (golden['groupCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(cases, hasLength(20));

      for (final c in cases) {
        final id = c['id'] as String;
        final expected = (c['groups'] as List<dynamic>).length;
        final actual = groupParams(allParams[id]!).length;
        expect(
          actual,
          expected,
          reason:
              '库内配方 $id 的分组数应为 $expected（引擎 key 与库 key 不同名）。'
              '若这里变成非 0，说明有人「顺手修好」了它，会与小程序端行为分叉。',
        );
      }
    });

    test('引擎形态配方按 docs/02 顺序正确分组', () {
      final engineInput = (golden['engineInput'] as List<dynamic>)
          .map((e) => (e as Map).cast<String, Object?>())
          .toList();
      final groups = groupParams(engineInput);
      final expected = (golden['engineGroups'] as List<dynamic>)
          .cast<Map<String, dynamic>>();

      expect(
        groups.map((g) => g.name).toList(),
        expected.map((e) => e['name']).toList(),
      );
      for (var i = 0; i < expected.length; i++) {
        expect(
          groups[i].items.map((p) => p.key).toList(),
          (expected[i]['keys'] as List<dynamic>).cast<String>(),
          reason: '分组「${groups[i].name}」内的 key 顺序',
        );
      }
    });
  });

  group('buildExplainMap', () {
    test('引擎形态配方产出与非 JS 实现一致的映射', () {
      final engineInput = (golden['engineInput'] as List<dynamic>)
          .map((e) => (e as Map).cast<String, Object?>())
          .toList();
      final actual = buildExplainMap(engineInput);
      final expected = (golden['engineExplainMap'] as Map)
          .cast<String, Object?>();

      expect(actual.keys.toSet(), expected.keys.cast<String>().toSet());
      expected.forEach((k, v) {
        expect(
          actual[k],
          k == 'grain' ? _officialGrainExplanation : v,
          reason: 'key=$k',
        );
      });
    });
  });

  group('toParamEntries 两种形态', () {
    test('对象形态不会抛异常（源实现注释里点名的 TypeError 风险）', () {
      final entries = toParamEntries({'Dynamic Range': 'DR400', 'ISO': 'Auto'});
      expect(entries, hasLength(2));
      expect(entries.first.key, 'Dynamic Range');
      expect(entries.first.label, 'Dynamic Range');
      expect(entries.first.valueText, 'DR400');
    });

    test('数组形态过滤掉没有 key 的项', () {
      final entries = toParamEntries(<Object?>[
        {'key': 'iso', 'label': '感光度', 'value': 'Auto'},
        {'label': '没有 key'},
        null,
      ]);
      expect(entries, hasLength(1));
      expect(entries.first.key, 'iso');
    });

    test('null / 非法输入返回空列表', () {
      expect(toParamEntries(null), isEmpty);
      expect(toParamEntries('字符串'), isEmpty);
    });
  });
}
