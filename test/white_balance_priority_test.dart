import 'dart:convert';
import 'dart:io';

import 'package:film_recipe_advisor/core/ptp/preset_translate.dart';
import 'package:film_recipe_advisor/core/ptp/recipe_to_preset.dart';
import 'package:film_recipe_advisor/core/typec/preset_writer.dart';
import 'package:flutter_test/flutter_test.dart';

import 'preset_writer_test.dart' show FakePresetIo, emptySlot, i16;

void main() {
  test('截图中的白色优先保留独立模式和两轴偏移', () {
    final mapping = mapRecipeParamsToPreset({
      'White Balance': '白色优先, R-2, B+1',
    });
    expect(mapping.unmapped, isEmpty);
    expect(mapping.values.whiteBalance, 0x8020);
    expect(mapping.values.wbShiftR, -2);
    expect(mapping.values.wbShiftB, 1);
    expect(mapping.affectedPropIds, {0xD199, 0xD19A, 0xD19B});
    final props = translateUIToPresetProps(mapping.values, const []);
    expect(props.singleWhere((p) => p.id == 0xD199).bytes, [0x20, 0x80]);
    expect(props.singleWhere((p) => p.id == 0xD19A).bytes, [0xFE, 0xFF]);
    expect(props.singleWhere((p) => p.id == 0xD19B).bytes, [1, 0]);
    expect(props.any((p) => p.id == 0xD19C), isFalse);
  });

  test('中英文优先模式精确映射，不降级为普通Auto', () {
    final names = {
      '白色优先': 0x8020,
      'AUTO 白色优先': 0x8020,
      '自动白色优先': 0x8020,
      'Auto White Priority': 0x8020,
      'Auto (White Priority)': 0x8020,
      'WB AUTO WHITE PRIORITY': 0x8020,
      'White Priority': 0x8020,
      '氛围优先': 0x8021,
      '环境优先': 0x8021,
      'AUTO 环境优先': 0x8021,
      '自动氛围优先': 0x8021,
      'Auto Ambience Priority': 0x8021,
      'Auto Ambiance Priority': 0x8021,
      'Auto (Ambience Priority)': 0x8021,
      'WB AUTO AMBIENCE PRIORITY': 0x8021,
      'Ambience Priority': 0x8021,
    };
    for (final entry in names.entries) {
      final parsed = parseWhiteBalance('${entry.key}，R-2，B+1');
      expect(parsed, isNotNull, reason: entry.key);
      expect(parsed!.mode, entry.value, reason: entry.key);
      expect(parsed.shiftR, -2, reason: entry.key);
      expect(parsed.shiftB, 1, reason: entry.key);
    }
  });

  test('模式明确而偏移未指定时，不生成默认归零写入', () {
    expect(
      mapRecipeParamsToPreset({'White Balance': 'AUTO 白色优先'}).affectedPropIds,
      {0xD199},
    );
    expect(
      mapRecipeParamsToPreset({'White Balance': 'AUTO 环境优先, R-3'})
          .affectedPropIds,
      {0xD199, 0xD19A},
    );
  });

  test('截图配方经实际计划写入和读回，模式重置后仍保持R-2与B+1', () async {
    final slot = emptySlot()
      ..[0xD19A] = i16(-2)
      ..[0xD19B] = i16(1);
    final io = FakePresetIo({7: slot})..resetShiftOnWbWrite = true;
    final writer = PresetWriter(io);
    final backup = await writer.backup(7);
    final mapping = mapRecipeParamsToPreset({'白平衡': '白色优先, R-2, B+1'});
    final plan = writer.plan(
      slot: 7,
      name: 'DALI AUTUMN',
      values: mapping.values,
      backup: backup,
      onlyProps: mapping.affectedPropIds,
    );
    final result = await writer.write(plan);
    expect(result.ok, isTrue);
    expect(result.rejected, isEmpty);
    expect(result.verifyMismatches, isEmpty);
    expect(io.slots[7]![0xD199], [0x20, 0x80]);
    expect(io.slots[7]![0xD19A], i16(-2));
    expect(io.slots[7]![0xD19B], i16(1));
  });

  test('真实日光菜单说明不应被误认为条件或备选白平衡', () {
    final mapping = mapRecipeParamsToPreset({
      'White Balance': 'Daylight (Fujifilm calls it “Fine” for some reason) , -1 Red & -4 Blue',
    });
    expect(mapping.unmapped, isEmpty);
    expect(mapping.values.whiteBalance, 0x0004);
    expect(mapping.values.wbShiftR, -1);
    expect(mapping.values.wbShiftB, -4);
  });

  test('真实配方中无条件的优先白平衡均可编译，条件文本仍须明确选择', () {
    var count = 0;
    for (final path in [
      'assets/data/recipes.json',
      'assets/data/curated-recipes.json',
    ]) {
      final root = jsonDecode(File(path).readAsStringSync()) as Map;
      for (final row in root['recipes'] as List) {
        final params = row['params'] as Map;
        final raw = (params['White Balance'] ?? params['白平衡']) as String?;
        if (raw == null ||
            !RegExp(r'priority|优先', caseSensitive: false).hasMatch(raw)) {
          continue;
        }
        final mapping = mapRecipeParamsToPreset({'White Balance': raw});
        if (raw.contains('X100V')) {
          expect(mapping.unmapped, hasLength(1), reason: raw);
        } else {
          expect(mapping.unmapped, isEmpty, reason: raw);
          expect(mapping.affectedPropIds, contains(0xD199), reason: raw);
          count++;
        }
      }
    }
    expect(count, greaterThanOrEqualTo(10));
  });
}
