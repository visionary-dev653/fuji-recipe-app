/// 本应用「成片」的记录，用于识别用户把自己的成片再导入进来。
///
/// ## 为什么不能只看文件名
///
/// 最初用文件名判断（成片固定叫 `film_recipe*.png`）。真机实测**完全不成立**：
/// Android 的相册选择器返回的是 **MediaStore 的 ID 名**（实测 `1000079626.png`），
/// 不是展示名 —— 于是拦截逻辑成了永远不触发的死代码。
///
/// ## 为什么用尺寸而不是内容哈希
///
/// `image_picker` 会按 `imageQuality` **重新编码**图片，字节必然变化，
/// 内容哈希对不上。而**画布尺寸**在重编码后保持不变，且成片尺寸很有辨识度
/// （由边框版面算出来，如 860×765、936×973、1521×2028）。
///
/// ## 误判的代价
///
/// 相机照片恰好撞上同尺寸的概率极低；即便撞上，后果也只是**多问一句**
/// （「这张看起来是成片，要继续吗？」），不会损坏任何东西。
/// 所以这里刻意选择"宁可多问，不可漏问"。
library;

import 'package:shared_preferences/shared_preferences.dart';

/// 一条成片记录（只记尺寸，够用且抗重编码）。
class OutputRecord {
  const OutputRecord(this.width, this.height);

  final int width;
  final int height;

  String encode() => '$width x $height';

  static OutputRecord? decode(String s) {
    final parts = s.split('x');
    if (parts.length != 2) return null;
    final w = int.tryParse(parts[0].trim());
    final h = int.tryParse(parts[1].trim());
    if (w == null || h == null || w <= 0 || h <= 0) return null;
    return OutputRecord(w, h);
  }

  @override
  bool operator ==(Object other) =>
      other is OutputRecord && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(width, height);

  @override
  String toString() => '${width}x$height';
}

/// 成片记录仓储。
class OutputRegistry {
  OutputRegistry({this.store});

  /// 存储实现（测试可注入内存版）。
  final OutputRegistryStore? store;

  static const String storageKey = 'own_output_sizes';

  /// 最多保留多少条：只用于"提示"，不需要无限历史。
  static const int maxEntries = 64;

  List<OutputRecord> _records = const [];

  List<OutputRecord> get records => _records;

  Future<void> load() async {
    final raw = await (store ?? const SharedPrefsOutputRegistryStore()).load();
    _records = raw;
  }

  /// 该尺寸是否与已保存的成片一致。
  bool matches(int width, int height) =>
      _records.contains(OutputRecord(width, height));

  /// 记下一次成片。
  Future<void> remember(int width, int height) async {
    final rec = OutputRecord(width, height);
    if (_records.contains(rec)) return;
    _records = [..._records, rec];
    if (_records.length > maxEntries) {
      _records = _records.sublist(_records.length - maxEntries);
    }
    await (store ?? const SharedPrefsOutputRegistryStore()).save(_records);
  }
}

/// 成片记录的持久化。
abstract class OutputRegistryStore {
  Future<List<OutputRecord>> load();

  Future<void> save(List<OutputRecord> records);
}

/// 基于 `shared_preferences` 的实现（生产用）。
class SharedPrefsOutputRegistryStore implements OutputRegistryStore {
  const SharedPrefsOutputRegistryStore();

  @override
  Future<List<OutputRecord>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(OutputRegistry.storageKey);
    if (raw == null) return const [];
    return [
      for (final s in raw)
        if (OutputRecord.decode(s) != null) OutputRecord.decode(s)!,
    ];
  }

  @override
  Future<void> save(List<OutputRecord> records) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(OutputRegistry.storageKey, [
      for (final r in records) r.encode(),
    ]);
  }
}

/// 内存实现（测试用）。
class InMemoryOutputRegistryStore implements OutputRegistryStore {
  InMemoryOutputRegistryStore([List<OutputRecord>? initial])
    : _list = [...?initial];

  List<OutputRecord> _list;

  @override
  Future<List<OutputRecord>> load() async => [..._list];

  @override
  Future<void> save(List<OutputRecord> records) async => _list = [...records];
}
