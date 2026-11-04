/// 与 USB 无关的持久事务：先落盘备份，再写相机；只有完整恢复才删除记录。
library;

import 'dart:math';
import 'dart:typed_data';

import '../ptp/preset_translate.dart';
import 'preset_writer.dart';

class CameraIdentity {
  const CameraIdentity({
    required this.model,
    required this.firmware,
    required this.serialNumber,
  });

  final String model;
  final String firmware;
  final String serialNumber;

  bool get isComplete =>
      model.trim().isNotEmpty &&
      firmware.trim().isNotEmpty &&
      serialNumber.trim().isNotEmpty;

  bool matches(CameraIdentity other) =>
      isComplete &&
      other.isComplete &&
      model == other.model &&
      firmware == other.firmware &&
      serialNumber == other.serialNumber;

  Map<String, Object> toJson() => {
    'model': model,
    'firmware': firmware,
    'serialNumber': serialNumber,
  };

  factory CameraIdentity.fromJson(Map<String, dynamic> json) => CameraIdentity(
    model: json['model'] as String,
    firmware: json['firmware'] as String,
    serialNumber: json['serialNumber'] as String,
  );
}

enum PresetRecoveryPhase { prepared, writing, written, failed, restoring }

abstract class PresetRecoveryStore {
  Future<List<PresetRecoveryRecord>> loadAll();

  /// 成功返回必须代表原始字节与事务状态已完成持久化。
  Future<void> save(PresetRecoveryRecord record);
  Future<void> delete(String id);
}

class PresetRecoveryRecord {
  const PresetRecoveryRecord({
    required this.id,
    required this.camera,
    required this.backup,
    required this.plan,
    required this.phase,
    this.lastError,
  });

  final String id;
  final CameraIdentity camera;
  final SlotBackup backup;
  final PresetWritePlan plan;
  final PresetRecoveryPhase phase;
  final String? lastError;

  PresetRecoveryRecord _with({
    PresetWritePlan? plan,
    PresetRecoveryPhase? phase,
    String? lastError,
  }) => PresetRecoveryRecord(
    id: id,
    camera: camera,
    backup: backup,
    plan: plan ?? this.plan,
    phase: phase ?? this.phase,
    lastError: lastError,
  );

  Map<String, Object?> toJson() => {
    'schema': 1,
    'id': id,
    'camera': camera.toJson(),
    'phase': phase.name,
    'lastError': lastError,
    'backup': {
      'slot': backup.slot,
      'takenAt': backup.takenAt.toIso8601String(),
      'props': _encodeProps(backup.props),
    },
    'plan': {
      'slot': plan.slot,
      'name': plan.name,
      'targets': _encodeProps(plan.targets),
      'changes': [
        for (final c in plan.changes)
          {
            'propId': c.propId,
            'label': c.label,
            'before': c.before.toList(),
            'after': c.after.toList(),
          },
      ],
    },
  };

  factory PresetRecoveryRecord.fromJson(Map<String, dynamic> json) {
    if (json['schema'] != 1) throw const FormatException('不支持的相机恢复记录版本');
    final camera = CameraIdentity.fromJson(
      Map<String, dynamic>.from(json['camera'] as Map),
    );
    if (!camera.isComplete) throw const FormatException('相机恢复记录缺少完整身份');
    final rawBackup = Map<String, dynamic>.from(json['backup'] as Map);
    final slot = rawBackup['slot'] as int;
    if (slot < 1 || slot > 7) throw const FormatException('相机恢复记录槽位无效');
    final backup = SlotBackup(
      slot: slot,
      props: _decodeProps(rawBackup['props']),
      takenAt: DateTime.parse(rawBackup['takenAt'] as String),
    );
    final rawPlan = Map<String, dynamic>.from(json['plan'] as Map);
    if (rawPlan['slot'] != slot) throw const FormatException('相机恢复记录计划槽位不一致');
    final targets = _decodeProps(rawPlan['targets']);
    final changes = <PresetChange>[];
    for (final raw in rawPlan['changes'] as List) {
      final c = Map<String, dynamic>.from(raw as Map);
      final pid = c['propId'] as int;
      final before = _decodeBytes(c['before']);
      final after = _decodeBytes(c['after']);
      if (!_same(backup.props[pid], before) || !_same(targets[pid], after)) {
        throw const FormatException('相机恢复记录目标与原始备份不一致');
      }
      changes.add(
        PresetChange(
          propId: pid,
          label: presetPropLabel(pid),
          before: before,
          after: after,
        ),
      );
    }
    for (final pid in targets.keys) {
      if (backup.props[pid]?.isNotEmpty != true) {
        throw const FormatException('相机恢复记录缺少字段备份');
      }
    }
    final name = rawPlan['name'] as String;
    if (!backup.hasCompleteName) {
      throw const FormatException('相机恢复记录缺少完整名称备份');
    }
    return PresetRecoveryRecord(
      id: json['id'] as String,
      camera: camera,
      backup: backup,
      plan: PresetWritePlan(
        slot: slot,
        name: name,
        changes: changes,
        sourceBackup: backup,
        targets: targets,
      ),
      phase: PresetRecoveryPhase.values.byName(json['phase'] as String),
      lastError: json['lastError'] as String?,
    );
  }
}

/// 一个连接只用一个协调器；所有相机改动先读取磁盘真源并验证身份。
class PresetRecoveryCoordinator {
  PresetRecoveryCoordinator({required this.writer, required this.store});

  final PresetWriter writer;
  final PresetRecoveryStore store;
  bool _busy = false;

  Future<List<PresetRecoveryRecord>> pending() => store.loadAll();

  Future<PresetRecoveryRecord> prepare({
    required CameraIdentity camera,
    required int slot,
    required String name,
    required PresetUIValues values,
    required Set<int> onlyProps,
  }) => _exclusive(() async {
    _requireIdentity(camera);
    final existing = await store.loadAll();
    if (existing.any(
      (r) =>
          r.camera.model == camera.model &&
          r.camera.serialNumber == camera.serialNumber &&
          r.phase != PresetRecoveryPhase.written,
    )) {
      throw PresetIoException('该相机仍有未完成事务，请先处理后再导入');
    }
    final backup = await writer.backup(slot);
    final plan = writer.plan(
      slot: slot,
      name: name,
      values: values,
      backup: backup,
      onlyProps: onlyProps,
    );
    final nonce = Random.secure().nextInt(0x7FFFFFFF).toRadixString(16);
    final record = PresetRecoveryRecord(
      id: '${DateTime.now().microsecondsSinceEpoch}-$nonce',
      camera: camera,
      backup: backup,
      plan: plan,
      phase: PresetRecoveryPhase.prepared,
    );
    await store.save(record);
    return record;
  });

  Future<PresetRecoveryRecord> replan(
    PresetRecoveryRecord record, {
    required String name,
    required PresetUIValues values,
    required Set<int> onlyProps,
  }) => _exclusive(() async {
    final saved = await _saved(record);
    _requirePhase(saved, PresetRecoveryPhase.prepared);
    final plan = writer.plan(
      slot: saved.backup.slot,
      name: name,
      values: values,
      backup: saved.backup,
      onlyProps: onlyProps,
    );
    final updated = saved._with(plan: plan);
    await store.save(updated);
    return updated;
  });

  Future<PresetWriteResult> write(
    PresetRecoveryRecord record, {
    required CameraIdentity currentCamera,
    String? nameFallback,
  }) => _exclusive(() async {
    final saved = await _saved(record);
    _requireSameCamera(saved, currentCamera);
    _requirePhase(saved, PresetRecoveryPhase.prepared);
    // 写前落盘失败必须直接退出，不能进入相机写入。
    final writing = saved._with(phase: PresetRecoveryPhase.writing);
    await store.save(writing);
    try {
      final result = await writer.write(saved.plan, nameFallback: nameFallback);
      await store.save(
        saved._with(
          phase: result.ok
              ? PresetRecoveryPhase.written
              : PresetRecoveryPhase.failed,
          lastError: result.ok ? null : result.toString(),
        ),
      );
      return result;
    } on PresetWritePreconditionException {
      // 没有写过名称或参数，可安全放弃备份后重新读取用户在机身上的新值。
      await store.save(saved);
      rethrow;
    } catch (error) {
      // 即使此处磁盘再次失败，之前已落盘的 writing 和原始字节依旧可恢复。
      await _retainFailure(writing, error);
      rethrow;
    }
  });

  /// 对旧失败计划重新读取核验；全部目标成立才解除阻塞，原始备份不删除。
  Future<List<String>> reverify(
    PresetRecoveryRecord record, {
    required CameraIdentity currentCamera,
  }) => _exclusive(() async {
    final saved = await _saved(record);
    _requireSameCamera(saved, currentCamera);
    if (saved.phase != PresetRecoveryPhase.failed &&
        saved.phase != PresetRecoveryPhase.writing) {
      throw PresetIoException('只有未完成的写入可以重新核验');
    }
    try {
      final failures = await writer.verifyTargets(saved.plan);
      await store.save(
        saved._with(
          phase: failures.isEmpty
              ? PresetRecoveryPhase.written
              : PresetRecoveryPhase.failed,
          lastError: failures.isEmpty ? null : failures.join('；'),
        ),
      );
      return failures;
    } catch (error) {
      await _retainFailure(saved, error);
      rethrow;
    }
  });

  Future<List<String>> restore(
    PresetRecoveryRecord record, {
    required CameraIdentity currentCamera,
  }) => _exclusive(() async {
    final saved = await _saved(record);
    _requireSameCamera(saved, currentCamera);
    final restoring = saved._with(phase: PresetRecoveryPhase.restoring);
    await store.save(restoring);
    try {
      final failures = await writer.restore(saved.backup);
      if (failures.isEmpty) {
        await store.delete(saved.id);
      } else {
        await store.save(
          saved._with(
            phase: PresetRecoveryPhase.failed,
            lastError: failures.join('；'),
          ),
        );
      }
      return failures;
    } catch (error) {
      await _retainFailure(restoring, error);
      rethrow;
    }
  });

  Future<void> discardCompleted(PresetRecoveryRecord record) =>
      _discard(record, PresetRecoveryPhase.written);
  Future<void> discardPrepared(PresetRecoveryRecord record) =>
      _discard(record, PresetRecoveryPhase.prepared);

  Future<void> _discard(
    PresetRecoveryRecord record,
    PresetRecoveryPhase phase,
  ) => _exclusive(() async {
    final saved = await _saved(record);
    _requirePhase(saved, phase);
    await store.delete(saved.id);
  });

  Future<void> _retainFailure(PresetRecoveryRecord record, Object error) async {
    try {
      await store.save(
        record._with(
          phase: PresetRecoveryPhase.failed,
          lastError: error.toString(),
        ),
      );
    } catch (_) {
      /* 原有 writing/restoring 记录仍保留。 */
    }
  }

  Future<PresetRecoveryRecord> _saved(PresetRecoveryRecord record) async {
    final records = await store.loadAll();
    final saved = records.where((r) => r.id == record.id).firstOrNull;
    if (saved == null ||
        !saved.camera.matches(record.camera) ||
        saved.backup.slot != record.backup.slot) {
      throw PresetIoException('恢复事务不存在或与已保存备份不一致');
    }
    return saved;
  }

  void _requireIdentity(CameraIdentity identity) {
    if (!identity.isComplete) {
      throw PresetIoException('相机型号、固件或序列号不完整，无法安全绑定备份');
    }
  }

  void _requireSameCamera(PresetRecoveryRecord record, CameraIdentity current) {
    _requireIdentity(current);
    if (!record.camera.matches(current)) {
      throw PresetIoException('相机型号、固件或序列号与备份不一致，禁止写入或恢复');
    }
  }

  void _requirePhase(
    PresetRecoveryRecord record,
    PresetRecoveryPhase expected,
  ) {
    if (record.phase != expected) {
      throw PresetIoException('当前事务状态为 ${record.phase.name}，不允许此操作');
    }
  }

  Future<T> _exclusive<T>(Future<T> Function() action) async {
    if (_busy) throw PresetIoException('相机事务正在进行，请等待完成');
    _busy = true;
    try {
      return await action();
    } finally {
      _busy = false;
    }
  }
}

Map<String, Object> _encodeProps(Map<int, Uint8List> props) => {
  for (final e in props.entries) e.key.toString(): e.value.toList(),
};

Map<int, Uint8List> _decodeProps(Object? raw) {
  final props = <int, Uint8List>{};
  for (final e in (raw as Map).entries) {
    final pid = int.parse(e.key as String);
    if (pid < 0xD18D || pid > presetParamLast) {
      throw const FormatException('相机恢复记录含无效属性');
    }
    props[pid] = _decodeBytes(e.value);
  }
  return props;
}

Uint8List _decodeBytes(Object? raw) {
  if (raw is! List ||
      raw.isEmpty ||
      raw.any((v) => v is! int || v < 0 || v > 255)) {
    throw const FormatException('相机恢复记录原始字节无效');
  }
  return Uint8List.fromList(raw.cast<int>());
}

bool _same(Uint8List? a, Uint8List b) {
  if (a == null || a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
