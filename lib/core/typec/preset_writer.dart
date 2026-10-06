/// 机身预设槽的写入编排：备份 → 差异写入 → 校验 → 回滚。
///
/// 设计要点：
///
/// 1. **只写需要改的寄存器**。真机实测表明单独写一个属性即可生效
///    （见 docs/Type-C-PTP-验证记录.md §7.4 结论 2），因此不必像 FilmKit 那样
///    整块重写 0xD18E–0xD1A5。好处：不误触 `0xD193/0xD194/0xD19C` 这些
///    条件寄存器（写入会被拒），事务数也大幅减少。
///
/// 2. **写入前必须先备份**。备份是回滚的唯一依据，且走**原始字节**（不经 UI 译码），
///    因此连 UI 表达不了的值（如颗粒=6）也能准确还原。
///
/// 3. **失败必须如实上报**。单项写入被拒不算致命（相机对条件属性本就会拒绝），
///    但必须逐条列出来，不能静默吞掉。
///
/// 4. 通过 [PresetIo] 抽象与 USB 解耦，便于用假实现做离线测试
///    （尤其是失败与回滚路径）。
library;

import 'dart:typed_data';

import '../ptp/fuji_session.dart';
import '../ptp/preset_translate.dart';
import '../ptp/prop_codec.dart' show packPTPString;

/// 与相机之间的最小 IO 契约。真实实现见 `FujiSessionPresetIo`。
abstract class PresetIo {
  /// 选择槽位（写 0xD18C），返回是否成功。
  Future<bool> selectSlot(int slot);

  /// 读取一个属性；失败返回 null。
  Future<RawProp?> readProp(int propId);

  /// 写入一个属性；返回是否被接受。
  Future<bool> writeProp(int propId, Uint8List bytes);
}

/// 把 [FujiSession] 适配成 [PresetIo]。
///
/// 单独一层是为了让 `preset_writer.dart` 不直接依赖 USB/PTP 具体类型。
class FujiSessionPresetIo implements PresetIo {
  FujiSessionPresetIo(this.session);

  final FujiSession session;

  @override
  Future<bool> selectSlot(int slot) => session.writePropU16(0xD18C, slot);

  @override
  Future<RawProp?> readProp(int propId) => session.readProp(propId);

  @override
  Future<bool> writeProp(int propId, Uint8List bytes) =>
      session.writePropRaw(propId, bytes);
}

/// 一个槽的原始快照。
///
/// 保存**原始字节**而非解码值 —— 回滚必须逐字节还原，包括 UI 表达不了的值。
class SlotBackup {
  SlotBackup({required this.slot, required this.props, required this.takenAt});

  final int slot;

  /// 寄存器地址 → 原始字节（含 `0xD18D` 名称）。
  final Map<int, Uint8List> props;

  final DateTime takenAt;

  int get fieldCount => props.length;

  @override
  String toString() =>
      'C$slot 备份（${props.length} 项，${takenAt.toIso8601String()}）';
}

/// 单条改动。
class PresetChange {
  const PresetChange({
    required this.propId,
    required this.label,
    required this.before,
    required this.after,
  });

  final int propId;
  final String label;
  final Uint8List before;
  final Uint8List after;

  @override
  String toString() =>
      '$label（0x${propId.toRadixString(16).toUpperCase()}）：${_hex(before)} → ${_hex(after)}';
}

/// 写入计划。
class PresetWritePlan {
  const PresetWritePlan({
    required this.slot,
    required this.name,
    required this.changes,
  });

  final int slot;

  /// 预设名称（写入 `0xD18D`）。
  final String name;

  /// 需要改动的寄存器（已经过 diff，只含真正变化的项）。
  final List<PresetChange> changes;

  bool get isEmpty => changes.isEmpty && name.isEmpty;

  @override
  String toString() => 'C$slot「$name」：${changes.length} 项改动';
}

/// 单项写入结果。
class PropWriteOutcome {
  const PropWriteOutcome(this.propId, this.label, this.accepted);

  final int propId;
  final String label;
  final bool accepted;

  @override
  String toString() => '$label：${accepted ? "已写入" : "**被相机拒绝**"}';
}

/// 一次写入的完整结果。
class PresetWriteResult {
  const PresetWriteResult({
    required this.slot,
    required this.written,
    required this.rejected,
    required this.nameWritten,
    required this.verified,
    required this.verifyMismatches,
    this.usedName = '',
    this.nameFallbackUsed = false,
  });

  final int slot;
  final List<PropWriteOutcome> written;
  final List<PropWriteOutcome> rejected;
  final bool nameWritten;

  /// 实际写入成功的名称（可能是回退名）。
  final String usedName;

  /// 是否用了回退名（原名被相机拒绝）。
  final bool nameFallbackUsed;

  /// 写入后逐字节回读是否与期望一致。
  final bool verified;

  /// 校验不一致的项（人类可读描述）。
  final List<String> verifyMismatches;

  bool get ok => verified && nameWritten && verifyMismatches.isEmpty;

  @override
  String toString() =>
      'C$slot：写入 ${written.length} 项，被拒 ${rejected.length} 项，'
      '名称${nameWritten ? "已写($usedName)" : "未写"}，校验${verified ? "通过" : "失败"}';
}

/// 寄存器地址 → 中文标签（用于展示）。
const Map<int, String> presetPropLabels = {
  0xD18C: '槽位选择',
  0xD18D: '预设名称',
  0xD18E: '图像尺寸',
  0xD18F: '图像质量',
  0xD190: '动态范围',
  0xD191: '保留(0xD191)',
  0xD192: '胶片模拟',
  0xD193: '单色 暖冷',
  0xD194: '单色 品红-绿',
  0xD195: '颗粒效果',
  0xD196: '彩色效果',
  0xD197: '彩色FX蓝色',
  0xD198: '磨皮',
  0xD199: '白平衡',
  0xD19A: '白平衡漂移 R',
  0xD19B: '白平衡漂移 B',
  0xD19C: '色温',
  0xD19D: '高光色调',
  0xD19E: '阴影色调',
  0xD19F: '色彩',
  0xD1A0: '锐度',
  0xD1A1: '高ISO降噪',
  0xD1A2: '清晰度',
  0xD1A3: '长曝降噪',
  0xD1A4: '色彩空间',
  0xD1A5: '保留(0xD1A5)',
};

String presetPropLabel(int id) =>
    presetPropLabels[id] ?? '0x${id.toRadixString(16).toUpperCase()}';

/// 预设参数寄存器区间。
const int presetParamFirst = 0xD18E;
const int presetParamLast = 0xD1A5;

/// 写入编排器。
class PresetWriter {
  PresetWriter(this.io);

  final PresetIo io;

  /// 读取一个槽的完整原始内容（名称 + 24 个参数寄存器）。
  ///
  /// **这是写入前的强制前置步骤**：没有备份就没有回滚。
  Future<SlotBackup> backup(int slot) async {
    final selected = await io.selectSlot(slot);
    if (!selected) {
      throw PresetIoException('选槽 C$slot 失败，无法备份');
    }
    final props = <int, Uint8List>{};
    final name = await io.readProp(0xD18D);
    if (name != null) props[0xD18D] = name.bytes;
    for (var pid = presetParamFirst; pid <= presetParamLast; pid++) {
      final p = await io.readProp(pid);
      if (p != null) props[pid] = p.bytes;
    }
    return SlotBackup(slot: slot, props: props, takenAt: DateTime.now());
  }

  /// 根据备份与目标值算出**只含真正变化项**的写入计划。
  ///
  /// [values] 是配方映射出的目标值；[base] 是刚备份的原始属性
  /// （`translateUIToPresetProps` 需要它来回填未知寄存器）。
  ///
  /// ⚠️ [onlyProps] 是**必须传**的：它限定只考虑配方明确指定的寄存器。
  /// 配方没写的项在 [values] 里仍是默认值，若无差别地整块写入，
  /// 就会把相机上用户原本的设置覆盖成默认值。
  PresetWritePlan plan({
    required int slot,
    required String name,
    required PresetUIValues values,
    required SlotBackup backup,
    required Set<int> onlyProps,
  }) {
    // 用备份构造 base，传入翻译层
    final baseProps = <RawProp>[
      for (final e in backup.props.entries) RawProp(id: e.key, bytes: e.value),
    ];
    final targets = translateUIToPresetProps(values, baseProps);

    final changes = <PresetChange>[];
    for (final t in targets) {
      // 配方没有指定这个寄存器 → 保持相机当前值，绝不覆盖
      if (!onlyProps.contains(t.id)) continue;
      final before = backup.props[t.id];
      // 备份里没有该寄存器（相机不支持）→ 不写
      if (before == null) continue;
      if (_sameBytes(before, t.bytes)) continue;
      changes.add(
        PresetChange(
          propId: t.id,
          label: presetPropLabel(t.id),
          before: before,
          after: t.bytes,
        ),
      );
    }
    return PresetWritePlan(slot: slot, name: name, changes: changes);
  }

  /// 执行写入计划：选槽 → 写名称 → 逐项写参数 → 回读校验。
  ///
  /// 单项被拒**不中断**（相机对条件属性本就会拒绝），但会如实记入
  /// [PresetWriteResult.rejected]。只有选槽失败才是致命错误。
  Future<PresetWriteResult> write(
    PresetWritePlan plan, {
    String? nameFallback,
  }) async {
    final selected = await io.selectSlot(plan.slot);
    if (!selected) {
      throw PresetIoException('选槽 C${plan.slot} 失败，未做任何修改');
    }

    // 名称：先写原名；被拒则退到 ASCII 安全名。
    // 富士机身的预设名键盘字符集有限，含中文或符号的名字可能被拒，
    // 但**名称失败不影响参数写入**，所以只降级、不中止。
    var nameWritten = false;
    var usedName = '';
    var nameFallbackUsed = false;
    if (plan.name.isNotEmpty) {
      nameWritten = await io.writeProp(0xD18D, packPTPString(plan.name));
      if (nameWritten) {
        usedName = plan.name;
      } else if (nameFallback != null &&
          nameFallback.isNotEmpty &&
          nameFallback != plan.name) {
        nameWritten = await io.writeProp(0xD18D, packPTPString(nameFallback));
        if (nameWritten) {
          usedName = nameFallback;
          nameFallbackUsed = true;
        }
      }
    }

    final written = <PropWriteOutcome>[];
    final rejected = <PropWriteOutcome>[];
    for (final c in plan.changes) {
      final ok = await io.writeProp(c.propId, c.after);
      final outcome = PropWriteOutcome(c.propId, c.label, ok);
      if (ok) {
        written.add(outcome);
      } else {
        rejected.add(outcome);
      }
    }

    // 校验：只校验相机接受了写入的项 + 名称
    final mismatches = <String>[];
    for (final c in plan.changes) {
      if (rejected.any((r) => r.propId == c.propId)) continue;
      final now = await io.readProp(c.propId);
      if (now == null) {
        mismatches.add('${c.label}：写入后读不回来');
        continue;
      }
      if (!_sameBytes(now.bytes, c.after)) {
        mismatches.add('${c.label}：期望 ${_hex(c.after)}，实际 ${_hex(now.bytes)}');
      }
    }
    if (plan.name.isNotEmpty && nameWritten) {
      final n = await io.readProp(0xD18D);
      if (n == null || n.bytes.isEmpty) {
        mismatches.add('预设名称：写入后读不回来');
      }
    }

    return PresetWriteResult(
      slot: plan.slot,
      written: written,
      rejected: rejected,
      nameWritten: nameWritten,
      verified: mismatches.isEmpty,
      verifyMismatches: mismatches,
      usedName: usedName,
      nameFallbackUsed: nameFallbackUsed,
    );
  }

  /// 按备份**逐字节**还原一个槽。
  ///
  /// 返回未能还原的项（正常情况下应为空）。
  Future<List<String>> restore(SlotBackup backup) async {
    final selected = await io.selectSlot(backup.slot);
    if (!selected) {
      throw PresetIoException('选槽 C${backup.slot} 失败，无法回滚');
    }

    final failed = <String>[];
    for (final e in backup.props.entries) {
      if (e.value.isEmpty) continue;
      final ok = await io.writeProp(e.key, e.value);
      if (!ok) failed.add(presetPropLabel(e.key));
    }

    // 回读校验：逐字节比对
    final mismatches = <String>[];
    for (final e in backup.props.entries) {
      final now = await io.readProp(e.key);
      if (now == null) {
        mismatches.add('${presetPropLabel(e.key)}：读不回来');
        continue;
      }
      if (!_sameBytes(now.bytes, e.value)) {
        mismatches.add(
          '${presetPropLabel(e.key)}：备份 ${_hex(e.value)}，实际 ${_hex(now.bytes)}',
        );
      }
    }
    return mismatches;
  }
}

class PresetIoException implements Exception {
  PresetIoException(this.message);

  final String message;

  @override
  String toString() => 'PresetIoException: $message';
}

bool _sameBytes(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

String _hex(Uint8List b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
