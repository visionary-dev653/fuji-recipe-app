import 'package:film_recipe_advisor/core/ptp/prop_codec.dart';
import 'package:film_recipe_advisor/core/typec/preset_recovery.dart';
import 'package:film_recipe_advisor/core/typec/preset_writer.dart';
import 'package:flutter_test/flutter_test.dart';

import 'preset_recovery_test.dart' show MemoryRecoveryStore, camera;
import 'preset_writer_test.dart' show FakePresetIo, emptySlot, u16;

void main() {
  test('旧失败记录重新核验全部目标后解除阻塞，保留原始备份且不重写参数', () async {
    final io = FakePresetIo({1: emptySlot()..[0xD18D] = packPTPString('SAFE')});
    final writer = PresetWriter(io);
    final backup = await writer.backup(1);
    final store = MemoryRecoveryStore();
    final record = PresetRecoveryRecord(
      id: 'old-failed',
      camera: camera,
      backup: backup,
      phase: PresetRecoveryPhase.failed,
      plan: PresetWritePlan(
        slot: 1,
        name: 'SAFE',
        changes: const [],
        sourceBackup: backup,
        targets: {0xD195: u16(1), 0xD192: u16(1)},
      ),
    );
    await store.save(record);
    final coordinator = PresetRecoveryCoordinator(writer: writer, store: store);
    final errors = await coordinator.reverify(record, currentCamera: camera);
    expect(errors, isEmpty);
    expect(store.records[record.id]!.phase, PresetRecoveryPhase.written);
    expect(store.records[record.id]!.backup, same(backup));
    expect(io.log.where((e) => e.startsWith('write')), isEmpty);
  });

  test('其他参数不符时重新核验仍失败，不只检查颗粒', () async {
    final io = FakePresetIo({1: emptySlot()});
    final writer = PresetWriter(io);
    final backup = await writer.backup(1);
    final store = MemoryRecoveryStore();
    final record = PresetRecoveryRecord(
      id: 'different-film',
      camera: camera,
      backup: backup,
      phase: PresetRecoveryPhase.failed,
      plan: PresetWritePlan(
        slot: 1,
        name: '',
        changes: const [],
        sourceBackup: backup,
        targets: {0xD195: u16(1), 0xD192: u16(11)},
      ),
    );
    await store.save(record);
    final coordinator = PresetRecoveryCoordinator(writer: writer, store: store);
    final errors = await coordinator.reverify(record, currentCamera: camera);
    expect(errors, isNotEmpty);
    expect(store.records[record.id]!.phase, PresetRecoveryPhase.failed);
    expect(io.log.where((e) => e.startsWith('write')), isEmpty);
  });
}
