/// 收藏数据纯函数。
///
/// 逐行移植自小程序 `miniprogram/utils/favorites.js`（S6-5，零 wx 依赖）。
///
/// 存储结构：条目 = `{ id, type: 'library'|'engine', savedAt, recipe?, snap? }`
/// - `type='library'`：静态库配方**只存引用**（id/type/savedAt），完整数据内置在
///   轻量索引里，不重复占存储；渲染时由 [resolveList] 合并。
/// - `type='engine'`：引擎配方不可再生，须连 `recipe` 整条一起存。
/// - `snap`：**最小渲染快照**（标题/封面/机型等卡片必需字段）。
///
/// ⚠️ **为什么需要 snap（2026-09-19 历史事故，务必保留）**：
/// 云收录配方（id 前缀 `cur-`）不在本地静态索引里。只存 id 的引用式收藏在读取端
/// 判不出实体 → 曾被当成「失效条目」**静默永久删除**。写入时固化一份最小快照后，
/// 即便索引里找不到，也永远能渲染出一张正确的卡片。
///
/// ⚠️ **调用方不得因 [resolveList] 返回 `staleIds` 就删除 storage** ——
/// 判「失效」的唯一依据只是本地静态索引，而云收录配方天然不在索引内。
///
/// 正确性由 `test/favorites_golden_test.dart` 对原始 JS 做差分比对保证。
library;

/// JSON 形态的映射（与源实现的普通对象对应）。
typedef JsonMap = Map<String, Object?>;

/// 卡片渲染必需字段（快照只取这些，避免整条对象进 storage）。
const List<String> snapTitleFields = ['titleZh', 'title', 'name'];
const List<String> snapMetaFields = ['coverRel', 'category', 'filmSimulation'];

/// JavaScript 真值语义：false / 0 / '' / null / NaN 为假。
bool _truthy(Object? v) {
  if (v == null) return false;
  if (v is bool) return v;
  if (v is num) return v != 0 && !v.isNaN;
  if (v is String) return v.isNotEmpty;
  return true;
}

int _asInt(Object? v) {
  if (v is num) return v.isNaN ? 0 : v.toInt();
  if (v is String) return int.tryParse(v) ?? 0;
  return 0;
}

JsonMap? _asMap(Object? v) => v is Map ? v.cast<String, Object?>() : null;

/// 归一化 storage 原数组。
///
/// 旧数据兼容：无 `type` 字段的元素视为 `type='engine'`（元素本身就是 recipe）。
List<JsonMap> normalizeList(Object? raw) {
  final arr = raw is List ? raw : const <Object?>[];
  final out = <JsonMap>[];
  for (final item in arr) {
    if (item is! Map) continue;
    final it = item.cast<String, Object?>();
    // 源实现用 `!it.id` 判空 —— 空字符串在 JS 里也是假值
    if (!_truthy(it['id'])) continue;
    final type = it['type'];
    if (type == 'library' || type == 'engine') {
      out.add({
        'id': '${it['id']}',
        'type': type,
        'savedAt': _asInt(it['savedAt']),
        'recipe': _asMap(it['recipe']),
        'snap': _asMap(it['snap']),
      });
    } else {
      // 旧结构：整条对象即 recipe（S4 时期收藏数据）
      out.add({
        'id': '${it['id']}',
        'type': 'engine',
        'savedAt': 0,
        'recipe': it,
        'snap': null,
      });
    }
  }
  return out;
}

/// 生成最小渲染快照（写入收藏时调用）。
///
/// 返回 null 表示无可渲染字段 —— **不写空对象占位**。
JsonMap? buildSnapshot(Object? recipe) {
  if (recipe is! Map) return null;
  final r = recipe.cast<String, Object?>();
  final snap = <String, Object?>{};

  for (final k in [...snapTitleFields, ...snapMetaFields]) {
    if (_truthy(r[k])) snap[k] = r[k];
  }

  final models = r['models'];
  if (models is List && models.isNotEmpty) {
    snap['models'] = models.take(8).toList(growable: false);
  }

  // 2026-09-27：coverRel 缺失时用 images[0] 兜底。云收录配方不在本地静态索引，
  // 只能靠快照渲染 —— 封面缺了就永远走占位分支。
  if (!_truthy(snap['coverRel'])) {
    final images = r['images'];
    if (images is List && images.isNotEmpty && _truthy(images[0])) {
      snap['coverRel'] = images[0];
    }
  }

  return snap.isEmpty ? null : snap;
}

/// 条目 → 卡片文案（标题/副标题）。
///
/// 单一回退链，避免「同一个字段在不同 type 分支下算法不同」导致的显示退化：
/// 库配方用 titleZh/title，引擎配方用 name，都没有时退到 id（不显示空白）。
({String title, String meta}) toCardFields(Object? recipe, String? id) {
  final r = recipe is Map
      ? recipe.cast<String, Object?>()
      : const <String, Object?>{};
  final models = r['models'];
  final modelsText = models is List
      ? models.join(' / ')
      : (models == null ? '' : '$models');

  final title = _firstTruthy([r['titleZh'], r['title'], r['name'], id, '']);
  final meta = _firstTruthy([
    modelsText,
    r['category'],
    r['filmSimulation'],
    '通用',
  ]);
  return (title: title, meta: meta);
}

String _firstTruthy(List<Object?> candidates) {
  for (final c in candidates) {
    if (_truthy(c)) return '$c';
  }
  return '';
}

bool hasId(Object? raw, String id) =>
    normalizeList(raw).any((it) => it['id'] == id);

/// 新增收藏（去重）。
///
/// 重复时返回 `added=false` 且列表不变，由调用方决定提示文案。
({List<JsonMap> list, bool added}) addEntry(
  Object? raw,
  String id,
  String type,
  JsonMap? recipe,
  int? savedAt,
  JsonMap? snap,
) {
  final list = normalizeList(raw);
  if (list.any((it) => it['id'] == id)) {
    return (list: list, added: false);
  }
  final entry = <String, Object?>{
    'id': id,
    'type': type,
    'savedAt': (savedAt == null || savedAt == 0)
        ? DateTime.now().millisecondsSinceEpoch
        : savedAt,
  };
  if (type == 'engine') entry['recipe'] = recipe;
  if (_truthy(snap)) entry['snap'] = snap;
  list.add(entry);
  return (list: list, added: true);
}

/// 按 id 批量删除，返回过滤后的新数组。
List<JsonMap> removeByIds(Object? raw, List<String>? ids) {
  final set = <String>{...?ids};
  return normalizeList(raw).where((it) => !set.contains(it['id'])).toList();
}

/// 归一化 + 合并真实配方数据，供「我的配方」渲染。
///
/// [recipes] 是轻量索引的 recipes 数组。
///
/// 返回：
/// - `list`：条目 = `{ id, type, savedAt, recipe }`，按 `savedAt` 倒序；
///   `recipe` 取数顺序：**静态索引（最新）→ 存下的整条 recipe → 写入时固化的小快照**；
/// - `staleIds`：三者皆无、完全无法渲染的条目 id。
///
/// ⚠️ **调用方不得据此静默删除 storage** —— 判「失效」的依据只是本地静态索引，
/// 云收录配方天然不在索引内，历史事故即由此而来。
({List<JsonMap> list, List<String> staleIds}) resolveList(
  Object? raw,
  List<JsonMap> recipes,
) {
  final byId = <String, JsonMap>{};
  for (final r in recipes) {
    final id = r['id'];
    if (id is String) byId[id] = r;
  }

  final list = <JsonMap>[];
  final staleIds = <String>[];
  final normalized = normalizeList(raw);

  for (var i = 0; i < normalized.length; i++) {
    final it = normalized[i];
    final id = '${it['id']}';
    final indexed = it['type'] == 'library' ? byId[id] : null;
    final recipe = indexed ?? _asMap(it['recipe']) ?? _asMap(it['snap']);
    if (recipe != null) {
      list.add({
        'id': id,
        'type': it['type'],
        'savedAt': it['savedAt'],
        'recipe': recipe,
      });
    } else {
      staleIds.add(id);
    }
  }

  // ⚠️ 源实现依赖 JS Array.sort 的稳定性。Dart 的 List.sort 不保证稳定，
  //    因此显式带上原始下标做最终裁决，使 savedAt 相同时的顺序与源实现一致。
  final indexedList = [
    for (var i = 0; i < list.length; i++) MapEntry(i, list[i]),
  ];
  indexedList.sort((a, b) {
    final bySaved = _asInt(b.value['savedAt'])
        .compareTo(_asInt(a.value['savedAt']));
    return bySaved != 0 ? bySaved : a.key.compareTo(b.key);
  });

  return (
    list: indexedList.map((e) => e.value).toList(growable: false),
    staleIds: staleIds,
  );
}

List<JsonMap> clearList() => [];
