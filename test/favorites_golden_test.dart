/// `favorites.dart` 对原始 JS 的**差分测试**。
///
/// 黄金文件由 `tool/gen_favorites_golden.js` 直接 require 源仓库的
/// `miniprogram/utils/favorites.js` 生成。本测试在**完全相同的输入**上跑
/// Dart 移植版，逐字段比对输出。
///
/// 这样能保证移植不是「看起来对」，而是**逐字节等价**。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/favorites.dart';

/// 把任意 JSON 形态递归规范化：Map 键排序、整数型 num 统一成 int。
/// 这样 `1` 与 `1.0` 不会造成假失败。
Object? canon(Object? v) {
  if (v is Map) {
    final keys = v.keys.map((k) => '$k').toList()..sort();
    return {for (final k in keys) k: canon(v[k])};
  }
  if (v is List) return v.map(canon).toList();
  if (v is num) {
    if (v is double && v == v.roundToDouble() && v.isFinite) return v.toInt();
    return v;
  }
  return v;
}

String sig(Object? v) => jsonEncode(canon(v));

void main() {
  final golden = jsonDecode(
    File('test/golden/favorites.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final cases = golden['cases'] as Map<String, dynamic>;
  final meta = golden['meta'] as Map<String, dynamic>;

  final recipes =
      (jsonDecode(File('assets/data/recipes-lite.json').readAsStringSync())
              as Map<String, dynamic>)['recipes']
          as List<dynamic>;
  final recipeMaps = recipes
      .map((r) => (r as Map).cast<String, Object?>())
      .toList(growable: false);

  /// 每个用例各起一个 test —— 不能直接在 group 回调里 expect
  /// （group 回调是声明期执行的，此时还没有测试上下文）。
  void checkAll(
    String groupName,
    List<dynamic> list,
    Object? Function(dynamic c) run,
  ) {
    group(groupName, () {
      for (final c in list) {
        test(c['name'] as String, () {
          expect(
            sig(run(c)),
            sig(c['out']),
            reason: '[$groupName] ${c['name']}',
          );
        });
      }
    });
  }

  checkAll(
    'normalizeList（差分）',
    cases['normalizeList'] as List<dynamic>,
    (c) => normalizeList(c['input']),
  );

  checkAll(
    'buildSnapshot（差分）',
    cases['buildSnapshot'] as List<dynamic>,
    (c) => buildSnapshot(c['input']),
  );

  checkAll('toCardFields（差分）', cases['toCardFields'] as List<dynamic>, (c) {
    final r = toCardFields(c['recipe'], c['id'] as String?);
    return {'title': r.title, 'meta': r.meta};
  });

  checkAll(
    'hasId（差分）',
    cases['hasId'] as List<dynamic>,
    (c) => hasId(c['raw'], c['id'] as String),
  );

  checkAll('addEntry（差分）', cases['addEntry'] as List<dynamic>, (c) {
    final r = addEntry(
      c['raw'],
      c['id'] as String,
      c['type'] as String,
      c['recipe'] == null ? null : (c['recipe'] as Map).cast<String, Object?>(),
      c['savedAt'] as int?,
      c['snap'] == null ? null : (c['snap'] as Map).cast<String, Object?>(),
    );
    return {'list': r.list, 'added': r.added};
  });

  checkAll('removeByIds（差分）', cases['removeByIds'] as List<dynamic>, (c) {
    final ids = c['ids'] == null
        ? null
        : (c['ids'] as List<dynamic>).map((e) => '$e').toList();
    return removeByIds(c['raw'], ids);
  });

  checkAll('resolveList（差分）', cases['resolveList'] as List<dynamic>, (c) {
    final r = resolveList(c['raw'], recipeMaps);
    return {'list': r.list, 'staleIds': r.staleIds};
  });

  checkAll(
    'clearList（差分）',
    cases['clearList'] as List<dynamic>,
    (c) => clearList(),
  );

  group('移植版必须守住的关键契约', () {
    test('★ staleIds 不得用于删除 —— 云收录配方靠快照存活', () {
      final raw = [
        {
          'id': 'cur-cloud',
          'type': 'library',
          'savedAt': 100,
          'snap': {'titleZh': '云收录'},
        },
      ];
      final r = resolveList(raw, recipeMaps);
      expect(r.staleIds, isEmpty, reason: '云收录配方有快照就必须能渲染，绝不能进 staleIds');
      expect(r.list, hasLength(1));
      expect(r.list.first['recipe'], isNotNull);
    });

    test('★ 完全无法渲染的才进 staleIds', () {
      final r = resolveList([
        {'id': 'ghost', 'type': 'library', 'savedAt': 1},
      ], recipeMaps);
      expect(r.staleIds, ['ghost']);
      expect(r.list, isEmpty);
    });

    test('★ 旧结构（无 type）收藏仍可渲染 —— 历史数据不能丢', () {
      final r = resolveList([
        {'id': 's4-era', 'name': 'S4 时期的收藏'},
      ], recipeMaps);
      expect(r.staleIds, isEmpty);
      expect(r.list, hasLength(1));
      expect((r.list.first['recipe'] as Map)['name'], 'S4 时期的收藏');
    });

    test('★ 快照只取白名单字段，不把整条 recipe 塞进 storage', () {
      final snap = buildSnapshot({
        'id': 'x',
        'titleZh': 'T',
        'coverRel': 'c.jpg',
        'params': {'Dynamic Range': 'DR400'},
        'images': ['i.jpg'],
        'url': 'http://example.com',
      })!;
      expect(snap.keys.toSet(), {'titleZh', 'coverRel'});
      expect(snap.containsKey('params'), isFalse);
      expect(snap.containsKey('url'), isFalse);
    });

    test('真实索引规模与黄金一致', () {
      expect(recipeMaps.length, meta['recipeCount']);
    });
  });
}
