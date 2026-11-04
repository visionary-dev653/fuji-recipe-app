import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/ptp/preset_translate.dart';
import 'package:film_recipe_advisor/core/typec/preset_recovery.dart';
import 'package:film_recipe_advisor/core/typec/preset_writer.dart';
import 'package:film_recipe_advisor/platform/preset_recovery_store.dart';

import 'preset_writer_test.dart' show FakePresetIo, emptySlot, u16;

class MemoryRecoveryStore implements PresetRecoveryStore {
  final records = <String, PresetRecoveryRecord>{};
  bool failSave = false;
  final phases = <PresetRecoveryPhase>[];

  @override
  Future<List<PresetRecoveryRecord>> loadAll() async => records.values.toList();

  @override
  Future<void> save(PresetRecoveryRecord record) async {
    if (failSave) throw const FileSystemException('disk full');
    records[record.id] = record;
    phases.add(record.phase);
  }

  @override
  Future<void> delete(String id) async {
    records.remove(id);
  }
}

class DisconnectingPresetIo extends FakePresetIo {
  DisconnectingPresetIo(super.slots);
  int? disconnectAtWrite;
  int attempts = 0;

  @override
  Future<bool> writeProp(int propId, Uint8List bytes) async {
    attempts++;
    if (attempts == disconnectAtWrite) throw PresetIoException('USB 已拔出');
    return super.writeProp(propId, bytes);
  }
}

const camera = CameraIdentity(
  model: 'X-T5',
  firmware: '4.00',
  serialNumber: 'TEST-123',
);

void main() {
  late FakePresetIo io;
  late PresetWriter writer;
  late MemoryRecoveryStore store;
  late PresetRecoveryCoordinator coordinator;

  setUp(() {
    io = FakePresetIo({7: emptySlot()});
    writer = PresetWriter(io);
    store = MemoryRecoveryStore();
    coordinator = PresetRecoveryCoordinator(writer: writer, store: store);
  });

  Future<PresetRecoveryRecord> prepare() => coordinator.prepare(
    camera: camera,
    slot: 7,
    name: 'SAFE',
    values: PresetUIValues(filmSimulation: 2),
    onlyProps: {0xD192},
  );

  test('备份落盘失败时不会进行参数写入', () async {
    store.failSave = true;
    await expectLater(prepare(), throwsA(isA<FileSystemException>()));
    expect(io.log.where((e) => e.startsWith('write')), isEmpty);
  });

  test('缺少完整相机身份时拒绝建立写事务', () async {
    await expectLater(
      coordinator.prepare(
        camera: const CameraIdentity(
          model: 'X-T5',
          firmware: '',
          serialNumber: '',
        ),
        slot: 7,
        name: 'SAFE',
        values: PresetUIValues(),
        onlyProps: {},
      ),
      throwsA(isA<PresetIoException>()),
    );
    expect(io.log, isEmpty);
  });

  test('写入前必须落盘writing状态，完整成功仍保留备份', () async {
    final record = await prepare();
    expect(store.records[record.id]!.phase, PresetRecoveryPhase.prepared);
    final result = await coordinator.write(record, currentCamera: camera);
    expect(result.ok, isTrue);
    expect(store.phases, [
      PresetRecoveryPhase.prepared,
      PresetRecoveryPhase.writing,
      PresetRecoveryPhase.written,
    ]);
    expect(store.records[record.id]!.backup.props[0xD192], u16(1));
  });

  test('写前writing落盘失败不修改相机', () async {
    final record = await prepare();
    store.failSave = true;
    await expectLater(
      coordinator.write(record, currentCamera: camera),
      throwsA(isA<FileSystemException>()),
    );
    expect(io.log.where((e) => e.startsWith('write')), isEmpty);
    expect(store.records[record.id]!.phase, PresetRecoveryPhase.prepared);
  });

  test('确认期间机身原值变化时保留prepared，可重新备份而不强迫覆盖新设置', () async {
    final record = await prepare();
    io.slots[7]![0xD192] = u16(3);
    await expectLater(
      coordinator.write(record, currentCamera: camera),
      throwsA(isA<PresetIoException>()),
    );
    expect(store.records[record.id]!.phase, PresetRecoveryPhase.prepared);
    expect(io.log.where((e) => e.startsWith('write')), isEmpty);
    await coordinator.discardPrepared(record);
    expect((await prepare()).backup.props[0xD192], u16(3));
  });

  test('被拒字段保留failed记录，不得误报完整成功', () async {
    final record = await prepare();
    io.rejectWrites.add(0xD192);
    final result = await coordinator.write(record, currentCamera: camera);
    expect(result.ok, isFalse);
    expect(store.records[record.id]!.phase, PresetRecoveryPhase.failed);
  });

  test('新事务禁止覆盖未完成事务，成功记录保留为历史备份且不阻塞新导入', () async {
    final record = await prepare();
    await expectLater(prepare(), throwsA(isA<PresetIoException>()));
    await coordinator.write(record, currentCamera: camera);
    final next = await prepare();
    expect(next.id, isNot(record.id));
    expect(store.records, hasLength(2));
    expect(store.records[record.id]!.phase, PresetRecoveryPhase.written);
    expect(store.records[next.id]!.phase, PresetRecoveryPhase.prepared);
    expect(store.records[record.id]!.backup.props[0xD192], u16(1));
    expect(next.backup.props[0xD192], u16(2));
  });

  test('prepared可以原备份重做计划，写入后禁止重做或直接丢弃', () async {
    final record = await prepare();
    final replanned = await coordinator.replan(
      record,
      name: 'SAFE2',
      values: PresetUIValues(filmSimulation: 3),
      onlyProps: {0xD192},
    );
    expect(replanned.id, record.id);
    expect(replanned.backup.takenAt, record.backup.takenAt);
    await coordinator.write(replanned, currentCamera: camera);
    await expectLater(
      coordinator.replan(
        replanned,
        name: 'BAD',
        values: PresetUIValues(),
        onlyProps: {},
      ),
      throwsA(isA<PresetIoException>()),
    );
    await expectLater(
      coordinator.discardPrepared(replanned),
      throwsA(isA<PresetIoException>()),
    );
  });

  test('重启后从磁盘载入原始字节，禁止恢复到其他相机', () async {
    final dir = await Directory.systemTemp.createTemp('preset-recovery-');
    addTearDown(() => dir.delete(recursive: true));
    final diskStore = FilePresetRecoveryStore(dir);
    final original = PresetRecoveryCoordinator(
      writer: writer,
      store: diskStore,
    );
    final record = await original.prepare(
      camera: camera,
      slot: 7,
      name: 'SAFE',
      values: PresetUIValues(filmSimulation: 2),
      onlyProps: {0xD192},
    );
    await original.write(record, currentCamera: camera);
    final rebooted = PresetRecoveryCoordinator(
      writer: PresetWriter(io),
      store: FilePresetRecoveryStore(dir),
    );
    final saved = (await rebooted.pending()).single;
    expect(saved.camera.matches(camera), isTrue);
    expect(saved.backup.props[0xD195], u16(6));
    await expectLater(
      rebooted.restore(
        saved,
        currentCamera: const CameraIdentity(
          model: 'X-T5',
          firmware: '4.00',
          serialNumber: 'OTHER',
        ),
      ),
      throwsA(isA<PresetIoException>()),
    );
    expect(await diskStore.loadAll(), hasLength(1));
    expect(await rebooted.restore(saved, currentCamera: camera), isEmpty);
    expect(await diskStore.loadAll(), isEmpty);
    expect(io.slots[7]![0xD192], u16(1));
  });

  test('名称及部分参数写入后断线，磁盘保留原始备份并可跨进程恢复', () async {
    final dir = await Directory.systemTemp.createTemp('preset-disconnect-');
    addTearDown(() => dir.delete(recursive: true));
    final cameraIo = DisconnectingPresetIo({7: emptySlot()})
      ..disconnectAtWrite = 3;
    final disk = FilePresetRecoveryStore(dir);
    final first = PresetRecoveryCoordinator(
      writer: PresetWriter(cameraIo),
      store: disk,
    );
    final record = await first.prepare(
      camera: camera,
      slot: 7,
      name: 'PARTIAL',
      values: PresetUIValues(filmSimulation: 2, color: 2),
      onlyProps: {0xD192, 0xD19F},
    );
    await expectLater(
      first.write(record, currentCamera: camera),
      throwsA(isA<PresetIoException>()),
    );
    expect(cameraIo.slots[7]![0xD192], u16(2));
    final persisted = (await FilePresetRecoveryStore(dir).loadAll()).single;
    expect(persisted.phase, PresetRecoveryPhase.failed);
    expect(persisted.backup.props[0xD192], u16(1));
    await expectLater(
      first.discardCompleted(persisted),
      throwsA(isA<PresetIoException>()),
    );
    await expectLater(
      first.discardPrepared(persisted),
      throwsA(isA<PresetIoException>()),
    );
    cameraIo.disconnectAtWrite = null;
    final reconnected = PresetRecoveryCoordinator(
      writer: PresetWriter(cameraIo),
      store: FilePresetRecoveryStore(dir),
    );
    expect(
      await reconnected.restore(
        (await reconnected.pending()).single,
        currentCamera: camera,
      ),
      isEmpty,
    );
    expect(cameraIo.slots[7]![0xD192], u16(1));
    expect(await disk.loadAll(), isEmpty);
  });

  test('只有writing状态落盘时进程被杀，重启仍可直接恢复且不允许重写', () async {
    final dir = await Directory.systemTemp.createTemp('preset-process-exit-');
    addTearDown(() => dir.delete(recursive: true));
    final record = await prepare();
    final raw = record.toJson()..['phase'] = 'writing';
    final disk = FilePresetRecoveryStore(dir);
    await disk.save(PresetRecoveryRecord.fromJson(raw));
    // 模拟进程在一次已接受的参数写入之后退出，没有机会保存failed。
    io.slots[7]![0xD192] = u16(2);
    final restarted = PresetRecoveryCoordinator(
      writer: PresetWriter(io),
      store: disk,
    );
    final pending = (await restarted.pending()).single;
    expect(pending.phase, PresetRecoveryPhase.writing);
    await expectLater(
      restarted.write(pending, currentCamera: camera),
      throwsA(isA<PresetIoException>()),
    );
    expect(await restarted.restore(pending, currentCamera: camera), isEmpty);
    expect(io.slots[7]![0xD192], u16(1));
  });

  test('固件变化也不能对旧备份恢复，写入同样检查身份', () async {
    final record = await prepare();
    const different = CameraIdentity(
      model: 'X-T5',
      firmware: '4.10',
      serialNumber: 'TEST-123',
    );
    await expectLater(
      coordinator.write(record, currentCamera: different),
      throwsA(isA<PresetIoException>()),
    );
    await expectLater(
      coordinator.restore(record, currentCamera: different),
      throwsA(isA<PresetIoException>()),
    );
    expect(io.log.where((e) => e.startsWith('write')), isEmpty);
  });

  test('恢复失败保留记录和原始字节，重连可再次恢复', () async {
    final record = await prepare();
    await coordinator.write(record, currentCamera: camera);
    io.rejectWrites.add(0xD192);
    expect(
      await coordinator.restore(record, currentCamera: camera),
      isNotEmpty,
    );
    expect(store.records[record.id]!.phase, PresetRecoveryPhase.failed);
    io.rejectWrites.clear();
    final reconnected = PresetRecoveryCoordinator(
      writer: PresetWriter(io),
      store: store,
    );
    expect(
      await reconnected.restore(
        (await reconnected.pending()).single,
        currentCamera: camera,
      ),
      isEmpty,
    );
    expect(store.records, isEmpty);
  });

  test('磁盘名称备份截断时报告损坏，不能载入不完整恢复依据', () async {
    final record = await prepare();
    final json = record.toJson();
    final backup = json['backup'] as Map;
    (backup['props'] as Map)[0xD18D.toString()] = [5, 0, 0];
    expect(
      () => PresetRecoveryRecord.fromJson(json),
      throwsA(isA<FormatException>()),
    );
  });

  test('磁盘备份损坏必须报错，不能当作不存在而开始覆盖', () async {
    final dir = await Directory.systemTemp.createTemp('preset-corrupt-');
    addTearDown(() => dir.delete(recursive: true));
    final disk = FilePresetRecoveryStore(dir);
    final record = await prepare();
    await disk.save(record);
    final json =
        (await dir.list().where((f) => f.path.endsWith('.json')).toList())
                .single
            as File;
    await json.writeAsString('{broken');
    await expectLater(disk.loadAll(), throwsA(isA<FormatException>()));
  });
}
