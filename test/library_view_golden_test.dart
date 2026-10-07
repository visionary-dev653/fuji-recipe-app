/// `library_view.dart` 对原始 JS 的**差分测试**。
///
/// 黄金文件 `test/golden/library_view.json` 由 `tool/gen_golden.js` 调用
/// **源仓库的原始 `libraryView.js`** 在真实 358 条数据上生成。
/// 本测试把 Dart 移植版的输出与之逐条比对 —— 移植是否忠实由机器判定。
///
/// 重新生成黄金文件：`node tool/gen_golden.js`
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/library_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Map<String, dynamic> golden;

  setUpAll(() {
    final file = File('test/golden/library_view.json');
    expect(
      file.existsSync(),
      isTrue,
      reason: '黄金文件缺失，请先运行：node tool/gen_golden.js',
    );
    golden = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  });

  test('黄金文件与源数据同源（358 条）', () {
    final views = golden['libraryViews'] as List<dynamic>;
    expect(views, hasLength(358));
    expect((golden['_meta'] as Map)['recipeCount'], 358);
  });

  group('toLibraryView 逐条比对（358 条全量）', () {
    test('产出的展示结构与非 JS 实现完全一致', () async {
      final views = await loadLibraryViewsFromAsset();
      final goldViews = (golden['libraryViews'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      expect(views, hasLength(goldViews.length));

      for (var i = 0; i < goldViews.length; i++) {
        final g = goldViews[i];
        final a = views[i];
        final where = '第 $i 条 (${g['id']})';

        expect(a.id, g['id'], reason: '$where id');
        expect(a.category, g['category'], reason: '$where category');
        expect(a.models, g['models'], reason: '$where models');
        expect(a.date, g['date'], reason: '$where date');
        expect(a.url, g['url'], reason: '$where url');
        expect(a.source, g['source'], reason: '$where source');
        // 图片是相对路径 + cloud:// 拼接，这里只比对条数（APP 拿不到云存储，见文档 §6）
        expect(
          a.images,
          hasLength(g['imageCount'] as int),
          reason: '$where imageCount',
        );

        final gParams = (g['paramList'] as List<dynamic>)
            .cast<Map<String, dynamic>>();
        expect(a.paramList, hasLength(gParams.length), reason: '$where 参数条数');
        for (var j = 0; j < gParams.length; j++) {
          expect(
            a.paramList[j].key,
            gParams[j]['key'],
            reason: '$where 参数[$j].key',
          );
          expect(
            a.paramList[j].label,
            gParams[j]['label'],
            reason: '$where 参数[$j].label',
          );
          expect(
            a.paramList[j].value,
            gParams[j]['value'],
            reason: '$where 参数[$j].value',
          );
        }
      }
    });
  });

  group('formatParamValue 全组合比对', () {
    test('真实数据里出现过的 (key,value) 组合全部一致', () {
      final cases = (golden['valueCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      // ⚠️ 不写死条数：补全 Film Simulation 后组合数会变（525 → 530）。
      //    这里只断言「组合足够多」，逐条比对才是真正的验证。
      expect(cases.length, greaterThan(500));

      final mismatches = <String>[];
      for (final c in cases) {
        final actual = formatParamValue(c['key'] as String, c['value']);
        if (actual != c['result']) {
          mismatches.add(
            'key=${c['key']} value=${c['value']}\n'
            '  期望: ${c['result']}\n  实际: $actual',
          );
        }
      }
      expect(
        mismatches,
        isEmpty,
        reason:
            '${mismatches.length} 个组合不一致：\n${mismatches.take(10).join('\n')}',
      );
    });
  });

  group('参数排序', () {
    test('已列出的键按 LIB_PARAM_ORDER 排；未列出的键保持原顺序（稳定排序）', () {
      const params = <String, Object?>{
        'ISO': 'x', // 顺序表第 16 位
        'Film Simulation': 'x', // 第 0 位
        'Flash': 'x', // 第 22 位
        'Zzz 未列出1': 'x', // 999
        'Aaa 未列出2': 'x', // 999 ← 必须排在 Zzz 之后（保持插入顺序）
        'Highlight': 'x', // 第 2 位
      };
      final view = toLibraryView(id: 't', rawParams: params);
      expect(view.paramList.map((p) => p.key).toList(), [
        'Film Simulation',
        'Highlight',
        'ISO',
        'Flash',
        'Zzz 未列出1',
        'Aaa 未列出2',
      ]);
    });
  });

  group('机型与分类边界', () {
    test('未标注机型（models 为空）→ 空串，不产生分隔符残留', () {
      final view = toLibraryView(id: 't', models: const []);
      expect(view.models, '');
    });

    test('多机型用 " / " 连接', () {
      final view = toLibraryView(id: 't', models: const ['X-T3', 'X-T30']);
      expect(view.models, 'X-T3 / X-T30');
    });

    test('未知分类原样保留，不丢字段', () {
      final view = toLibraryView(id: 't', category: 'Unknown Recipes');
      expect(view.category, 'Unknown Recipes');
    });

    test('titleZh 为空时回落到 title', () {
      final view = toLibraryView(id: 't', title: 'English Only');
      expect(view.title, 'English Only');
      expect(view.titleZh, 'English Only');
    });
  });
}
