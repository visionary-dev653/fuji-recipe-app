/// 「我的配方」收藏仓储：把 [favorites] 的纯函数接到本地存储上。
///
/// 对应小程序的 `wx.setStorageSync('favorites', ...)`。
///
/// ⚠️ **两条不可违反的约束（来自源项目的历史事故，详见 favorites.dart 头部）**：
/// 1. 写入收藏时**必须固化最小快照**（[buildSnapshot]）—— 云收录配方
///    （id 前缀 `cur-`）不在本地静态索引里，只存 id 的引用式收藏在读取端
///    判不出实体，**曾被当成失效条目静默永久删除**。
/// 2. [resolved] 返回的 `staleIds` **绝不能用来删 storage** ——
///    判「失效」的唯一依据只是本地静态索引，而云收录配方天然不在索引内。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'favorites.dart';
import 'models.dart';

/// 收藏条目的本地存储。
abstract class FavoritesStore {
  Future<List<JsonMap>> load();

  Future<void> save(List<JsonMap> list);
}

/// 基于 `shared_preferences` 的实现（生产用）。
class SharedPrefsFavoritesStore implements FavoritesStore {
  const SharedPrefsFavoritesStore();

  /// 与小程序一致的 key。
  static const String storageKey = 'favorites';

  @override
  Future<List<JsonMap>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      return normalizeList(decoded);
    } catch (_) {
      // 存储不可用或损坏时不能让启动与「我的配方」整页崩掉，退化为空列表。
      // 注意：**不覆盖写回** —— 保留原始数据，避免二次损坏。
      return const [];
    }
  }

  @override
  Future<void> save(List<JsonMap> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(storageKey, jsonEncode(list));
  }
}

/// 内存实现（测试用，避开插件通道）。
class InMemoryFavoritesStore implements FavoritesStore {
  InMemoryFavoritesStore([List<JsonMap>? initial])
    : _list = normalizeList(initial ?? const []);

  List<JsonMap> _list;

  @override
  Future<List<JsonMap>> load() async => normalizeList(_list);

  @override
  Future<void> save(List<JsonMap> list) async => _list = normalizeList(list);
}

/// 收藏仓储。UI 通过 [ChangeNotifier] 订阅变化。
class FavoritesRepository extends ChangeNotifier {
  FavoritesRepository({required this.store, required this.recipes});

  final FavoritesStore store;

  /// 轻量索引（供 [resolved] 合并真实配方数据）。
  final List<RecipeLite> recipes;

  List<JsonMap> _entries = const [];
  bool _loaded = false;

  List<JsonMap> get entries => _entries;

  bool get isLoaded => _loaded;

  int get count => _entries.length;

  Future<void> load() async {
    _entries = await store.load();
    _loaded = true;
    notifyListeners();
  }

  /// 直接注入启动阶段已并行读出的收藏条目，避免二次等待 I/O。
  void hydrate(List<JsonMap> entries) {
    _entries = normalizeList(entries);
    _loaded = true;
    notifyListeners();
  }

  bool isFavorite(String id) => hasId(_entries, id);

  /// 由轻量索引条目构造**最小渲染快照**（写入收藏时的强制步骤）。
  static JsonMap snapshotOf(RecipeLite r) =>
      buildSnapshot({
        'id': r.id,
        'title': r.title,
        'titleZh': r.titleZh,
        'category': r.category,
        'models': r.models,
        'coverRel': r.coverRel,
      }) ??
      // 极端情况：连标题都没有（不应发生），至少保住 id 与封面，
      // 否则这条收藏在索引缺失时将无法渲染。
      {'titleZh': r.id, if (r.coverRel.isNotEmpty) 'coverRel': r.coverRel};

  /// 收藏 / 取消收藏。返回 true 表示现在是已收藏状态。
  Future<bool> toggle(RecipeLite recipe, {int? savedAt}) async {
    if (isFavorite(recipe.id)) {
      await removeMany([recipe.id]);
      return false;
    }
    final previous = _entries;
    final r = addEntry(
      _entries,
      recipe.id,
      'library',
      null,
      savedAt,
      snapshotOf(recipe),
    );
    // 已存在时 addEntry 返回 added=false 且列表不变
    _entries = r.list;
    try {
      await store.save(_entries);
    } catch (_) {
      _entries = previous;
      rethrow;
    }
    notifyListeners();
    return true;
  }

  /// 批量移除（**只由用户显式操作触发**，绝不由 staleIds 自动触发）。
  Future<void> removeMany(List<String> ids) async {
    final previous = _entries;
    _entries = removeByIds(_entries, ids);
    try {
      await store.save(_entries);
    } catch (_) {
      _entries = previous;
      notifyListeners();
      rethrow;
    }
    notifyListeners();
  }

  /// 撤销移除：把先前完整保存的收藏条目原样放回，保留云端快照与原始收藏时间。
  Future<void> restoreEntry(JsonMap entry) async {
    final id = entry['id'];
    if (id is! String || id.isEmpty || isFavorite(id)) return;
    final previous = _entries;
    _entries = normalizeList([entry, ..._entries]);
    try {
      await store.save(_entries);
    } catch (_) {
      _entries = previous;
      notifyListeners();
      rethrow;
    }
    notifyListeners();
  }

  /// 归一化 + 合并真实配方数据，供页面渲染。
  ///
  /// ⚠️ 调用方**不得**因 `staleIds` 非空就调用 [removeMany]。
  ({List<JsonMap> list, List<String> staleIds}) resolved() =>
      resolveList(_entries, _recipeMaps());

  List<JsonMap> _recipeMaps() => [
    for (final r in recipes)
      {
        'id': r.id,
        'title': r.title,
        'titleZh': r.titleZh,
        'category': r.category,
        'models': r.models,
        'tags': r.tags,
        'coverRel': r.coverRel,
      },
  ];
}
