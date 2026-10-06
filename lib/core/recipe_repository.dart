/// 配方数据仓库：从内置资产加载 664KB 数据集，并提供查询能力。
///
/// 设计取舍：
/// - 列表 / 搜索 / 收藏只加载 `recipes-lite.json`（156KB），
///   全量库 `recipes.json`（381KB）留给详情页按需加载，避免首屏解析压力。
/// - 图片尺寸表（124KB）虽然是"防抖动"用途，但在 APP 当前拿不到图片二进制的情况下
///   （见迁移文档 §9.1 / 决策项 4），它反而成了占位块还原真实排版的关键依据。
library;

import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import 'models.dart';
import 'recipe_search.dart';

class RecipeRepository {
  RecipeRepository._({
    required this.meta,
    required this.recipes,
    required this.imageSizes,
  });

  static const String liteAssetPath = 'assets/data/recipes-lite.json';
  static const String fullAssetPath = 'assets/data/recipes.json';
  static const String imageSizesAssetPath = 'assets/data/image-sizes.json';
  static const String mockAssetPath = 'assets/data/mock-recipes.json';

  /// 轻量索引的元信息。
  final RecipesMeta meta;

  /// 全量轻量索引条目（当前 358 条），顺序与源数据一致。
  final List<RecipeLite> recipes;

  /// 图片相对路径 → 原始宽高。
  final Map<String, ImageSize> imageSizes;

  /// 全量库缓存，首次访问详情时才解析。
  List<Recipe>? _fullCache;

  /// 分类列表，按条目数降序（与列表页筛选器展示顺序一致）。
  late final List<String> categories = _countBy((r) => r.category).keys
      .toList();

  /// 标签列表，按出现次数降序。全库共 75 种。
  late final List<String> tags = (() {
    final counts = <String, int>{};
    for (final r in recipes) {
      for (final t in r.tags) {
        counts[t] = (counts[t] ?? 0) + 1;
      }
    }
    final list = counts.keys.toList()
      ..sort((a, b) {
        final byCount = counts[b]!.compareTo(counts[a]!);
        return byCount != 0 ? byCount : a.compareTo(b);
      });
    return list;
  })();

  /// 未标注机型的配方条数（当前 92）。用于在 UI 上诚实地展示数据状况。
  late final int unspecifiedModelCount = recipes
      .where((r) => r.isModelUnspecified)
      .length;

  Map<String, int> _countBy(String Function(RecipeLite) key) {
    final counts = <String, int>{};
    for (final r in recipes) {
      final k = key(r);
      counts[k] = (counts[k] ?? 0) + 1;
    }
    final entries = counts.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        return byCount != 0 ? byCount : a.key.compareTo(b.key);
      });
    return Map.fromEntries(entries);
  }

  /// 从内置资产加载。
  static Future<RecipeRepository> load() async {
    final liteRaw = jsonDecode(await rootBundle.loadString(liteAssetPath));
    final liteMap = liteRaw as Map<String, dynamic>;
    final metaJson = liteMap['meta'] as Map<String, dynamic>? ?? const {};
    final listJson = liteMap['recipes'] as List<dynamic>? ?? const [];

    final recipes = listJson
        .whereType<Map<String, dynamic>>()
        .map(RecipeLite.fromJson)
        .toList(growable: false);

    final sizesRaw = jsonDecode(
      await rootBundle.loadString(imageSizesAssetPath),
    );
    final sizes = <String, ImageSize>{};
    (sizesRaw as Map<String, dynamic>).forEach((key, value) {
      if (value is List) sizes[key] = ImageSize.fromJson(value);
    });

    return RecipeRepository._(
      meta: RecipesMeta.fromJson(metaJson),
      recipes: recipes,
      imageSizes: sizes,
    );
  }

  /// 按关键词搜索，保持源顺序。纯函数实现见 [searchRecipes]。
  List<RecipeLite> search(String keyword) => searchRecipes(recipes, keyword);

  /// 组合筛选：关键词 + 分类 + 标签 + 机型。
  ///
  /// [category] / [tag] / [model] 为 null 表示不限制。
  /// [onlyUnspecifiedModel] 为 true 时只返回未标注机型的条目（92 条），
  /// 便于在 UI 上单独查看这批数据。
  List<RecipeLite> query({
    String keyword = '',
    String? category,
    String? tag,
    String? model,
    bool onlyUnspecifiedModel = false,
  }) {
    var result = search(keyword);
    if (category != null) {
      result = result
          .where((r) => r.category == category)
          .toList(growable: false);
    }
    if (tag != null) {
      result = result
          .where((r) => r.tags.contains(tag))
          .toList(growable: false);
    }
    if (model != null) {
      result = result
          .where((r) => r.models.contains(model))
          .toList(growable: false);
    }
    if (onlyUnspecifiedModel) {
      result = result
          .where((r) => r.isModelUnspecified)
          .toList(growable: false);
    }
    return result;
  }

  /// 全部机型（去重、排序）。
  late final List<String> allModels = (() {
    final set = <String>{};
    for (final r in recipes) {
      set.addAll(r.models);
    }
    return set.toList()..sort();
  })();

  /// 取封面原始尺寸；命中率 358/358，理论上不会返回 null，但仍允许兜底。
  ImageSize? coverSize(RecipeLite recipe) => imageSizes[recipe.coverRel];

  /// id → 轻量索引条目。首次访问时构建，供「我的配方」等按 id 回查。
  late final Map<String, RecipeLite> _byId = {for (final r in recipes) r.id: r};

  /// 按 id 取轻量索引条目；不在索引里（如云端收录 `cur-`）返回 null。
  RecipeLite? findLiteById(String id) => _byId[id];

  /// 按 id 取全量配方（首次调用会解析 381KB JSON 并缓存）。
  Future<Recipe?> findFullById(String id) async {
    final cached = _fullCache;
    if (cached == null) {
      final raw = jsonDecode(await rootBundle.loadString(fullAssetPath));
      final list =
          (raw as Map<String, dynamic>)['recipes'] as List<dynamic>? ??
          const [];
      _fullCache = list
          .whereType<Map<String, dynamic>>()
          .map(Recipe.fromJson)
          .toList(growable: false);
    }
    for (final r in _fullCache!) {
      if (r.id == id) return r;
    }
    return null;
  }
}
