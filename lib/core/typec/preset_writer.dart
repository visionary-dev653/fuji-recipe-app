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
///    因此关闭状态保留的颗粒尺寸（原始6/7）也能准确还原。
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
import '../ptp/preset_value_codec.dart';
import '../ptp/prop_codec.dart' show packPTPString, parsePTPStringRaw;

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
  Future<bool> selectSlot(int slot) async {
    final accepted = await session.writePropU16(0xD18C, slot);
    if (accepted) await Future<void>.delayed(const Duration(milliseconds: 100));
    return accepted;
  }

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
  SlotBackup({
    required this.slot,
    required Map<int, Uint8List> props,
    required this.takenAt,
  }) : props = Map.unmodifiable({
         for (final e in props.entries) e.key: Uint8List.fromList(e.value),
       });

  final int slot;

  /// 寄存器地址 → 原始字节（含 `0xD18D` 名称）。
  final Map<int, Uint8List> props;

  final DateTime takenAt;

  int get fieldCount => props.length;

  bool get hasCompleteName => _completePresetName(props[0xD18D]);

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
    this.sourceBackup,
    this.targets = const {},
  });

  final int slot;

  /// 预设名称（写入 `0xD18D`）。
  final String name;

  /// 需要改动的寄存器（已经过 diff，只含真正变化的项）。
  final List<PresetChange> changes;

  /// 计划对应的原始备份；手工构造且无备份的计划禁止执行。
  final SlotBackup? sourceBackup;

  /// 所有明确指定的目标（含未变化项），用于完整回读校验。
  final Map<int, Uint8List> targets;

  bool get nameNeedsWrite =>
      name.isNotEmpty &&
      (sourceBackup == null ||
          parsePTPStringRaw(sourceBackup!.props[0xD18D] ?? Uint8List(0)) !=
              name);

  bool get isEmpty => changes.isEmpty && !nameNeedsWrite;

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
    this.nameChanged = false,
    this.nameFallbackUsed = false,
  });

  final int slot;
  final List<PropWriteOutcome> written;
  final List<PropWriteOutcome> rejected;
  final bool nameWritten;

  /// 名称实际发生变化并写入成功；已有相同名称时只校验。
  final bool nameChanged;

  /// 实际写入成功的名称（可能是回退名）。
  final String usedName;

  /// 是否用了回退名（原名被相机拒绝）。
  final bool nameFallbackUsed;

  /// 写入后符合目标值；仅已确认的颗粒关闭读写表示使用定向兼容规则。
  final bool verified;

  /// 校验不一致的项（人类可读描述）。
  final List<String> verifyMismatches;

  bool get ok =>
      verified && nameWritten && rejected.isEmpty && verifyMismatches.isEmpty;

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
  0xD198: '光滑皮肤效果',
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
    await _selectAndVerify(slot);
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
    if (backup.slot != slot) {
      throw PresetIoException('计划槽位与备份不一致');
    }
    if (!backup.hasCompleteName) {
      throw PresetIoException('预设名称缺少完整原始备份，禁止写入');
    }
    for (final pid in onlyProps) {
      if (backup.props[pid]?.isNotEmpty != true) {
        throw PresetIoException('${presetPropLabel(pid)}缺少完整原始备份，禁止写入');
      }
    }
    // 用备份构造 base，传入翻译层
    final baseProps = <RawProp>[
      for (final e in backup.props.entries) RawProp(id: e.key, bytes: e.value),
    ];
    final targets = translateUIToPresetProps(values, baseProps);

    final requestedTargets = <int, Uint8List>{};
    final changes = <PresetChange>[];
    for (final t in targets) {
      // 配方没有指定这个寄存器 → 保持相机当前值，绝不覆盖
      if (!onlyProps.contains(t.id)) continue;
      final before = backup.props[t.id];
      if (before == null) throw PresetIoException('参数缺少备份');
      requestedTargets[t.id] = Uint8List.fromList(t.bytes);
      if (matchesPresetTarget(t.id, before, t.bytes)) continue;
      changes.add(
        PresetChange(
          propId: t.id,
          label: presetPropLabel(t.id),
          before: before,
          after: t.bytes,
        ),
      );
    }
    if (requestedTargets.length != onlyProps.length) {
      throw PresetIoException('部分拟写参数无法生成目标值，禁止不完整写入');
    }
    // WB 模式/色温可能重置两轴漂移。明确值照配方写，未指定轴用备份保留。
    if (changes.any((c) => c.propId == 0xD199 || c.propId == 0xD19C)) {
      for (final pid in [0xD19A, 0xD19B]) {
        final original = backup.props[pid];
        if (original == null || original.isEmpty) {
          throw PresetIoException('${presetPropLabel(pid)}缺少依赖备份，禁止切换白平衡');
        }
        final target = requestedTargets.putIfAbsent(
          pid,
          () => Uint8List.fromList(original),
        );
        if (!changes.any((c) => c.propId == pid)) {
          changes.add(
            PresetChange(
              propId: pid,
              label: presetPropLabel(pid),
              before: original,
              after: target,
            ),
          );
        }
      }
    }
    changes.sort(
      (a, b) => _writeOrder(a.propId).compareTo(_writeOrder(b.propId)),
    );
    return PresetWritePlan(
      slot: slot,
      name: name,
      changes: List.unmodifiable(changes),
      sourceBackup: backup,
      targets: Map.unmodifiable(requestedTargets),
    );
  }

  /// 执行写入计划：选槽 → 写名称 → 逐项写参数 → 回读校验。
  ///
  /// 单项被拒**不中断**（相机对条件属性本就会拒绝），但会如实记入
  /// [PresetWriteResult.rejected]。只有选槽失败才是致命错误。
  Future<PresetWriteResult> write(
    PresetWritePlan plan, {
    String? nameFallback,
  }) async {
    await _preflight(plan);

    // 名称：先写原名；被拒则退到 ASCII 安全名。
    // 富士机身的预设名键盘字符集有限，含中文或符号的名字可能被拒，
    // 但**名称失败不影响参数写入**，所以只降级、不中止。
    var nameWritten = !plan.nameNeedsWrite;
    var usedName = nameWritten ? plan.name : '';
    var nameFallbackUsed = false;
    if (plan.nameNeedsWrite) {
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
    final orderedChanges = [...plan.changes]
      ..sort((a, b) => _writeOrder(a.propId).compareTo(_writeOrder(b.propId)));
    for (final c in orderedChanges) {
      final current = await io.readProp(c.propId);
      // 依赖模式改变后再比较；已达目标的字段无需重复写入。
      if (current != null &&
          matchesPresetTarget(c.propId, current.bytes, c.after)) {
        continue;
      }
      final ok = await io.writeProp(c.propId, c.after);
      final outcome = PropWriteOutcome(c.propId, c.label, ok);
      if (ok) {
        written.add(outcome);
      } else {
        rejected.add(outcome);
      }
    }

    // 被拒项也必须回读；所有明确指定的参数都应符合目标值。
    final mismatches = <String>[];
    for (final e in plan.targets.entries) {
      final label = presetPropLabel(e.key);
      final now = await io.readProp(e.key);
      if (now == null) {
        mismatches.add('$label：写入后读不回来');
      } else if (!matchesPresetTarget(e.key, now.bytes, e.value)) {
        mismatches.add('$label：期望 ${_hex(e.value)}，实际 ${_hex(now.bytes)}');
      }
      if (rejected.any((r) => r.propId == e.key) &&
          !mismatches.any((m) => m.startsWith('$label：'))) {
        mismatches.add('$label：写入被相机拒绝');
      }
    }
    if (plan.name.isNotEmpty && !nameWritten) mismatches.add('预设名称：写入被相机拒绝');
    if (plan.name.isNotEmpty && nameWritten) {
      final n = await io.readProp(0xD18D);
      if (n == null || n.bytes.isEmpty) {
        mismatches.add('预设名称：写入后读不回来');
      } else if (parsePTPStringRaw(n.bytes) != usedName) {
        mismatches.add('预设名称：期望「$usedName」，实际「${parsePTPStringRaw(n.bytes)}」');
      }
    }

    return PresetWriteResult(
      slot: plan.slot,
      written: written,
      rejected: rejected,
      nameWritten: nameWritten,
      nameChanged: plan.nameNeedsWrite && nameWritten,
      verified: mismatches.isEmpty && rejected.isEmpty,
      verifyMismatches: mismatches,
      usedName: usedName,
      nameFallbackUsed: nameFallbackUsed,
    );
  }

  /// 所有前置检查完成前不会写入任何名称/参数。
  Future<void> _preflight(PresetWritePlan plan) async {
    try {
      final backup = plan.sourceBackup;
      if (backup == null || backup.slot != plan.slot) {
        throw PresetIoException('写入计划没有匹配的原始备份');
      }
      for (final change in plan.changes) {
        final original = backup.props[change.propId];
        if (original == null ||
            original.isEmpty ||
            !_sameBytes(original, change.before) ||
            plan.targets[change.propId] == null ||
            !_sameBytes(plan.targets[change.propId]!, change.after)) {
          throw PresetIoException('${change.label}的计划与备份不一致');
        }
      }
      if (!backup.hasCompleteName) {
        throw PresetIoException('预设名称没有完整原始备份');
      }
      await _selectAndVerify(plan.slot);
      // 在写入前再核对原值，防止确认期间机身菜单改动导致回滚覆盖新设置。
      final guardIds = {...plan.targets.keys, if (plan.name.isNotEmpty) 0xD18D};
      for (final pid in guardIds) {
        final current = await io.readProp(pid);
        final original = backup.props[pid];
        if (current == null ||
            original == null ||
            !_sameBytes(current.bytes, original)) {
          throw PresetIoException('${presetPropLabel(pid)}已变化或读不到，请重新备份');
        }
      }
    } catch (error) {
      throw PresetWritePreconditionException(error.toString(), cause: error);
    }
  }

  /// 只重新核验目标和名称；选槽以外不写任何字段。
  Future<List<String>> verifyTargets(PresetWritePlan plan) async {
    await _selectAndVerify(plan.slot);
    final mismatches = <String>[];
    for (final entry in plan.targets.entries) {
      final current = await io.readProp(entry.key);
      if (current == null ||
          !matchesPresetTarget(entry.key, current.bytes, entry.value)) {
        mismatches.add('${presetPropLabel(entry.key)}：当前值未达到原计划目标');
      }
    }
    if (plan.name.isNotEmpty) {
      final current = await io.readProp(0xD18D);
      if (current == null ||
          !_completePresetName(current.bytes) ||
          parsePTPStringRaw(current.bytes) != plan.name) {
        mismatches.add('预设名称：当前名称未达到原计划目标');
      }
    }
    return mismatches;
  }

  /// 按备份**逐字节**还原一个槽。
  ///
  /// 返回未能还原的项（正常情况下应为空）。
  Future<List<String>> restore(SlotBackup backup) async {
    await _selectAndVerify(backup.slot);
    if (!backup.hasCompleteName) return ['预设名称：缺少完整原始备份'];
    // Auto 等模式会拒绝写色温。仅为恢复既有色温暂时使用 Kelvin，
    // 然后还原原 WB 模式与两轴漂移；中途被拒即停止并保留事务。
    final oldTemperature = backup.props[0xD19C];
    if (oldTemperature != null) {
      final currentTemperature = await io.readProp(0xD19C);
      if (currentTemperature == null) return ['色温：恢复前读不回来'];
      if (!_sameBytes(currentTemperature.bytes, oldTemperature)) {
        const dependencies = [0xD199, 0xD19C, 0xD19A, 0xD19B];
        if (dependencies.any((pid) => backup.props[pid]?.length != 2)) {
          return ['白平衡：恢复色温缺少完整模式、色温或漂移备份'];
        }
        final oldMode = backup.props[0xD199]!;
        final kelvin = Uint8List.fromList([0x07, 0x80]);
        if (!_sameBytes(oldMode, kelvin)) {
          for (final step in [
            MapEntry(0xD199, kelvin),
            MapEntry(0xD19C, oldTemperature),
            MapEntry(0xD199, oldMode),
            MapEntry(0xD19A, backup.props[0xD19A]!),
            MapEntry(0xD19B, backup.props[0xD19B]!),
          ]) {
            final failure = await _restoreField(step.key, step.value);
            if (failure != null) return [failure];
          }
        }
      }
    }
    final failed = <String>[];
    final ids = backup.props.keys.toList()
      ..sort((a, b) => _writeOrder(a).compareTo(_writeOrder(b)));
    for (final pid in ids) {
      final expected = backup.props[pid]!;
      if (expected.isEmpty) {
        failed.add('${presetPropLabel(pid)}：原始备份为空');
        continue;
      }
      // 每个字段在依赖写入之后读取，避免模式改变重置相关值造成漏恢复。
      final failure = await _restoreField(pid, expected);
      if (failure != null) failed.add(failure);
    }
    for (final e in backup.props.entries) {
      final now = await io.readProp(e.key);
      if (now == null) {
        failed.add('${presetPropLabel(e.key)}：读不回来');
      } else if (!_sameBytes(now.bytes, e.value)) {
        failed.add(
          '${presetPropLabel(e.key)}：备份 ${_hex(e.value)}，实际 ${_hex(now.bytes)}',
        );
      }
    }
    return failed;
  }

  Future<String?> _restoreField(int pid, Uint8List expected) async {
    final current = await io.readProp(pid);
    if (current == null) return '${presetPropLabel(pid)}：恢复前读不回来';
    if (_sameBytes(current.bytes, expected)) return null;
    final accepted = await io.writeProp(pid, expected);
    var saved = await io.readProp(pid);
    if (pid == 0xD195 &&
        (saved == null || !_sameBytes(saved.bytes, expected))) {
      final compatible = grainOffRestoreValues(expected);
      if (compatible != null) {
        for (final value in compatible) {
          if (!await io.writeProp(pid, packU16(value))) {
            return '${presetPropLabel(pid)}：恢复关闭状态或尺寸被相机拒绝';
          }
        }
        saved = await io.readProp(pid);
      }
    } else if (!accepted) {
      return '${presetPropLabel(pid)}：恢复被相机拒绝';
    }
    if (saved == null || !_sameBytes(saved.bytes, expected)) {
      return '${presetPropLabel(pid)}：恢复回读不一致';
    }
    return null;
  }

  Future<void> _selectAndVerify(int slot) async {
    if (slot < 1 || slot > 7) throw PresetIoException('无效槽位 C$slot');
    if (!await io.selectSlot(slot)) throw PresetIoException('选槽 C$slot 失败');
    final selected = await io.readProp(0xD18C);
    if (selected == null ||
        selected.bytes.length != 2 ||
        ByteData.sublistView(selected.bytes).getUint16(0, Endian.little) !=
            slot) {
      throw PresetIoException('选槽 C$slot 回读不一致，已停止操作');
    }
  }
}

/// 前置检查已证明未开始参数写入，允许放弃旧备份后重新读取。
class PresetWritePreconditionException extends PresetIoException {
  PresetWritePreconditionException(super.message, {this.cause});

  /// 保留通信错误，页面可使失效连接下线；事务仍明确尚未开始写参数。
  final Object? cause;
}

class PresetIoException implements Exception {
  PresetIoException(this.message);

  final String message;

  @override
  String toString() => 'PresetIoException: $message';
}

// 模式优先于依赖字段；名称最后，其他字段保持协议地址顺序。
int _writeOrder(int pid) => switch (pid) {
  0xD192 => 0,
  0xD199 => 1,
  0xD19C => 2,
  0xD19A => 3,
  0xD19B => 4,
  0xD18D => 0xFFFF,
  _ => pid,
};

bool _completePresetName(Uint8List? bytes) {
  if (bytes == null || bytes.isEmpty) return false;
  final count = bytes.first;
  if (count == 0) return true;
  final expected = 1 + count * 2;
  return bytes.length >= expected &&
      bytes[expected - 2] == 0 &&
      bytes[expected - 1] == 0;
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
