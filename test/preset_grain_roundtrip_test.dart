import 'dart:typed_data';

import 'package:film_recipe_advisor/core/ptp/preset_translate.dart';
import 'package:film_recipe_advisor/core/ptp/prop_codec.dart';
import 'package:film_recipe_advisor/core/typec/preset_preview.dart';
import 'package:film_recipe_advisor/core/typec/preset_writer.dart';
import 'package:flutter_test/flutter_test.dart';

import 'preset_writer_test.dart' show FakePresetIo, emptySlot, u16;

/// 来自 X-T50 1.32 的实测：写1后回读6/7；6/7不可直接写入。
class NormalizingGrainIo extends FakePresetIo {
  NormalizingGrainIo(super.slots);

  @override
  Future<bool> writeProp(int propId, Uint8List bytes) async {
    if (propId == 0xD195) {
      final value = ByteData.sublistView(bytes).getUint16(0, Endian.little);
      if (value == 6 || value == 7) return false;
      if (value == 1) {
        final current = slots[selected]![propId]![0];
        return super.writeProp(
          propId,
          u16({4, 5, 7}.contains(current) ? 7 : 6),
        );
      }
    }
    return super.writeProp(propId, bytes);
  }
}

void main() {
  test('颗粒关闭的两种回读编码显示为关，并保留尺寸', () {
    for (final raw in [6, 7]) {
      expect(presetValueLabel(0xD195, u16(raw)), startsWith('关'));
      expect(
        presetValueLabel(0xD195, u16(raw)),
        contains(raw == 6 ? '小' : '大'),
      );
    }
    expect(presetValueLabel(0xD195, u16(8)), contains('未知值'));
  });

  test('已经关闭时保留原始尺寸与编码，不重写颗粒', () async {
    for (final raw in [6, 7]) {
      final io = NormalizingGrainIo({1: emptySlot()..[0xD195] = u16(raw)});
      final writer = PresetWriter(io);
      final backup = await writer.backup(1);
      final plan = writer.plan(
        slot: 1,
        name: '',
        values: PresetUIValues(),
        backup: backup,
        onlyProps: {0xD195},
      );
      expect(plan.changes, isEmpty);
      expect((await writer.write(plan)).ok, isTrue);
      expect(io.slots[1]![0xD195], u16(raw));
    }
  });

  test('颗粒写关后回读6或7不能误报写入失败', () async {
    for (final raw in [2, 4]) {
      final io = NormalizingGrainIo({1: emptySlot()..[0xD195] = u16(raw)});
      final writer = PresetWriter(io);
      final plan = writer.plan(
        slot: 1,
        name: '',
        values: PresetUIValues(),
        backup: await writer.backup(1),
        onlyProps: {0xD195},
      );
      expect((await writer.write(plan)).ok, isTrue);
      expect(io.slots[1]![0xD195], u16(raw == 2 ? 6 : 7));
    }
  });

  test('恢复关闭状态跨尺寸使用可写编码，最终字节必须完全一致', () async {
    for (final raw in [6, 7]) {
      final props = emptySlot()
        ..[0xD18D] = packPTPString('ORIGINAL')
        ..[0xD195] = u16(raw);
      final io = NormalizingGrainIo({1: props});
      final writer = PresetWriter(io);
      final backup = await writer.backup(1);
      io.slots[1]![0xD195] = u16(raw == 6 ? 4 : 2);
      expect(await writer.restore(backup), isEmpty);
      for (final entry in backup.props.entries) {
        expect(io.slots[1]![entry.key], entry.value);
      }
    }
  });
}
