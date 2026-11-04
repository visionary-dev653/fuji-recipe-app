/// 配方数据模型。
///
/// 数据来源：微信小程序「胶片配方顾问」导出的 JSON 资产（见 assets/data/manifest.json）。
/// 导出采用「保持源结构、不做语义加工」原则，因此模型层必须忠实还原源数据的**真实语义**，
/// 尤其是下面反复强调的 `models` 空数组问题。
library;

/// 数据集元信息，对应 JSON 顶层的 `meta`。
class RecipesMeta {
  const RecipesMeta({
    required this.source,
    required this.snapshot,
    required this.count,
    this.note = '',
    this.schemaVersion = 0,
    this.scope = '',
    this.sourceManifest = '',
    this.raw = const {},
  });

  /// 数据来源站点，例如 "Fuji X Weekly (https://fujixweekly.com/)"。
  final String source;

  /// 源数据快照日期，例如 "2026-08-30"。
  final String snapshot;

  /// 条目数。应与当前来源实际解析出的条数一致。
  final int count;

  final String note;

  final int schemaVersion;
  final String scope;
  final String sourceManifest;

  /// 完整源元信息，避免同步时丢掉后续扩展或来源审计字段。
  final Map<String, dynamic> raw;

  factory RecipesMeta.fromJson(Map<String, dynamic> json) {
    return RecipesMeta(
      source: json['source'] as String? ?? '',
      snapshot: json['snapshot'] as String? ?? '',
      count: (json['count'] as num?)?.toInt() ?? 0,
      note: json['note'] as String? ?? '',
      schemaVersion: (json['schemaVersion'] as num?)?.toInt() ?? 0,
      scope: json['scope'] as String? ?? '',
      sourceManifest: json['sourceManifest'] as String? ?? '',
      raw: Map<String, dynamic>.unmodifiable(json),
    );
  }
}

/// 配方轻量索引条目，对应 `recipes-lite.json` 的 `recipes[]`。
///
/// 列表页 / 搜索 / 收藏只依赖本模型，不预加载全量参数库，保持首屏轻量。
class RecipeLite {
  const RecipeLite({
    required this.id,
    required this.title,
    required this.titleZh,
    required this.category,
    required this.models,
    required this.tags,
    required this.coverRel,
    this.curated = false,
  });

  final String id;

  /// 英文原标题（来自 Fuji X Weekly）。
  final String title;

  /// 中文标题，列表页展示用。
  final String titleZh;

  /// 分类，例如 "X-Trans IV Recipes"。
  final String category;

  /// 适用机型。
  ///
  /// **空列表是合法值**，表示「未标注机型」，不是字段缺失或数据损坏。
  /// 当前静态库每组都有来源索引依据，个人收录仍可能未标注机型。
  ///
  /// 因此本字段是**非空 List**（不是 `List?`）。判断是否标注请用 [isModelUnspecified]，
  /// 且**不得**因为机型为空就把这些配方从列表 / 搜索结果中剔除。
  final List<String> models;

  /// 标签，形如 "风格 · 颗粒感"、"胶片·富士 Provia"。新静态库共72种。
  /// 新静态库有2条未附人工标签，因此允许为空。
  final List<String> tags;

  /// 封面在图片尺寸表中的相对路径（相对于源项目云存储根）。
  /// 可以是云端相对路径或原站完整HTTPS地址；尺寸以当前导出清单为准。
  final String coverRel;

  /// 是否为「策展收录」条目（源实现里的 `_curated`）。
  ///
  /// 静态导出条目全部为 false；只有云端收录（id 前缀 `cur-`）的条目为 true。
  /// 推荐引擎用它做同分平局裁决，并在合集判定时豁免「标签数 ≥8」这条线。
  final bool curated;

  /// 是否未标注机型。UI 应显示为「未标注机型」而非留空或报错。
  bool get isModelUnspecified => models.isEmpty;

  /// 仅用于测试构造变体（例如验证策展平局裁决）。
  RecipeLite copyWith({bool? curated}) => RecipeLite(
    id: id,
    title: title,
    titleZh: titleZh,
    category: category,
    models: models,
    tags: tags,
    coverRel: coverRel,
    curated: curated ?? this.curated,
  );

  /// 机型展示文案。
  /// 机型展示文案。
  ///
  /// 未给出机型不能证明兼容所有机型，来源缺项保持待确认。
  String get modelLabel => isModelUnspecified ? '机型待确认' : models.join(' / ');

  factory RecipeLite.fromJson(Map<String, dynamic> json) {
    return RecipeLite(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      titleZh: json['titleZh'] as String? ?? '',
      category: json['category'] as String? ?? '',
      // 用 ?? const [] 兜底：即使未来字段真的缺失，也退化成同一套「未标注」语义，
      // 而不是抛异常或产生 null 传播。
      models: _stringList(json['models']),
      tags: _stringList(json['tags']),
      coverRel: json['coverRel'] as String? ?? '',
      // 源实现里字段名带下划线前缀；两种写法都接受，便于对齐不同数据源。
      curated: (json['_curated'] ?? json['curated']) == true,
    );
  }

  static List<String> _stringList(Object? value) {
    if (value is! List) return const <String>[];
    return value.whereType<String>().toList(growable: false);
  }
}

/// 全量配方条目，对应 `recipes.json` 的 `recipes[]`。详情页使用。
class Recipe {
  const Recipe({
    required this.id,
    required this.title,
    required this.titleZh,
    required this.category,
    required this.date,
    required this.url,
    required this.models,
    required this.tags,
    required this.params,
    required this.images,
    this.cameraName = '',
    this.sourceFacts = const {},
    this.cameraCompatibility = const {},
  });

  final String id;
  final String title;
  final String titleZh;

  /// 相机专用短名称；中文标题独立用于 APP 展示。
  final String cameraName;

  /// 原始来源URL、HTML指纹及单文多组variant，不参与展示字符串猜测。
  final Map<String, dynamic> sourceFacts;

  /// 来源公布的机型范围及待复核条件；传输层必须保留其限制。
  final Map<String, dynamic> cameraCompatibility;
  final String category;

  /// 原文发布日期。
  final String date;

  /// Fuji X Weekly 原文链接。详情页须标注来源并提供该链接（版权要求，见迁移文档 §9.1）。
  final String url;

  /// 同 [RecipeLite.models]：空列表 = 未标注机型，是合法值。
  final List<String> models;
  final List<String> tags;

  /// 原文菜单参数事实，保留半步、备选值与字段插入顺序，不在模型层补默认值。
  final Map<String, String> params;

  /// 云端相对路径或原站HTTPS引用；仅字符串，不含图片二进制。
  final List<String> images;

  bool get isModelUnspecified => models.isEmpty;

  /// 机型展示文案。
  ///
  /// ⚠️ 源数据里 models 为空的配方**不是「未标注」**，而是通用性更强 ——
  /// 对绝大多数富士机型都成立（用户口径）。曾经显示「未标注机型」，
  /// 那会把「数据少一个字段」误读成「这条配方有问题」。
  String get modelLabel => isModelUnspecified ? '机型待确认' : models.join(' / ');

  factory Recipe.fromJson(Map<String, dynamic> json) {
    final rawParams = json['params'];
    final params = <String, String>{};
    if (rawParams is Map) {
      rawParams.forEach((key, value) {
        params['$key'] = value == null ? '' : '$value';
      });
    }
    return Recipe(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      titleZh: json['titleZh'] as String? ?? '',
      cameraName: json['cameraName'] as String? ?? '',
      sourceFacts: json['sourceFacts'] is Map
          ? Map<String, dynamic>.unmodifiable(
              Map<String, dynamic>.from(json['sourceFacts'] as Map),
            )
          : const {},
      cameraCompatibility: json['cameraCompatibility'] is Map
          ? Map<String, dynamic>.unmodifiable(
              Map<String, dynamic>.from(json['cameraCompatibility'] as Map),
            )
          : const {},
      category: json['category'] as String? ?? '',
      date: json['date'] as String? ?? '',
      url: json['url'] as String? ?? '',
      models: RecipeLite._stringList(json['models']),
      tags: RecipeLite._stringList(json['tags']),
      params: params,
      images: RecipeLite._stringList(json['images']),
    );
  }
}

/// 图片原始尺寸，对应 `image-sizes.json`（960 个键，形如 `[宽, 高]`）。
///
/// 用途：在图片尚未加载时按真实宽高比占位，避免首屏布局抖动。
/// APP 目前拿不到图片二进制（见迁移文档 §9.1 / 决策项 4），
/// 所以这个尺寸表在原型阶段反而更有价值 —— 占位块能与真实图片排版一致。
class ImageSize {
  const ImageSize(this.width, this.height);

  final int width;
  final int height;

  double get aspectRatio => height == 0 ? 1.0 : width / height;

  factory ImageSize.fromJson(List<dynamic> json) {
    return ImageSize(
      (json.isNotEmpty ? json[0] as num? : null)?.toInt() ?? 0,
      (json.length > 1 ? json[1] as num? : null)?.toInt() ?? 0,
    );
  }
}
