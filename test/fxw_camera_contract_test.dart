/// 只比较两端共享的已知菜单值域，不使用小程序的canWrite状态控制APP硬件流程。
library;

import 'dart:convert';
import 'dart:io';

import 'package:film_recipe_advisor/core/ptp/param_keys.dart';
import 'package:film_recipe_advisor/core/ptp/preset_translate.dart';
import 'package:film_recipe_advisor/core/ptp/recipe_to_preset.dart';
import 'package:flutter_test/flutter_test.dart';

// APP 的白平衡扩展单独固定字节；旧小程序 oracle 的 4394 项保持不变。
// 0x8020/0x8021 来源见 docs/Type-C-安全写入与恢复-20261020.md。
// 只接受这些精确原文，不把其他条件/自定义项从 reviewFields 中豁免。
const _appWhiteBalanceExtensions = <String, (String, String, String)>{
  'Daylight (Fujifilm calls it “Fine” for some reason) , -1 Red & -4 Blue': (
    '0400',
    'ffff',
    'fcff',
  ),
  'Auto White Priority, +3 Red & -5 Blue': ('2080', '0300', 'fbff'),
  'Auto White Priority, +1 Red & -7 Blue': ('2080', '0100', 'f9ff'),
  'Auto Ambience Priority, -6 Red & -5 Blue': ('2180', 'faff', 'fbff'),
  'Auto White Priority, -3 Red & -1 Blue': ('2080', 'fdff', 'ffff'),
  'Auto White Priority, +1 Red & -6 Blue': ('2080', '0100', 'faff'),
  'Auto Ambience Priority, -2 Red & -6 Blue': ('2180', 'feff', 'faff'),
  'Auto Ambience Priority, -1 Red & -6 Blue': ('2180', 'ffff', 'faff'),
  'Auto White Priority, +2 Red & -4 Blue': ('2080', '0200', 'fcff'),
  'Auto Ambience Priority, +1 Red & -3 Blue': ('2180', '0100', 'fdff'),
  'Auto White Priority, +2 Red & -3 Blue': ('2080', '0200', 'fdff'),
};

// 本次明确的用户策略：只缺尺寸时补小，仍分别核对弱/强的真实D195字节。
// 两条完整组合的旧机型说明也固定为原文已经指定的小，不重写旧oracle。
const _appGrainExtensions = <String, String>{
  'Weak': '0200',
  'Strong': '0300',
  'Strong, Small ( Strong for those cameras without Grain Size)': '0300',
  'Weak, Small — Weak for X-T3/X-T30': '0200',
};

const _rangePriorityAliases = {
  'D-Range Priority Auto',
  'D-Range Priority Strong',
  'DR-P Strong',
  'D-Range Priority (DR-P) Auto',
};

void main() {
  final file = File('test/golden/fxw_camera_contract.json');
  late Map<String, dynamic> fixture;
  setUpAll(() {
    expect(
      file.existsSync(),
      isTrue,
      reason: '先运行tool/gen_fxw_camera_contract.mjs',
    );
    fixture = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  });
  test('360条夹具逐条绑定实际APP资产参数与编译器源码哈希', () {
    final meta = fixture['_meta'] as Map;
    expect(meta['count'], 360);
    expect(meta['paramsSha256'], matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(meta['compilerSha256'], matches(RegExp(r'^[0-9a-f]{64}$')));
    final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();
    expect(cases, hasLength(360));
    final assets = jsonDecode(
      File('assets/data/recipes.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final recipes = (assets['recipes'] as List).cast<Map<String, dynamic>>();
    expect(recipes, hasLength(360));
    final byId = {for (final row in recipes) row['id']: row};
    expect(byId, hasLength(360), reason: '实际APP资产不得含重复id');
    expect(cases.map((row) => row['id']).toSet(), hasLength(360));
    expect(cases.map((row) => row['id']).toSet(), byId.keys.toSet());
    for (final row in cases) {
      expect(
        byId[row['id']]!['params'],
        row['params'],
        reason: '${row['id']}资产参数与oracle输入不一致',
      );
    }
  });
  test('360条共享属性的显式范围、属性集合和字节与离线oracle一致', () {
    final issues = <String>[];
    var compared = 0;
    var extended = 0;
    var grainExtended = 0;
    final shared = (fixture['_meta']['sharedPropertyCodes'] as List)
        .cast<String>()
        .toSet();
    for (final raw in fixture['cases'] as List) {
      final row = raw as Map;
      final mapping = mapRecipeParamsToPreset(
        (row['params'] as Map).cast<String, Object?>(),
      );
      final actual = <String, String>{};
      for (final property in translateUIToPresetProps(mapping.values)) {
        if (!mapping.affectedPropIds.contains(property.id)) continue;
        final code = '0x${property.id.toRadixString(16).toUpperCase()}';
        if (!shared.contains(code)) continue;
        actual[code] = property.bytes
            .map((b) => b.toRadixString(16).padLeft(2, '0'))
            .join();
      }
      final baseline = (row['expectedWrites'] as Map).cast<String, String>();
      compared += baseline.length;
      final expected = Map<String, String>.from(baseline);
      final wb = _appWhiteBalanceExtensions[row['params']['White Balance']];
      if (wb != null) {
        // 旧 oracle 未识别的新模式用独立编码基线校验，不能忽略新增属性。
        expect(
          baseline.keys.where(
            (key) => const {'0xD199', '0xD19A', '0xD19B'}.contains(key),
          ),
          isEmpty,
        );
        expected.addAll({'0xD199': wb.$1, '0xD19A': wb.$2, '0xD19B': wb.$3});
        extended += 3;
      }
      final grain =
          _appGrainExtensions[row['params']['Grain Effect'] ??
              row['params']['Grain']];
      if (grain != null) {
        expect(baseline, isNot(contains('0xD195')));
        expected['0xD195'] = grain;
        grainExtended++;
      }
      if (actual.length != expected.length ||
          expected.entries.any((e) => actual[e.key] != e.value)) {
        issues.add('${row['id']}\n期望 $expected\n实际 $actual');
      }
    }
    expect(compared, 4394, reason: '冻结快照不得意外丢失共享属性');
    expect(extended, 36, reason: '12条明确白平衡扩展的36个字节属性必须完整校验');
    expect(grainExtended, 112, reason: '110条缺尺寸和2条明确组合说明必须核对具体D195字节');
    expect(
      issues,
      isEmpty,
      reason: '${issues.length}条不一致，前8条：\n${issues.take(8).join('\n')}',
    );
  });
  test('oracle待定字段仍保留原文，不以基础型或首个数值冒充成功', () {
    final issues = <String>[];
    for (final raw in fixture['cases'] as List) {
      final row = raw as Map;
      final mapping = mapRecipeParamsToPreset(
        (row['params'] as Map).cast<String, Object?>(),
      );
      for (final blocked in row['reviewFields'] as List) {
        final item = blocked as Map;
        final label =
            item['key'] == 'Dynamic Range' &&
                _rangePriorityAliases.contains(item['value'])
            ? 'D Range Priority'
            : canonicalParamKey(item['key'] as String) ?? item['key'];
        if (label == 'White Balance' &&
            _appWhiteBalanceExtensions.containsKey(item['value'])) {
          // 原文仍保留在映射说明中；目标字节由上一项测试逐个核对。
          expect(
            mapping.mapped.any(
              (m) =>
                  m.label == label && m.detail.startsWith('${item['value']} →'),
            ),
            isTrue,
            reason: '${row['id']}新增白平衡映射不能丢失原文',
          );
          continue;
        }
        if (label == 'Grain Effect' &&
            _appGrainExtensions.containsKey(item['value'])) {
          final field = mapping.mapped.singleWhere((m) => m.label == label);
          expect(field.detail, startsWith('${item['value']} →'));
          if (item['value'] == 'Weak' || item['value'] == 'Strong') {
            expect(field.detail, contains('尺寸按小补全'));
          }
          continue;
        }
        if (!mapping.unmapped.any(
          (u) => u.label == label && u.rawValue == item['value'],
        )) {
          issues.add('${row['id']}: ${item['key']}=${item['value']}');
        }
      }
    }
    expect(
      issues,
      isEmpty,
      reason: '${issues.length}处原文未保留：${issues.take(10).join('\n')}',
    );
  });
}
