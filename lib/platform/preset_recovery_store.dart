/// 本地原子备份存储。原始字节先写临时文件并 flush，再 rename 替换正式记录。
library;

import 'dart:convert';
import 'dart:io';

import '../core/typec/preset_recovery.dart';

class FilePresetRecoveryStore implements PresetRecoveryStore {
  FilePresetRecoveryStore(this.directory);

  /// 应传入应用私有目录下的独立子目录。
  final Directory directory;

  File _file(String id) {
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id)) {
      throw const FormatException('恢复事务编号无效');
    }
    return File('${directory.path}/$id.json');
  }

  @override
  Future<List<PresetRecoveryRecord>> loadAll() async {
    if (!await directory.exists()) return [];
    final result = <PresetRecoveryRecord>[];
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      final decoded = jsonDecode(await entity.readAsString());
      final record = PresetRecoveryRecord.fromJson(
        Map<String, dynamic>.from(decoded as Map),
      );
      if (_file(record.id).path != entity.path) {
        throw const FormatException('恢复事务编号与文件不一致');
      }
      result.add(record);
    }
    result.sort((a, b) => a.backup.takenAt.compareTo(b.backup.takenAt));
    return result;
  }

  @override
  Future<void> save(PresetRecoveryRecord record) async {
    await directory.create(recursive: true);
    final destination = _file(record.id);
    final temporary = File('${destination.path}.tmp');
    await temporary.writeAsString(jsonEncode(record.toJson()), flush: true);
    await temporary.rename(destination.path);
  }

  @override
  Future<void> delete(String id) async {
    final file = _file(id);
    if (await file.exists()) await file.delete();
  }
}
