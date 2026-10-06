/// 极简水印边框**版面计算**（watermark-only）。
///
/// 逐行移植自小程序 `miniprogram/utils/watermark.js` 的 `buildWatermarkPlan`
/// 及其依赖的纯工具函数。该模块**只产出受控绘制参数**，实际绘制在小程序侧由
/// canvas 完成；Flutter 侧对应 `lib/ui/import/watermark_painter.dart`。
///
/// 正确性由 `test/watermark_plan_golden_test.dart` 对原始 JS 做差分比对保证。
///
/// ⚠️ **最大的坑不是算法，而是画布面积上限**（源实现注释里的「最贵的静默事故」）：
/// iOS 上 canvas 面积过线**不报错，而是静默失效** —— 绘制被丢弃、读回像素全 0，
/// 随后导出必然失败，用户只看到「生成失败」。源实现在**真机**上实测出硬线是
/// **面积 16,777,216 px**（不是单边！4096×4096 可用、4096×4097 即失效），
/// 于是取 12MP 为上限留约 28% 余量。
/// 缩放时必须**同时缩小照片与边框/页脚等所有几何量** —— 只缩照片会导致
/// 重新计算的画布再次超限（夹逼不收敛），导出随即失败。
library;

import 'dart:math' as math;

/// 设计稿卡片宽度（缩放基准）。
const int cardWidth = 600;

/// 单边兜底：只对极端长条有意义，真正的硬约束是面积上限。
const int maxCanvasDimension = 8192;

/// 画布面积硬上限（真机实测硬线 16,777,216 px，取 12MP 留余量）。
const int maxCanvasPixels = 12 * 1000 * 1000;

/// 缩放后取整会引入最多 1px 级误差，用 0.999 吸收。
const double scaleSafety = 0.999;

/// 品牌 logo 资源路径（源实现的包内路径；Flutter 侧换成 assets 路径）。
const String brandLogo = '/assets/brand/fujifilm-logo.png';

/// 分享码目标页。
const String targetPage = 'pages/library/library';

/// 边框档位 → 设计稿内边距。
const Map<String, ({String label, int padding})> borderWidths = {
  'narrow': (label: '窄边框', padding: 18),
  'medium': (label: '中边框', padding: 30),
  'wide': (label: '宽边框', padding: 46),
};

/// 输出文件类型归一化。
const Map<String, String> outputFileTypes = {
  'jpg': 'jpg',
  'jpeg': 'jpg',
  'png': 'png',
};

const List<String> _orientations = [
  'up',
  'up-mirrored',
  'down',
  'down-mirrored',
  'right',
  'left',
  'right-mirrored',
  'left-mirrored',
];

/// 方向 → 仿射变换 `[a, b, c, d, e, f]`。
List<double> getOrientationTransform(
  String orientation,
  num sourceWidth,
  num sourceHeight,
) {
  switch (orientation) {
    case 'up-mirrored':
      return [-1, 0, 0, 1, sourceWidth.toDouble(), 0];
    case 'down':
      return [-1, 0, 0, -1, sourceWidth.toDouble(), sourceHeight.toDouble()];
    case 'down-mirrored':
      return [1, 0, 0, -1, 0, sourceHeight.toDouble()];
    case 'right':
      return [0, 1, -1, 0, sourceHeight.toDouble(), 0];
    case 'left':
      return [0, -1, 1, 0, 0, sourceWidth.toDouble()];
    case 'right-mirrored':
      return [0, -1, -1, 0, sourceHeight.toDouble(), sourceWidth.toDouble()];
    case 'left-mirrored':
      return [0, 1, 1, 0, 0, 0];
    default:
      return [1, 0, 0, 1, 0, 0];
  }
}

/// JS 真值：null/undefined/''/0/NaN/false 为假。
bool _truthy(Object? v) {
  if (v == null) return false;
  if (v is bool) return v;
  if (v is num) return v != 0 && !v.isNaN;
  if (v is String) return v.isNotEmpty;
  return true;
}

/// 清洗文本：折叠空白、去首尾、按 UTF-16 码元截断。
///
/// ⚠️ 源实现是 `String(value || '')` —— 注意 **`0` 也是假值**，
/// 传数字 0 会得到空串而不是 `"0"`。此处保持同样的语义。
String cleanText(Object? value, int maxLength) {
  final s = _truthy(value) ? '$value' : '';
  final collapsed = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return collapsed.length <= maxLength
      ? collapsed
      : collapsed.substring(0, maxLength);
}

/// JS `Number()` 的常用子集。
///
/// ⚠️ JSON 无法区分「键不存在」与「值为 null」，而 JS 里
/// `Number(undefined) === NaN`、`Number(null) === 0`。这里把 null 按
/// **undefined** 处理（JSON 场景下更常见），两者在源实现的校验里
/// 都会导致抛错，结果一致。
double _jsNumber(Object? v) {
  if (v == null) return double.nan;
  if (v is num) return v.toDouble();
  if (v is bool) return v ? 1 : 0;
  if (v is String) {
    final s = v.trim();
    if (s.isEmpty) return 0;
    final d = double.tryParse(s);
    if (d != null) return d;
    final i = int.tryParse(s);
    if (i != null) return i.toDouble();
    return double.nan;
  }
  return double.nan;
}

/// JS `Math.round`：向 +∞ 取半。
double _jsRound(double v) => (v + 0.5).floorToDouble();

/// 分享目标。
({String page, String scene}) buildShareTarget() =>
    (page: targetPage, scene: 'q=');

/// 解析分享码里的 `q=` 参数。无效时抛 [FormatException]。
String decodeScene(Object? scene) {
  final normalized = cleanText(scene, 64);
  final matched = RegExp(r'(?:^|&)q=([^&]*)').firstMatch(normalized);
  if (matched == null) {
    throw const FormatException('分享码参数无效');
  }
  return Uri.decodeComponent(matched[1]!.replaceAll('+', '%20'));
}

String _pad2(int v) => v.toString().padLeft(2, '0');

/// `2026.10.06 23:45:07`
String formatDateTime(DateTime d) =>
    '${d.year}.${_pad2(d.month)}.${_pad2(d.day)} '
    '${_pad2(d.hour)}:${_pad2(d.minute)}:${_pad2(d.second)}';

/// `2026.10.06`
String formatDate(DateTime d) => '${d.year}.${_pad2(d.month)}.${_pad2(d.day)}';

/// 水印边框绘制计划。
class WatermarkPlan {
  const WatermarkPlan({
    required this.canvasWidth,
    required this.canvasHeight,
    required this.photoRatio,
    required this.outputScale,
    required this.sourceType,
    required this.sourceOrientation,
    required this.sourcePixelWidth,
    required this.sourcePixelHeight,
    required this.orientationTransform,
    required this.fileType,
    required this.padding,
    required this.photoX,
    required this.photoY,
    required this.photoWidth,
    required this.photoHeight,
    required this.qrSize,
    required this.bottom,
    required this.author,
    required this.cameraModel,
    required this.showTime,
    required this.showParams,
    required this.paramsText,
    required this.hasFooterInfo,
    required this.modelFontSize,
    required this.metaFontSize,
    required this.lineGap,
    required this.footerContentH,
    required this.brandLogo,
    required this.brandLogoWidth,
    required this.brandLogoHeight,
    required this.authorFontSize,
    required this.dateText,
    required this.dateTimeText,
    required this.target,
  });

  final double canvasWidth;
  final double canvasHeight;
  final double photoRatio;
  final double outputScale;
  final Object? sourceType;
  final String sourceOrientation;
  final double sourcePixelWidth;
  final double sourcePixelHeight;
  final List<double> orientationTransform;
  final String fileType;
  final double padding;
  final double photoX;
  final double photoY;
  final double photoWidth;
  final double photoHeight;
  final double qrSize;
  final double bottom;
  final String author;
  final String cameraModel;
  final bool showTime;
  final bool showParams;
  final String paramsText;
  final bool hasFooterInfo;
  final double modelFontSize;
  final double metaFontSize;
  final double lineGap;
  final double footerContentH;
  final String brandLogo;
  final double brandLogoWidth;
  final double brandLogoHeight;
  final double authorFontSize;
  final String dateText;
  final String dateTimeText;
  final ({String page, String scene}) target;

  Map<String, Object?> toJson() => {
    'canvasWidth': canvasWidth,
    'canvasHeight': canvasHeight,
    'photoRatio': photoRatio,
    'outputScale': outputScale,
    'sourceType': sourceType,
    'sourceOrientation': sourceOrientation,
    'sourcePixelWidth': sourcePixelWidth,
    'sourcePixelHeight': sourcePixelHeight,
    'orientationTransform': orientationTransform,
    'fileType': fileType,
    'padding': padding,
    'photoX': photoX,
    'photoY': photoY,
    'photoWidth': photoWidth,
    'photoHeight': photoHeight,
    'qrSize': qrSize,
    'bottom': bottom,
    'author': author,
    'cameraModel': cameraModel,
    'showTime': showTime,
    'showParams': showParams,
    'paramsText': paramsText,
    'hasFooterInfo': hasFooterInfo,
    'modelFontSize': modelFontSize,
    'metaFontSize': metaFontSize,
    'lineGap': lineGap,
    'footerContentH': footerContentH,
    'brandLogo': brandLogo,
    'brandLogoWidth': brandLogoWidth,
    'brandLogoHeight': brandLogoHeight,
    'authorFontSize': authorFontSize,
    'dateText': dateText,
    'dateTimeText': dateTimeText,
    'target': {'page': target.page, 'scene': target.scene},
  };
}

/// 构建水印边框计划。
///
/// [now] 用来替代源实现内部的 `new Date()` —— 让差分测试可复现；
/// 生产环境不传即为当前时间。
WatermarkPlan buildWatermarkPlan(
  Map<String, Object?> options, {
  DateTime? now,
}) {
  final border = borderWidths[options['borderWidth']];
  if (border == null) {
    throw const FormatException('水印边框无效');
  }

  final sourceWidth = _jsNumber(options['sourceWidth']);
  final sourceHeight = _jsNumber(options['sourceHeight']);
  if (!sourceWidth.isFinite ||
      !sourceHeight.isFinite ||
      sourceWidth <= 0 ||
      sourceHeight <= 0) {
    throw const FormatException('照片尺寸无效');
  }

  final author = cleanText(options['authorName'], 20);
  final cameraModel = cleanText(options['cameraModel'], 20);
  final showTime = options['showTime'] != false;
  final showParams = options['showParams'] != false;
  final paramsText = cleanText(options['paramsText'], 40);
  final rawType = _truthy(options['sourceType'])
      ? '${options['sourceType']}'
      : '';
  final fileType = outputFileTypes[rawType.toLowerCase()] ?? '';
  final orientationRaw = options['sourceOrientation'];
  final sourceOrientation = _orientations.contains(orientationRaw)
      ? orientationRaw! as String
      : 'up';
  final orientationTransform = getOrientationTransform(
    sourceOrientation,
    sourceWidth,
    sourceHeight,
  );
  final rotatedOrientation = const [
    'right',
    'left',
    'right-mirrored',
    'left-mirrored',
  ].contains(sourceOrientation);

  var photoWidth = rotatedOrientation ? sourceHeight : sourceWidth;
  var photoHeight = rotatedOrientation ? sourceWidth : sourceHeight;

  final designScale = math.min(sourceWidth, sourceHeight) / cardWidth;
  double scaledSize(num value) =>
      math.max(1, _jsRound(value * designScale)).toDouble();

  var padding = scaledSize(border.padding);
  var qrSize = math.max(28, scaledSize(44)).toDouble();
  var modelFontSize = math.max(14, scaledSize(18)).toDouble();
  var metaFontSize = math.max(11, scaledSize(13)).toDouble();
  var brandLogoWidth = math.max(48, scaledSize(132)).toDouble();
  var brandLogoHeight = math.max(10, scaledSize(25)).toDouble();
  var authorFontSize = math.max(12, scaledSize(15)).toDouble();
  var footerTextH = modelFontSize + metaFontSize + scaledSize(12);
  var lineGap = scaledSize(12);
  var bottom = math
      .max(
        qrSize + padding * 2,
        math.max(scaledSize(96), footerTextH + scaledSize(16)),
      )
      .toDouble();

  final t = now ?? DateTime.now();
  final dateTimeText = formatDateTime(t);

  // 外扩式相纸：画布 = 原图 + 边框带 + 底部页脚带，边框不覆盖照片像素
  var canvasWidth = photoWidth + padding * 2;
  var canvasHeight = photoHeight + padding * 2 + bottom;

  // 超大照片自动等比缩小（保留视觉比例，不报错拒绝）。
  // 关键：必须同时缩小照片与边框/页脚等**所有**几何量，否则夹逼不收敛。
  var outputScale = 1.0;
  final limitScale = math.min(
    math.min(
      maxCanvasDimension / canvasWidth,
      maxCanvasDimension / canvasHeight,
    ),
    math.sqrt(maxCanvasPixels / (canvasWidth * canvasHeight)),
  );
  if (limitScale < 1) {
    outputScale = limitScale * scaleSafety;
    double shrink(num value) =>
        math.max(1, (value * outputScale).floorToDouble()).toDouble();
    photoWidth = shrink(photoWidth);
    photoHeight = shrink(photoHeight);
    padding = shrink(padding);
    bottom = shrink(bottom);
    qrSize = math.max(8, shrink(qrSize)).toDouble();
    modelFontSize = math.max(10, shrink(modelFontSize)).toDouble();
    metaFontSize = math.max(8, shrink(metaFontSize)).toDouble();
    lineGap = shrink(lineGap);
    brandLogoWidth = math.max(16, shrink(brandLogoWidth)).toDouble();
    brandLogoHeight = math.max(4, shrink(brandLogoHeight)).toDouble();
    authorFontSize = math.max(8, shrink(authorFontSize)).toDouble();
    footerTextH = modelFontSize + metaFontSize + shrink(scaledSize(12));
    canvasWidth = photoWidth + padding * 2;
    canvasHeight = photoHeight + padding * 2 + bottom;
  }

  final hasFooterInfo =
      cameraModel.isNotEmpty ||
      (showTime && dateTimeText.isNotEmpty) ||
      (showParams && paramsText.isNotEmpty) ||
      author.isNotEmpty;

  return WatermarkPlan(
    canvasWidth: canvasWidth,
    canvasHeight: canvasHeight,
    photoRatio: photoWidth / photoHeight,
    outputScale: outputScale,
    // 源实现是 `options.sourceType || ''`：假值（undefined/null/'')都归一为空串
    sourceType: _truthy(options['sourceType']) ? options['sourceType'] : '',
    sourceOrientation: sourceOrientation,
    sourcePixelWidth: sourceWidth,
    sourcePixelHeight: sourceHeight,
    orientationTransform: orientationTransform,
    fileType: fileType,
    padding: padding,
    photoX: padding,
    photoY: padding,
    photoWidth: photoWidth,
    photoHeight: photoHeight,
    qrSize: qrSize,
    bottom: bottom,
    author: author,
    cameraModel: cameraModel,
    showTime: showTime,
    showParams: showParams,
    paramsText: paramsText,
    hasFooterInfo: hasFooterInfo,
    modelFontSize: modelFontSize,
    metaFontSize: metaFontSize,
    lineGap: lineGap,
    footerContentH: footerTextH,
    brandLogo: brandLogo,
    brandLogoWidth: brandLogoWidth,
    brandLogoHeight: brandLogoHeight,
    authorFontSize: authorFontSize,
    dateText: formatDate(t),
    dateTimeText: dateTimeText,
    target: buildShareTarget(),
  );
}

// ── 页脚版面 ────────────────────────────────────────────────────────────

/// 一段待绘制文本。
class FooterText {
  const FooterText({
    required this.text,
    required this.x,
    required this.centerY,
    required this.fontSize,
    required this.bold,
    required this.align,
    required this.colorHex,
  });

  final String text;
  final double x;

  /// 文本**垂直中心**（canvas 的 textBaseline='middle' 口径）。
  final double centerY;

  final double fontSize;
  final bool bold;

  /// `'left'` 或 `'right'`。
  final String align;

  final String colorHex;
}

/// 一张待绘制图片（左上角 + 尺寸）。
class FooterImage {
  const FooterImage({
    required this.path,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  final String path;
  final double x;
  final double y;
  final double width;
  final double height;
}

/// 页脚版面（纯几何）。
///
/// 逐行转写自源实现 `import.js` 的 `renderFooter` / `drawFooterLeft` /
/// `drawFooterRightText`。源实现是「边算边画」，这里把**算**的部分单独抽出来，
/// 便于用断言锁住几何（绘制层只负责照着画）。
///
/// ⚠️ 本文件不能像其他模块那样对原始 JS 做差分比对 —— 源实现没有等价的纯函数，
/// 这些数值是从 `renderFooter` 直接转写的。因此这里用**逐项断言**替代差分测试，
/// 并在真机上做视觉复核。
class FooterLayout {
  const FooterLayout({
    required this.footerTop,
    required this.texts,
    required this.logo,
    required this.qrX,
    required this.qrY,
    required this.qrSize,
  });

  final double footerTop;
  final List<FooterText> texts;

  /// 品牌 logo；[brandLogoWidth] 为 0 时可能为 null（无 logo 资源时）。
  final FooterImage? logo;

  final double qrX;
  final double qrY;
  final double qrSize;

  /// 页脚底色（源实现固定白色）。
  static const String backgroundColorHex = '#FFFFFF';
}

/// 计算页脚版面。
///
/// 两种布局（源实现 `renderFooter`）：
/// - 有页脚信息：左栏「机型 / 时间」，右栏「参数 · by 作者」，最右是分享码
/// - 无页脚信息：logo 居中，分享码仍靠右
FooterLayout buildFooterLayout(WatermarkPlan plan) {
  final footerTop = plan.canvasHeight - plan.bottom;
  final texts = <FooterText>[];
  FooterImage? logoImg;
  double qrX;
  double qrY;

  if (plan.hasFooterInfo) {
    final contentTop = footerTop + (plan.bottom - plan.footerContentH) / 2;
    final line1CenterY = contentTop + plan.modelFontSize / 2;
    final line2CenterY =
        contentTop + plan.modelFontSize + plan.lineGap + plan.metaFontSize / 2;

    qrX = plan.canvasWidth - plan.padding - plan.qrSize;
    qrY = footerTop + (plan.bottom - plan.qrSize) / 2;
    final rightX = qrX - math.max(16, plan.padding * 0.6);

    // 左栏
    if (plan.cameraModel.isNotEmpty) {
      texts.add(
        FooterText(
          text: plan.cameraModel,
          x: plan.padding,
          centerY: line1CenterY,
          fontSize: plan.modelFontSize,
          bold: true,
          align: 'left',
          colorHex: '#111111',
        ),
      );
    }
    if (plan.showTime && plan.dateTimeText.isNotEmpty) {
      texts.add(
        FooterText(
          text: plan.dateTimeText,
          x: plan.padding,
          centerY: line2CenterY,
          fontSize: plan.metaFontSize,
          bold: false,
          align: 'left',
          colorHex: '#8A857C',
        ),
      );
    }

    // logo 在右栏文字左侧
    logoImg = FooterImage(
      path: plan.brandLogo,
      x: rightX - plan.brandLogoWidth,
      y: line1CenterY - plan.brandLogoHeight / 2,
      width: plan.brandLogoWidth,
      height: plan.brandLogoHeight,
    );

    // 右栏文字
    final right = <String>[];
    if (plan.showParams && plan.paramsText.isNotEmpty) {
      right.add(plan.paramsText);
    }
    if (plan.author.isNotEmpty) right.add('by ${plan.author}');
    if (right.isNotEmpty) {
      texts.add(
        FooterText(
          text: right.join('  ·  '),
          x: rightX - plan.brandLogoWidth,
          centerY: line2CenterY,
          fontSize: plan.metaFontSize,
          bold: false,
          align: 'right',
          colorHex: '#8A857C',
        ),
      );
    }
  } else {
    final footerCenter = footerTop + plan.bottom / 2;
    logoImg = FooterImage(
      path: plan.brandLogo,
      x: (plan.canvasWidth - plan.brandLogoWidth) / 2,
      y: footerCenter - plan.brandLogoHeight / 2,
      width: plan.brandLogoWidth,
      height: plan.brandLogoHeight,
    );
    qrX = plan.canvasWidth - plan.padding - plan.qrSize;
    qrY = footerCenter - plan.qrSize / 2;
  }

  return FooterLayout(
    footerTop: footerTop,
    texts: texts,
    logo: logoImg,
    qrX: qrX,
    qrY: qrY,
    qrSize: plan.qrSize,
  );
}

// ── 艺术边框（整幅贴图）─────────────────────────────────────────────────

/// 艺术边框款式。
class ArtFrame {
  const ArtFrame({
    required this.key,
    required this.label,
    required this.file,
    required this.dot,
  });

  final String key;
  final String label;
  final String file;
  final String dot;
}

/// 六款艺术边框（源实现 `ART_FRAMES`，顺序即选择器顺序）。
const List<ArtFrame> artFrames = [
  ArtFrame(
    key: 'frame1-yellow',
    label: '黄·涂鸦',
    file: 'art-frame-1-yellow.jpg',
    dot: '#E8C33A',
  ),
  ArtFrame(
    key: 'frame2-stickers',
    label: '贴纸拼贴',
    file: 'art-frame-2-stickers.jpg',
    dot: '#3A3D44',
  ),
  ArtFrame(
    key: 'frame3-chalk',
    label: '黑·粉笔',
    file: 'art-frame-3-black-chalk.jpg',
    dot: '#191410',
  ),
  ArtFrame(
    key: 'frame4-minimal',
    label: '深灰·极简',
    file: 'art-frame-4-dark-minimal.jpg',
    dot: '#1E1F1A',
  ),
  ArtFrame(
    key: 'frame5-sketch',
    label: '白·速写',
    file: 'art-frame-5-white-sketch.jpg',
    dot: '#F4F0E4',
  ),
  ArtFrame(
    key: 'frame6-red',
    label: '红·地图',
    file: 'art-frame-6-red-map.jpg',
    dot: '#CE2022',
  ),
];

/// 素材上的照片窗口矩形（素材像素坐标）。
class ArtFrameWindow {
  const ArtFrameWindow({
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    required this.corner,
  });

  final double x;
  final double y;
  final double w;
  final double h;
  final double corner;

  /// 从 `artFrameLayouts` 的 JSON 形态解析。
  static ArtFrameWindow fromJson(Map<String, Object?> j) => ArtFrameWindow(
    x: (j['x'] as num).toDouble(),
    y: (j['y'] as num).toDouble(),
    w: (j['w'] as num).toDouble(),
    h: (j['h'] as num).toDouble(),
    corner: (j['corner'] as num?)?.toDouble() ?? 0,
  );

  Map<String, Object?> toJson() => {
    'x': x,
    'y': y,
    'w': w,
    'h': h,
    'corner': corner,
  };
}

/// 一款艺术边框的几何。
class ArtFrameLayout {
  const ArtFrameLayout({
    required this.canvasWidth,
    required this.canvasHeight,
    required this.win,
    required this.bg,
  });

  final double canvasWidth;
  final double canvasHeight;
  final ArtFrameWindow win;
  final String bg;

  /// 从 `{canvas:[w,h], win:{...}, bg:'#...'}` 解析。
  static ArtFrameLayout fromJson(Map<String, Object?> j) {
    final canvas = (j['canvas'] as List).cast<num>();
    return ArtFrameLayout(
      canvasWidth: canvas[0].toDouble(),
      canvasHeight: canvas[1].toDouble(),
      win: ArtFrameWindow.fromJson((j['win'] as Map).cast<String, Object?>()),
      bg: '${j['bg'] ?? '#000000'}',
    );
  }
}

/// 艺术边框绘制计划。
class ArtFramePlan {
  const ArtFramePlan(this._f);

  final Map<String, Object?> _f;

  Map<String, Object?> toJson() => _f;

  double get canvasWidth => _f['canvasWidth']! as double;
  double get canvasHeight => _f['canvasHeight']! as double;
  double get outputScale => _f['outputScale']! as double;
  double get photoRatio => _f['photoRatio']! as double;
  double get photoX => _f['photoX']! as double;
  double get photoY => _f['photoY']! as double;
  double get photoWidth => _f['photoWidth']! as double;
  double get photoHeight => _f['photoHeight']! as double;
}

/// 构建艺术边框计划。
///
/// 源实现（决策 11）：整幅素材**非等比**映射到照片窗口，全图一次 drawImage ——
/// 四条带同源同变换，从构造上消除带间拼接痕迹与黑带。
/// 窗口比例随照片夹逼在 0.75~1.33：常规比例不裁切，极端比例轻微裁边（用户拍板）。
ArtFramePlan buildArtFramePlan(Map<String, Object?> options) {
  final frameKey = options['frameKey'];
  final frame = artFrames.where((f) => f.key == frameKey).firstOrNull;
  if (frame == null) {
    throw const FormatException('艺术边框样式无效');
  }

  final sourceWidth = _jsNumber(options['sourceWidth']);
  final sourceHeight = _jsNumber(options['sourceHeight']);
  if (!sourceWidth.isFinite ||
      !sourceHeight.isFinite ||
      sourceWidth <= 0 ||
      sourceHeight <= 0) {
    throw const FormatException('照片尺寸无效');
  }

  final orientationRaw = options['sourceOrientation'];
  final sourceOrientation = _orientations.contains(orientationRaw)
      ? orientationRaw! as String
      : 'up';
  final rotated = const [
    'right',
    'left',
    'right-mirrored',
    'left-mirrored',
  ].contains(sourceOrientation);
  final visibleWidth = rotated ? sourceHeight : sourceWidth;
  final visibleHeight = rotated ? sourceWidth : sourceHeight;

  final layoutRaw = options['frameLayout'];
  if (layoutRaw is! Map) {
    throw const FormatException('艺术边框布局无效');
  }
  final layoutMap = layoutRaw.cast<String, Object?>();
  if (layoutMap['canvas'] is! List || layoutMap['win'] is! Map) {
    throw const FormatException('艺术边框布局无效');
  }
  final layout = ArtFrameLayout.fromJson(layoutMap);

  final artW = layout.canvasWidth;
  final artH = layout.canvasHeight;
  final win = layout.win;
  final windowMode = options['windowMode'] == 'square' ? 'square' : 'adaptive';

  // JS `Number(v) || 0`：NaN / 0 都落到 0，再夹逼到 [-0.5, 0.5]
  double panOf(Object? v) {
    final n = _jsNumber(v);
    final x = (!n.isFinite || n == 0) ? 0.0 : n;
    return math.min(0.5, math.max(-0.5, x));
  }

  final panX = panOf(options['panX']);
  final panY = panOf(options['panY']);

  // 窗口短边 = 照片短边（照片 1:1 完整绘制）；窗口比例 = 照片比例（夹逼 0.75~1.33）
  final shortSide = math.min(win.w, win.h);
  var k = math.min(visibleWidth, visibleHeight) / shortSide;
  final pRatio = visibleWidth / visibleHeight;
  final windowRatio = windowMode == 'square'
      ? 1.0
      : math.min(1.33, math.max(0.75, pRatio));

  double winW;
  double winH;
  if (windowRatio <= 1) {
    winW = shortSide * k;
    winH = winW / windowRatio;
  } else {
    winH = shortSide * k;
    winW = winH * windowRatio;
  }
  var drawW = winW;
  var drawH = winH;

  var scaleX = winW / win.w;
  var scaleY = winH / win.h;
  var canvasWidth = _jsRound(artW * scaleX);
  var canvasHeight = _jsRound(artH * scaleY);

  var outputScale = 1.0;
  final limitScale = math.min(
    math.min(
      maxCanvasDimension / canvasWidth,
      maxCanvasDimension / canvasHeight,
    ),
    math.sqrt(maxCanvasPixels / (canvasWidth * canvasHeight)),
  );
  if (limitScale < 1) {
    outputScale = limitScale * scaleSafety;
    k *= outputScale; // k 统一缩放，天然收敛
    if (windowRatio <= 1) {
      winW = shortSide * k;
      winH = winW / windowRatio;
    } else {
      winH = shortSide * k;
      winW = winH * windowRatio;
    }
    drawW = winW;
    drawH = winH;
    scaleX = winW / win.w;
    scaleY = winH / win.h;
    canvasWidth = _jsRound(artW * scaleX);
    canvasHeight = _jsRound(artH * scaleY);
  }

  final winX = win.x * scaleX;
  final winY = win.y * scaleY;
  // 兼容字段：边带目标尺寸（决策 11 起仅用于校验与断言，绘制不再分带）
  final bandL = win.x * scaleX;
  final bandT = win.y * scaleY;
  final bandB = (artH - win.y - win.h) * scaleY;

  return ArtFramePlan({
    'mode': 'art',
    'canvasWidth': canvasWidth,
    'canvasHeight': canvasHeight,
    'outputScale': outputScale,
    'windowMode': windowMode,
    'panX': panX,
    'panY': panY,
    'photoRatio': windowRatio,
    'fileType': 'jpg',
    'sourceType': _truthy(options['sourceType']) ? options['sourceType'] : '',
    'sourceOrientation': sourceOrientation,
    'sourcePixelWidth': sourceWidth,
    'sourcePixelHeight': sourceHeight,
    'orientationTransform': getOrientationTransform(
      sourceOrientation,
      sourceWidth,
      sourceHeight,
    ),
    'frameKey': frame.key,
    'bg': layout.bg,
    'artScale': k,
    'artW': artW,
    'artH': artH,
    'scaleX': scaleX,
    'scaleY': scaleY,
    'topX': 0,
    'winX': winX,
    'winY': winY,
    'winW': _jsRound(winW),
    'winH': _jsRound(winH),
    'bandL': bandL,
    'bandT': bandT,
    'bandB': bandB,
    'corner': math.max(2, _jsRound(win.corner * math.min(scaleX, scaleY))),
    'cornerX': math.max(2, win.corner * scaleX),
    'cornerY': math.max(2, win.corner * scaleY),
    'photoX': winX,
    'photoY': winY,
    'photoWidth': math.max(1, _jsRound(drawW)),
    'photoHeight': math.max(1, _jsRound(drawH)),
    'visibleWidth': visibleWidth,
    'visibleHeight': visibleHeight,
  });
}
