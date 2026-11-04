/// 真实机身验收：只测试当前槽的颗粒、光滑皮肤；先持久化备份，结束时精确还原。
/// 仅在用户已授权本次相机测试时运行。不能代替 Android USB/UI 验收。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:film_recipe_advisor/core/ptp/fuji_session.dart';
import 'package:film_recipe_advisor/core/ptp/fuji_enums.dart';
import 'package:film_recipe_advisor/core/ptp/preset_translate.dart';
import 'package:film_recipe_advisor/core/ptp/prop_codec.dart';
import 'package:film_recipe_advisor/core/typec/preset_recovery.dart';
import 'package:film_recipe_advisor/core/typec/preset_writer.dart';

class NativePresetIo implements PresetIo {
  NativePresetIo(this.process, this.lines);
  final Process process;
  final StreamIterator<String> lines;

  Future<Map<String, dynamic>> call(
    int operation,
    int property, [
    Uint8List? data,
  ]) async {
    process.stdin.writeln(
      jsonEncode({
        'operation': operation,
        'property': property,
        if (data != null)
          'outData': data
              .map((b) => b.toRadixString(16).padLeft(2, '0'))
              .join(),
      }),
    );
    await process.stdin.flush();
    if (!await lines.moveNext().timeout(const Duration(seconds: 12))) {
      throw StateError('PTP bridge closed');
    }
    final result = jsonDecode(lines.current) as Map<String, dynamic>;
    if (result['error'] != '') {
      throw StateError('PTP bridge error: ${result['error']}');
    }
    return result;
  }

  static Uint8List bytes(String hex) => Uint8List.fromList([
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ]);
  static int code(Map<String, dynamic> result) {
    final response = bytes(result['response'] as String);
    if (response.length < 12) throw StateError('Truncated response');
    return ByteData.sublistView(response).getUint16(6, Endian.little);
  }

  @override
  Future<RawProp?> readProp(int propId) async {
    final result = await call(0x1015, propId);
    if (code(result) != 0x2001) {
      throw StateError('Read ${propId.toRadixString(16)} failed');
    }
    final raw = bytes(result['data'] as String);
    if (raw.isEmpty) throw StateError('Empty property');
    return RawProp(id: propId, bytes: raw, value: decodePropValue(raw));
  }

  @override
  Future<bool> writeProp(int propId, Uint8List bytes) async =>
      code(await call(0x1016, propId, bytes)) == 0x2001;
  @override
  Future<bool> selectSlot(int slot) => writeProp(0xD18C, packU16(slot));
}

class AuditStore implements PresetRecoveryStore {
  AuditStore(this.file);
  final File file;
  final records = <String, PresetRecoveryRecord>{};
  Future<void> persist() => file.writeAsString(
    jsonEncode(records.values.map((r) => r.toJson()).toList()),
    flush: true,
  );
  @override
  Future<List<PresetRecoveryRecord>> loadAll() async => records.values.toList();
  @override
  Future<void> save(PresetRecoveryRecord record) async {
    records[record.id] = record;
    await persist();
  }

  @override
  Future<void> delete(String id) async {
    records.remove(id);
    await persist();
  }
}

Future<void> main(List<String> args) async {
  if (args.length != 2) throw ArgumentError('native-binary evidence-directory');
  final out = Directory(args[1])..createSync(recursive: true);
  final process = await Process.start(args[0], [
    '${out.path}/dart-native-transactions.json',
    '--rpc',
  ]);
  final stderr = File('${out.path}/dart-native-stderr.log').openWrite();
  final drain = process.stderr.listen(stderr.add);
  final lines = StreamIterator(
    process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
  );
  if (!await lines.moveNext().timeout(const Duration(seconds: 20)) ||
      jsonDecode(lines.current)['ready'] != true) {
    throw StateError('Camera not ready');
  }
  final io = NativePresetIo(process, lines);
  final deviceResult = await io.call(0x1001, 0);
  final info = DeviceInfoParser.parse(
    NativePresetIo.bytes(deviceResult['data'] as String),
  );
  final camera = CameraIdentity(
    model: info.model,
    firmware: info.deviceVersion,
    serialNumber: info.serialNumber,
  );
  final slot = (await io.readProp(0xD18C))!.value as int;
  final writer = PresetWriter(io);
  final store = AuditStore(File('${out.path}/dart-recovery-records.json'));
  final coordinator = PresetRecoveryCoordinator(writer: writer, store: store);
  PresetRecoveryRecord? original;
  final report = <String, Object?>{
    'model': camera.model,
    'firmware': camera.firmware,
    'slot': slot,
    'checks': <String>[],
  };
  final checks = report['checks'] as List<String>;
  void require(bool condition, String message) {
    if (!condition) throw StateError(message);
    checks.add(message);
  }

  try {
    original = await coordinator.prepare(
      camera: camera,
      slot: slot,
      name: '',
      values: PresetUIValues(grainEffect: GrainEffect.weakSmall, smoothSkin: 1),
      onlyProps: {0xD195, 0xD198},
    );
    // 独立保留完整初始记录；恢复成功删除事务也不删除这份审计原件。
    await File('${out.path}/dart-original-backup.json')
        .writeAsString(jsonEncode(original.toJson()), flush: true);
    require(
      (await coordinator.write(original, currentCamera: camera)).ok,
      '项目写入器：颗粒弱小和光滑皮肤弱写入并回读成功',
    );
    Future<PresetWriteResult> setGrain(int value) async => writer.write(
      writer.plan(
        slot: slot,
        name: '',
        values: PresetUIValues(grainEffect: value),
        backup: await writer.backup(slot),
        onlyProps: {0xD195},
      ),
    );
    require((await setGrain(GrainEffect.off)).ok, '项目写入器：关闭回读6正常通过');
    require((await setGrain(GrainEffect.weakLarge)).ok, '项目写入器：大尺寸写入成功');
    require((await setGrain(GrainEffect.off)).ok, '项目写入器：关闭回读7正常通过');
    require(
      (await coordinator.restore(original, currentCamera: camera)).isEmpty,
      '项目恢复器：跨尺寸精确恢复原始备份成功',
    );
    final before = original.backup;
    original = null;
    final after = await writer.backup(slot);
    require(
      before.props.entries.every(
        (e) => jsonEncode(e.value) == jsonEncode(after.props[e.key]),
      ),
      '25个备份字段逐字节一致',
    );
    final failed = PresetRecoveryRecord(
      id: 'live-reverify',
      camera: camera,
      backup: after,
      plan: writer.plan(
        slot: slot,
        name: '',
        values: PresetUIValues(),
        backup: after,
        onlyProps: {0xD195},
      ),
      phase: PresetRecoveryPhase.failed,
    );
    await store.save(failed);
    require(
      (await coordinator.reverify(failed, currentCamera: camera)).isEmpty,
      '旧失败记录重新核验通过',
    );
    await coordinator.discardCompleted(failed);
    require((await io.readProp(0xD18C))!.value == slot, '原始槽位选择器保持一致');
    report['ok'] = true;
  } catch (error) {
    report['ok'] = false;
    report['error'] = '$error';
    if (original != null) {
      try {
        report['emergencyRestore'] = await coordinator.restore(
          original,
          currentCamera: camera,
        );
      } catch (restoreError) {
        report['emergencyRestoreError'] = '$restoreError';
      }
    }
    exitCode = 1;
  } finally {
    await File('${out.path}/dart-acceptance.json').writeAsString(
      const JsonEncoder.withIndent('  ').convert(report),
      flush: true,
    );
    stdout.writeln(const JsonEncoder.withIndent('  ').convert(report));
    process.stdin.writeln('{"quit":true}');
    await process.stdin.flush();
    await process.stdin.close();
    await process.exitCode.timeout(const Duration(seconds: 10));
    await lines.cancel();
    await drain.cancel();
    await stderr.close();
  }
}
