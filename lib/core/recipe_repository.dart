/// 配方数据仓库：从内置资产加载 664KB 数据集，并提供查询能力。
///
/// 设计取舍：
/// - 列表 / 搜索 / 收藏只加载 `recipes-lite.json`（156KB），
///   全量库 `recipes.json`（381KB）留给详情页按需加载，避免首屏解析压力。
/// - 图片尺寸表（124KB）虽然是"防抖动"用途，但在 APP 当前拿不到图片二进制的情况下
///   （见迁移文档 §9.1 / 决策项 4），它反而成了占位块还原真实排版的关键依据。
library;

import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:isolate';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import 'models.dart';
import 'ptp/param_keys.dart';
import 'recipe_search.dart';

class RecipeRepository {
  RecipeRepository._(
    this._bundle, {
    required this.meta,
    required this.staticRecipes,
    required this.archivedRecipes,
    required this.curatedRecipes,
    required this.imageSizes,
    required this._titleOverrides,
  }) : recipes = [...curatedRecipes, ...staticRecipes];

  final AssetBundle _bundle;

  static const String liteAssetPath = 'assets/data/recipes-lite.json';
  static const String fullAssetPath = 'assets/data/recipes.json';
  static const String imageSizesAssetPath = 'assets/data/image-sizes.json';
  static const String mockAssetPath = 'assets/data/mock-recipes.json';
  static const String selectionAssetPath = 'assets/data/recipe-selection.json';
  final Map<String, String> _titleOverrides;

  /// 「我的收录」资产（用户自己策展的配方）。
  static const String curatedLiteAssetPath =
      'assets/data/curated-recipes-lite.json';
  static const String curatedFullAssetPath = 'assets/data/curated-recipes.json';
  static const String curatedImageSizesAssetPath =
      'assets/data/curated-image-sizes.json';

  /// 轻量索引的元信息。
  final RecipesMeta meta;

  /// 展示的静态库条目（当前329条），每篇来源只保留第一套。
  ///
  /// 来源全量快照保留360条；这里应用第一套参数展示规则。`data_assets_test` 的展示完整性
  /// 检查针对的就是它 —— 所以它与 [recipes] 分开暴露，避免把两者混为一谈。
  final List<RecipeLite> staticRecipes;

  /// 不进入浏览、搜索、推荐；保留历史收藏ID及其原始参数。
  final List<RecipeLite> archivedRecipes;

  late final List<RecipeLite> favoritesIndex = [...recipes, ...archivedRecipes];

  /// 「我的收录」条目（用户自己策展，当前 27 条）。
  ///
  /// 数据来自小程序云数据库的 `curatedRecipes` 集合，参数键是**中文**
  /// （静态库是英文），由 `param_keys.dart` 归一。
  final List<RecipeLite> curatedRecipes;

  /// 配方库最终列表 = **收录置顶** + 静态库。
  ///
  /// 与小程序口径一致（`curatedCache.js` 注释：「配方库页把收录置顶并入静态库」）。
  final List<RecipeLite> recipes;

  /// 图片相对路径 → 原始宽高。
  final Map<String, ImageSize> imageSizes;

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

  /// 未标注机型的配方条数（**整个库**，当前 104 = 静态库 92 + 收录 12）。
  ///
  /// 与 [query] 的 `onlyUnspecifiedModel` 口径一致（都作用于合并后的 [recipes]），
  /// 否则 UI 上「显示 92 条」而点进去看到 104 条，就是自相矛盾。
  /// 静态库自身的 92 条是**源数据现状**，由 `data_assets_test` 针对
  /// [staticRecipes] 单独断言。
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

  static bool get _useBackgroundIsolate =>
      !kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST');

  /// 从内置资产加载：并行读取 5 个 JSON 文件，在真机上用后台 Isolate 解析，
  /// 避免主线程卡死掉首帧。
  static Future<RecipeRepository> load({AssetBundle? bundle}) async {
    final assets = bundle ?? rootBundle;

    Future<String?> loadOptional(String path) async {
      try {
        return await assets.loadString(path);
      } catch (_) {
        return null;
      }
    }

    final results = await Future.wait<String?>([
      assets.loadString(liteAssetPath),
      assets.loadString(selectionAssetPath),
      loadOptional(curatedLiteAssetPath),
      assets.loadString(imageSizesAssetPath),
      loadOptional(curatedImageSizesAssetPath),
    ]);

    final payload = _LiteParseInput(
      liteJson: results[0]!,
      selectionJson: results[1]!,
      curatedLiteJson: results[2],
      imageSizesJson: results[3]!,
      curatedImageSizesJson: results[4],
    );

    final parsed = _useBackgroundIsolate
        ? await _runParseLiteInIsolate(payload)
        : _parseLiteBundle(payload);

    return RecipeRepository._(
      assets,
      meta: parsed.meta,
      staticRecipes: parsed.staticRecipes,
      archivedRecipes: parsed.archivedRecipes,
      curatedRecipes: parsed.curatedRecipes,
      imageSizes: parsed.imageSizes,
      titleOverrides: parsed.titleOverrides,
    );
  }

  /// 首页精简场景分类与语义扩展词表（单一数据源，供配方库与 Dock 搜索共用）。
  static const List<String> curatedSceneChips = ['人像', '风景', '静物'];
  static const Map<String, List<String>> _sceneKeywordGroups = {
    '人像': ['人像', '肤色', '直闪', '港风', '约会', '肖像', '街拍'],
    '风景': [
      '风光',
      '风景',
      '海滨',
      '冬日',
      '秋',
      '夏',
      '日落',
      '夜景',
      '晴日',
      '自然',
      '山',
      '海',
      '轮渡',
    ],
    '静物': ['花卉', '静物', '木质', '窗', '建筑', '室内', '复古', '黑白', '日常', '咖啡'],
  };

  /// 按关键词搜索，保持源顺序。纯函数实现见 [searchRecipes]。
  List<RecipeLite> search(String keyword) {
    final trimmed = keyword.trim();
    final expanded = _sceneKeywordGroups[trimmed];
    if (expanded != null) {
      return recipes
          .where((r) => expanded.any((term) => matchRecipe(r, term)))
          .toList(growable: false);
    }
    return searchRecipes(recipes, keyword);
  }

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

  /// 首页精简场景筛选芯片：固定人像 / 风景 / 静物，避免碎片标签分散注意力。
  List<String> get sceneChips => curatedSceneChips;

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
  late final Map<String, RecipeLite> _byId = {
    for (final r in favoritesIndex) r.id: r,
  };

  /// 按 id 取轻量索引条目；不在索引里返回 null。
  RecipeLite? findLiteById(String id) => _byId[id];

  /// 成功后直接使用按 id 建好的哈希表；首次加载期间共享读取与解析任务。
  Map<String, Recipe>? _fullCache;
  Map<String, Recipe>? _curatedFullCache;
  Future<Map<String, Recipe>>? _fullLoading;
  Future<Map<String, Recipe>>? _curatedFullLoading;

  /// 按 id 取全量配方。
  ///
  /// 静态库与收录是两个资产文件，故分两次解析、分开缓存 ——
  /// 收录只有 26KB，不该为了查一条静态配方而把它一起读进来，反之亦然。
  Future<Recipe?> findFullById(String id) async {
    final curated = id.startsWith('cur-');
    var cached = curated ? _curatedFullCache : _fullCache;
    if (cached == null) {
      final pending = curated
          ? _curatedFullLoading ??= _loadFull(
              curatedFullAssetPath,
              canonicalizeParameters: true,
            )
          : _fullLoading ??= _loadFull(fullAssetPath);
      try {
        cached = await pending;
        if (curated) {
          _curatedFullCache = cached;
        } else {
          _fullCache = cached;
        }
      } finally {
        // 失败不占住缓存；只释放本次任务，避免旧调用清掉新重试。
        if (curated) {
          if (identical(_curatedFullLoading, pending)) {
            _curatedFullLoading = null;
          }
        } else if (identical(_fullLoading, pending)) {
          _fullLoading = null;
        }
      }
    }
    return cached[id];
  }

  Future<Map<String, Recipe>> _loadFull(
    String assetPath, {
    bool canonicalizeParameters = false,
  }) async {
    final rawText = await _bundle.loadString(assetPath);
    final input = _FullParseInput(
      rawText: rawText,
      titleOverrides: Map<String, String>.of(_titleOverrides),
      canonicalizeParameters: canonicalizeParameters,
    );
    return _useBackgroundIsolate
        ? _runParseFullInIsolate(input)
        : _parseFullMap(input);
  }

  /// 仅用于测试直接验证真实 Isolate 消息边界，确保不会捕获任何不可发送对象。
  static Future<RecipeRepository> loadInIsolateForTest({
    AssetBundle? bundle,
  }) async {
    final assets = bundle ?? rootBundle;
    Future<String?> loadOptional(String path) async {
      try {
        return await assets.loadString(path);
      } catch (_) {
        return null;
      }
    }

    final results = await Future.wait<String?>([
      assets.loadString(liteAssetPath),
      assets.loadString(selectionAssetPath),
      loadOptional(curatedLiteAssetPath),
      assets.loadString(imageSizesAssetPath),
      loadOptional(curatedImageSizesAssetPath),
    ]);

    final parsed = await _runParseLiteInIsolate(
      _LiteParseInput(
        liteJson: results[0]!,
        selectionJson: results[1]!,
        curatedLiteJson: results[2],
        imageSizesJson: results[3]!,
        curatedImageSizesJson: results[4],
      ),
    );
    return RecipeRepository._(
      assets,
      meta: parsed.meta,
      staticRecipes: parsed.staticRecipes,
      archivedRecipes: parsed.archivedRecipes,
      curatedRecipes: parsed.curatedRecipes,
      imageSizes: parsed.imageSizes,
      titleOverrides: parsed.titleOverrides,
    );
  }
}

/// 顶层隔离调用入口：闭包只捕获纯数据 [input]，避免 Dart 捕获外层 `AssetBundle` 或 `this`。
Future<_LiteParseResult> _runParseLiteInIsolate(_LiteParseInput input) =>
    Isolate.run(() => _parseLiteBundle(input));

Future<Map<String, Recipe>> _runParseFullInIsolate(_FullParseInput input) =>
    Isolate.run(() => _parseFullMap(input));

class _FullParseInput {
  const _FullParseInput({
    required this.rawText,
    required this.titleOverrides,
    required this.canonicalizeParameters,
  });

  final String rawText;
  final Map<String, String> titleOverrides;
  final bool canonicalizeParameters;
}

class _LiteParseInput {
  const _LiteParseInput({
    required this.liteJson,
    required this.selectionJson,
    required this.curatedLiteJson,
    required this.imageSizesJson,
    required this.curatedImageSizesJson,
  });

  final String liteJson;
  final String selectionJson;
  final String? curatedLiteJson;
  final String imageSizesJson;
  final String? curatedImageSizesJson;
}

class _LiteParseResult {
  const _LiteParseResult({
    required this.meta,
    required this.staticRecipes,
    required this.archivedRecipes,
    required this.curatedRecipes,
    required this.imageSizes,
    required this.titleOverrides,
  });

  final RecipesMeta meta;
  final List<RecipeLite> staticRecipes;
  final List<RecipeLite> archivedRecipes;
  final List<RecipeLite> curatedRecipes;
  final Map<String, ImageSize> imageSizes;
  final Map<String, String> titleOverrides;
}

_LiteParseResult _parseLiteBundle(_LiteParseInput input) {
  final liteMap = jsonDecode(input.liteJson) as Map<String, dynamic>;
  final metaJson = liteMap['meta'] as Map<String, dynamic>? ?? const {};
  final listJson = liteMap['recipes'] as List<dynamic>? ?? const [];

  final selection = jsonDecode(input.selectionJson) as Map<String, dynamic>;
  final hiddenIds = (selection['hiddenIds'] as List? ?? const [])
      .whereType<String>()
      .toSet();
  final titleOverrides = Map<String, String>.from(
    selection['titleOverrides'] as Map? ?? const {},
  );
  final allStatic = listJson
      .whereType<Map<String, dynamic>>()
      .map(
        (json) => RecipeLite.fromJson({
          ...json,
          'titleZh': ?titleOverrides[json['id']],
        }),
      )
      .toList(growable: false);
  final staticRecipes = allStatic
      .where((r) => !hiddenIds.contains(r.id))
      .toList(growable: false);
  final archivedRecipes = allStatic
      .where((r) => hiddenIds.contains(r.id))
      .toList(growable: false);

  // 「我的收录」：与静态库分开的资产文件，解析失败时降级为无收录，不成为单点故障。
  var curatedRecipes = <RecipeLite>[];
  if (input.curatedLiteJson != null) {
    try {
      final cRaw = jsonDecode(input.curatedLiteJson!);
      curatedRecipes = ((cRaw as Map<String, dynamic>)['recipes'] as List)
          .whereType<Map<String, dynamic>>()
          .map(RecipeLite.fromJson)
          .toList(growable: false);
    } catch (_) {
      curatedRecipes = const [];
    }
  }

  final sizes = <String, ImageSize>{};
  void addSizes(Map<String, dynamic> raw) {
    raw.forEach((key, value) {
      if (value is List) sizes[key] = ImageSize.fromJson(value);
    });
  }

  addSizes(jsonDecode(input.imageSizesJson) as Map<String, dynamic>);
  if (input.curatedImageSizesJson != null) {
    try {
      final cSizes =
          jsonDecode(input.curatedImageSizesJson!) as Map<String, dynamic>;
      addSizes((cSizes['sizes'] as Map).cast<String, dynamic>());
    } catch (_) {
      // 无尺寸表也能用：只是占位块尺寸退化
    }
  }

  return _LiteParseResult(
    meta: RecipesMeta.fromJson({
      ...metaJson,
      'count': staticRecipes.length,
      'sourceCount': metaJson['count'],
    }),
    staticRecipes: staticRecipes,
    archivedRecipes: archivedRecipes,
    curatedRecipes: curatedRecipes,
    imageSizes: sizes,
    titleOverrides: titleOverrides,
  );
}

Map<String, Recipe> _parseFullMap(_FullParseInput input) {
  final raw = jsonDecode(input.rawText);
  final list =
      (raw as Map<String, dynamic>)['recipes'] as List<dynamic>? ?? const [];
  final map = <String, Recipe>{};
  for (final item in list) {
    if (item is! Map<String, dynamic>) continue;
    final r = Recipe.fromJson({
      ...item,
      'titleZh': ?input.titleOverrides[item['id']],
    });
    if (!input.canonicalizeParameters) {
      map[r.id] = r;
      continue;
    }
    // 收录的参数键是中文且写法不统一，入口归一成静态库的英文键。
    // 只对收录做，不碰静态库。
    map[r.id] = Recipe(
      id: r.id,
      title: r.title,
      titleZh: r.titleZh,
      cameraName: r.cameraName,
      sourceFacts: r.sourceFacts,
      cameraCompatibility: r.cameraCompatibility,
      category: r.category,
      date: r.date,
      url: r.url,
      models: r.models,
      tags: r.tags,
      params: canonicalizeParams(r.params).cast<String, String>(),
      images: r.images,
    );
  }
  return map;
}
