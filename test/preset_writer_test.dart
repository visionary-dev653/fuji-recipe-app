/// `preset_writer.dart` 的离线测试。
///
/// 用假 [PresetIo] 覆盖真实的相机行为（含**失败注入**），
/// 重点验证三类高危路径：
/// 1. **只写配方明确指定的寄存器** —— 否则会把相机上用户原有的设置覆盖成默认值
/// 2. 相机拒绝单项写入时如实上报，不静默吞掉
/// 3. 备份与回滚逐字节保真
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/ptp/preset_translate.dart';
import 'package:film_recipe_advisor/core/ptp/recipe_to_preset.dart';
import 'package:film_recipe_advisor/core/typec/preset_writer.dart';

// ── 假 IO：模拟一台相机 ──────────────────────────────────────────────────

class FakePresetIo implements PresetIo {
  FakePresetIo(this.slots);

  /// 槽位 → 寄存器 → 原始字节
  final Map<int, Map<int, Uint8List>> slots;

  int selected = -1;

  /// 这些寄存器地址的写入会被"相机"拒绝（模拟条件属性）。
  final Set<int> rejectWrites = {};

  /// 选槽是否失败。
  bool failSelect = false;

  /// 模拟相机拒绝含非 ASCII 字符的预设名（富士机身键盘字符集有限）。
  bool rejectNonAsciiName = false;

  final List<String> log = [];

  @override
  Future<bool> selectSlot(int slot) async {
    if (failSelect) {
      log.add('select $slot 被拒');
      return false;
    }
    selected = slot;
    log.add('select $slot');
    return true;
  }

  @override
  Future<RawProp?> readProp(int propId) async {
    final m = slots[selected];
    final b = m?[propId];
    return b == null ? null : RawProp(id: propId, bytes: b);
  }

  @override
  Future<bool> writeProp(int propId, Uint8List bytes) async {
    if (propId == 0xD18D && rejectNonAsciiName) {
      // PTP 字符串：首字节是字符数，随后是 UTF-16LE 码元
      final len = bytes.isEmpty ? 0 : bytes[0];
      var nonAscii = false;
      for (var i = 1; i + 1 < bytes.length && i < 1 + len * 2; i += 2) {
        if (bytes[i] > 0x7F) nonAscii = true;
      }
      if (nonAscii) {
        log.add('write 名称 被拒（非 ASCII）');
        return false;
      }
    }
    if (rejectWrites.contains(propId)) {
      log.add('write 0x${propId.toRadixString(16)} 被拒');
      return false;
    }
    slots[selected]?[propId] = bytes;
    log.add('write 0x${propId.toRadixString(16)}');
    return true;
  }
}

Uint8List u16(int v) => Uint8List.fromList([v & 0xFF, (v >> 8) & 0xFF]);
Uint8List i16(int v) => u16(v < 0 ? v + 0x10000 : v);

/// 构造一个"空槽"，数值取自真机扫描到的实际内容。
Map<int, Uint8List> emptySlot() => {
  0xD18D: Uint8List.fromList([0x01, 0x00, 0x00]), // 空名称
  0xD18E: u16(7),
  0xD18F: u16(2),
  0xD190: u16(100),
  0xD191: u16(0),
  0xD192: u16(0x01), // Provia
  0xD193: u16(0),
  0xD194: u16(0),
  0xD195: u16(6), // 颗粒（UI 表达不了的值）
  0xD196: u16(1),
  0xD197: u16(1),
  0xD198: u16(1),
  0xD199: u16(0x0002), // Auto
  0xD19A: i16(0),
  0xD19B: i16(0),
  0xD19C: u16(10000),
  0xD19D: i16(0),
  0xD19E: i16(0),
  0xD19F: i16(0),
  0xD1A0: i16(0),
  0xD1A1: u16(0x2000),
  0xD1A2: i16(0),
  0xD1A3: u16(1),
  0xD1A4: u16(1),
  0xD1A5: u16(7),
};

void main() {
  group('备份', () {
    test('读出名称 + 24 个参数寄存器', () async {
      final io = FakePresetIo({7: emptySlot()});
      final w = PresetWriter(io);
      final b = await w.backup(7);
      expect(b.slot, 7);
      expect(b.fieldCount, 25);
      expect(b.props.containsKey(0xD18D), isTrue);
      expect(b.props.containsKey(0xD18E), isTrue);
      expect(b.props.containsKey(0xD1A5), isTrue);
    });

    test('选槽失败时抛错，而不是返回一个空备份', () async {
      final io = FakePresetIo({7: emptySlot()})..failSelect = true;
      final w = PresetWriter(io);
      expect(() => w.backup(7), throwsA(isA<PresetIoException>()));
    });
  });

  group('写入计划：只写配方明确指定的寄存器', () {
    test('★ 配方未提及的字段一律不进计划（否则会覆盖用户设置）', () async {
      final io = FakePresetIo({7: emptySlot()});
      final w = PresetWriter(io);
      final b = await w.backup(7);

      // 只映射了胶片模拟与动态范围
      final m = mapRecipeParamsToPreset({
        'Film Simulation': 'Classic Chrome',
        'Dynamic Range': 'DR400',
      });
      final plan = w.plan(
        slot: 7,
        name: 'TEST',
        values: m.values,
        backup: b,
        onlyProps: m.affectedPropIds,
      );

      final ids = plan.changes.map((c) => c.propId).toSet();
      expect(
        ids,
        {0xD190, 0xD192},
        reason:
            '只应包含配方指定的 DR 与胶片模拟；'
            '颗粒(0xD195)等未指定字段绝不能进计划',
      );

      // 反向验证：空槽的颗粒是 6，而 PresetUIValues 默认会让它变成别的值，
      // 若不加 onlyProps 限制就会误写 —— 这里确认它没被写进去。
      expect(ids, isNot(contains(0xD195)));
    });

    test('差异计算：目标与现状相同的项不进计划', () async {
      final io = FakePresetIo({7: emptySlot()});
      final w = PresetWriter(io);
      final b = await w.backup(7);

      // 空槽本来就是 Provia + DR100
      final m = mapRecipeParamsToPreset({
        'Film Simulation': 'Provia',
        'Dynamic Range': 'DR100',
      });
      final plan = w.plan(
        slot: 7,
        name: '',
        values: m.values,
        backup: b,
        onlyProps: m.affectedPropIds,
      );
      expect(plan.changes, isEmpty, reason: '值没变就不该写');
    });

    test('备份里不存在的寄存器不会进计划（相机不支持）', () async {
      final slot = emptySlot()..remove(0xD19F); // 模拟相机不支持"色彩"
      final io = FakePresetIo({7: slot});
      final w = PresetWriter(io);
      final b = await w.backup(7);

      final m = mapRecipeParamsToPreset({'Color': '+4'});
      final plan = w.plan(
        slot: 7,
        name: '',
        values: m.values,
        backup: b,
        onlyProps: m.affectedPropIds,
      );
      expect(plan.changes.any((c) => c.propId == 0xD19F), isFalse);
    });
  });

  group('写入', () {
    test('名称与参数写入后逐项校验通过', () async {
      final io = FakePresetIo({7: emptySlot()});
      final w = PresetWriter(io);
      final b = await w.backup(7);

      final m = mapRecipeParamsToPreset({
        'Film Simulation': 'Classic Chrome',
        'Dynamic Range': 'DR400',
      });
      final plan = w.plan(
        slot: 7,
        name: 'MYRECIPE',
        values: m.values,
        backup: b,
        onlyProps: m.affectedPropIds,
      );
      final r = await w.write(plan);

      expect(r.ok, isTrue, reason: r.verifyMismatches.join('; '));
      expect(r.nameWritten, isTrue);
      expect(r.written, hasLength(2));
      expect(r.rejected, isEmpty);

      // 相机侧确实变了
      expect(io.slots[7]![0xD192], u16(0x0B));
      expect(io.slots[7]![0xD190], u16(400));
    });

    test('相机拒绝的项如实上报，不静默吞掉', () async {
      final io = FakePresetIo({7: emptySlot()});
      io.rejectWrites.add(0xD19C); // 模拟"色温仅在 WB=色温时可写"
      final w = PresetWriter(io);
      final b = await w.backup(7);

      final m = mapRecipeParamsToPreset({
        'Film Simulation': 'Velvia',
        'White Balance': '4200K, -2 Red & -5 Blue',
      });
      final plan = w.plan(
        slot: 7,
        name: '',
        values: m.values,
        backup: b,
        onlyProps: m.affectedPropIds,
      );
      final r = await w.write(plan);

      expect(r.rejected.map((x) => x.propId), contains(0xD19C));
      // 其余项仍应写入成功
      expect(r.written, isNotEmpty);
      // 被拒项不参与校验，因此整体校验仍可能通过
      expect(r.verifyMismatches, isEmpty);
    });

    test('★ 原名含中文被拒时退用 ASCII 名，且如实标记回退', () async {
      final io = FakePresetIo({7: emptySlot()})..rejectNonAsciiName = true;
      final w = PresetWriter(io);
      final b = await w.backup(7);

      final m = mapRecipeParamsToPreset({'Film Simulation': 'Velvia'});
      final plan = w.plan(
        slot: 7,
        name: 'Bayer · X-T200 · 仿胶片·冷调',
        values: m.values,
        backup: b,
        onlyProps: m.affectedPropIds,
      );
      final r = await w.write(plan, nameFallback: 'BAYER X-T200 ANALOG');

      expect(r.nameWritten, isTrue);
      expect(r.nameFallbackUsed, isTrue);
      expect(r.usedName, 'BAYER X-T200 ANALOG');
      // 参数不受名称失败影响
      expect(r.written, isNotEmpty);
      expect(r.verified, isTrue);
    });

    test('没有回退名且原名被拒 → 如实报 nameWritten=false，参数照写', () async {
      final io = FakePresetIo({7: emptySlot()})..rejectNonAsciiName = true;
      final w = PresetWriter(io);
      final b = await w.backup(7);

      final m = mapRecipeParamsToPreset({'Film Simulation': 'Velvia'});
      final plan = w.plan(
        slot: 7,
        name: '中文名',
        values: m.values,
        backup: b,
        onlyProps: m.affectedPropIds,
      );
      final r = await w.write(plan);

      expect(r.nameWritten, isFalse);
      expect(r.ok, isFalse, reason: '名称没写成功就不该报「全部成功」');
      expect(r.written, isNotEmpty, reason: '参数仍应写入');
    });

    test('选槽失败 → 抛错且不做任何写入', () async {
      final io = FakePresetIo({7: emptySlot()});
      final w = PresetWriter(io);
      final b = await w.backup(7);
      io.failSelect = true;

      final m = mapRecipeParamsToPreset({'Film Simulation': 'Velvia'});
      final plan = w.plan(
        slot: 7,
        name: '',
        values: m.values,
        backup: b,
        onlyProps: m.affectedPropIds,
      );
      expect(() => w.write(plan), throwsA(isA<PresetIoException>()));
    });
  });

  group('回滚', () {
    test('逐字节还原，且回读校验通过', () async {
      final io = FakePresetIo({7: emptySlot()});
      final w = PresetWriter(io);
      final b = await w.backup(7);

      // 先改一通
      final m = mapRecipeParamsToPreset({
        'Film Simulation': 'Classic Chrome',
        'Dynamic Range': 'DR400',
        'Highlight': '+2',
      });
      final plan = w.plan(
        slot: 7,
        name: 'X',
        values: m.values,
        backup: b,
        onlyProps: m.affectedPropIds,
      );
      await w.write(plan);
      expect(io.slots[7]![0xD192], isNot(u16(0x01)));

      // 再回滚
      final mismatches = await w.restore(b);
      expect(mismatches, isEmpty, reason: mismatches.join('; '));
      expect(io.slots[7]![0xD192], u16(0x01), reason: '胶片模拟应还原为 Provia');
      expect(io.slots[7]![0xD190], u16(100), reason: '动态范围应还原');
      expect(io.slots[7]![0xD195], u16(6), reason: 'UI 表达不了的颗粒=6 也要还原');
    });

    test('回滚能检出"没还原成功"的情况', () async {
      final io = FakePresetIo({7: emptySlot()});
      final w = PresetWriter(io);
      final b = await w.backup(7);

      // 让 0xD192 的写入被拒 → 回滚时还原不了
      io.rejectWrites.add(0xD192);
      io.slots[7]![0xD192] = u16(0x0B); // 假装它现在是 Classic Chrome

      final mismatches = await w.restore(b);
      expect(mismatches, isNotEmpty);
      expect(mismatches.first, contains('胶片模拟'));
    });
  });

  group('寄存器标签', () {
    test('常用地址有中文标签，未知地址回落到十六进制', () {
      expect(presetPropLabel(0xD192), '胶片模拟');
      expect(presetPropLabel(0xD190), '动态范围');
      expect(presetPropLabel(0xD1A1), '高ISO降噪');
      expect(presetPropLabel(0xD999), '0xD999');
    });
  });
}
