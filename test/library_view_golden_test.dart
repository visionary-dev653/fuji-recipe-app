/// `library_view.dart` 对原始 JS 的**差分测试**。
///
/// 黄金文件 `test/golden/library_view.json` 由 `tool/gen_golden.js` 调用
/// **源仓库的原始 `libraryView.js`** 在真实 360 条数据上生成。
/// 本测试逐条保留旧 JS 行为，只对已明确确认的菜单术语和颗粒显示应用固定扩展。
///
/// 此次菜单变更不重写旧黄金文件；扩展期望独立于生产解析器。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/library_view.dart';

String _menuLabel(String key, String previous) =>
    const {
      'Grain Effect': '颗粒效果',
      'Grain': '颗粒效果',
      'Color Chrome Effect': '色彩效果',
      'Noise Reduction': '高ISO降噪',
      'D Range Priority': 'D范围优先级',
    }[key] ??
    previous;

String? _priorityMenuValue(String previous) => const {
  'DR-P 自动': '自动',
  'DR-P 弱': '弱',
  'DR-P 强': '强',
  '范围优先·Auto': '自动',
  '范围优先·Weak': '弱',
  '范围优先·Strong': '强',
  '范围优先·强': '强',
  'D-Range Priority 自动': '自动',
  'D-Range Priority 弱': '弱',
  'D-Range Priority 强': '强',
  'D-Range Priority (DR-P) 自动': '自动',
  'D-Range Priority (DR-P) 弱': '弱',
  'D-Range Priority (DR-P) 强': '强',
  'D-Range Priority (DR-P) Auto': '自动',
  'D-Range Priority (DR-P) Weak': '弱',
  'D-Range Priority (DR-P) Strong': '强',
  'D-Range Priority Auto': '自动',
  'D-Range Priority Weak': '弱',
  'D-Range Priority Strong': '强',
}[previous];

String _menuValue(String key, String previous) {
  if (const {
    'D-Range Priority',
    'D Range Priority',
    'Dynamic Range Priority',
  }.contains(key)) {
    return _priorityMenuValue(previous) ?? previous;
  }
  if (key != 'Grain Effect' && key != 'Grain') return previous;
  // 固定的菜单展示扩展，以旧黄金的中文结果为输入；不调用共享颗粒解析器。
  final normalized = previous.replaceAll(RegExp(r'[,，;/·\s]+'), ' ').trim();
  return const {
        '关': '粗糙度：关',
        '弱': '粗糙度：弱；尺寸：小（尺寸按小补全）',
        '强': '粗糙度：强；尺寸：小（尺寸按小补全）',
        '弱 小': '粗糙度：弱；尺寸：小',
        '强 小': '粗糙度：强；尺寸：小',
        '弱 大': '粗糙度：弱；尺寸：大',
        '强 大': '粗糙度：强；尺寸：大',
        '强 小 ( 强 for those cameras without Grain Size)': '粗糙度：强；尺寸：小',
        '弱 小 — 弱 for X-T3 X-T30': '粗糙度：弱；尺寸：小',
      }[normalized] ??
      previous;
}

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

  test('黄金文件与源数据同源（360 条）', () {
    final views = golden['libraryViews'] as List<dynamic>;
    expect(views, hasLength(360));
    expect((golden['_meta'] as Map)['recipeCount'], 360);
    expect((golden['_meta'] as Map)['snapshot'], '2026-10-18');
  });

  group('toLibraryView 逐条比对（360 条全量）', () {
    test('旧JS黄金仅允许已确认的菜单术语与颗粒显示扩展', () async {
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
          final previousKey = gParams[j]['key'] as String;
          final previousValue = gParams[j]['value'] as String;
          final expectedKey =
              previousKey == 'Dynamic Range' &&
                  _priorityMenuValue(previousValue) != null
              ? 'D Range Priority'
              : previousKey;
          expect(a.paramList[j].key, expectedKey, reason: '$where 参数[$j].key');
          expect(
            a.paramList[j].label,
            _menuLabel(expectedKey, gParams[j]['label'] as String),
            reason: '$where 参数[$j].label',
          );
          expect(
            a.paramList[j].value,
            _menuValue(expectedKey, previousValue),
            reason: '$where 参数[$j].value',
          );
        }
      }
    });
  });

  group('formatParamValue 全组合比对', () {
    test('真实值组合仅允许已确认的颗粒显示扩展', () {
      final cases = (golden['valueCases'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      // ⚠️ 不写死条数：补全 Film Simulation 后组合数会变（525 → 530）。
      //    这里只断言「组合足够多」，逐条比对才是真正的验证。
      expect(cases.length, greaterThan(500));

      final mismatches = <String>[];
      for (final c in cases) {
        final actual = formatParamValue(c['key'] as String, c['value']);
        final expected = _menuValue(c['key'] as String, c['result'] as String);
        if (actual != expected) {
          mismatches.add(
            'key=${c['key']} value=${c['value']}\n'
            '  期望: $expected\n  实际: $actual',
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
