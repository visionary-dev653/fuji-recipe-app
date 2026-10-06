/// 取景分析服务：画面特征统计 + 配方匹配。
///
/// 对应小程序 `subpackages/capture/services/recipe.js` 的 `analyzeScene`：
/// ```
/// analyzeScene = analyzeImage（解码 + 降采样 + computeFeatures） + matchRecipes
/// ```
///
/// 源实现的匹配池 = 静态库（recipes-lite 358 条）+ 云端收录池
/// （`curated-pool` 拉取，失败退空池）。Flutter 侧没有该云函数，
/// 因此走的就是源实现里的**降级路径**：只用静态库。
///
/// 全程本地确定性计算 —— 不联网、不上传、不调用大模型
/// （源实现的产品边界，见 docs/02「三之二」）。
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'models.dart';
import 'recipe_matcher.dart';
import 'scene_analyzer.dart';

/// 一次取景分析的结果。
class SceneAnalysis {
  const SceneAnalysis({
    required this.features,
    required this.matches,
    required this.fallback,
  });

  final SceneFeatures features;

  /// 匹配到的配方（按得分降序）。
  final List<RecipeMatch> matches;

  /// 是否走了兜底路径（无规则命中，给的是通用推荐）。
  final bool fallback;
}

/// 解码任意常见图片格式为 RGBA 字节。
///
/// 用 Flutter 内置的 `dart:ui` 解码 —— 不需要额外插件，
/// 且与源实现一样把长边降采样到 [analyzeSize] 以内（统计够用、内存可控）。
///
/// ⚠️ 与源实现的差异：源实现用 `wx.createOffscreenCanvas` + `drawImage`
/// 缩放（双线性），这里用 `instantiateImageCodec` 的 `targetWidth/targetHeight`
/// 让解码器直接按目标尺寸解 —— 两者的重采样算法不保证逐像素相同。
/// 因此**统计结果的少量差异是预期的**，差分测试只覆盖 [computeFeatures]
/// 这一层（纯函数），解码层不做逐像素比对。
Future<({Uint8List rgba, int width, int height})> decodeToRgba(
  Uint8List bytes,
) async {
  // 先取原始尺寸，再按长边上限等比缩放到目标尺寸解码
  final probe = await ui.instantiateImageCodec(bytes);
  final frame = await probe.getNextFrame();
  final srcW = frame.image.width;
  final srcH = frame.image.height;
  frame.image.dispose();
  probe.dispose();

  final scale = srcW > analyzeSize || srcH > analyzeSize
      ? (analyzeSize / (srcW > srcH ? srcW : srcH)).clamp(0.0, 1.0)
      : 1.0;
  final w = (srcW * scale).round().clamp(1, 1 << 20);
  final h = (srcH * scale).round().clamp(1, 1 << 20);

  final codec = await ui.instantiateImageCodec(
    bytes,
    targetWidth: w,
    targetHeight: h,
  );
  final f = await codec.getNextFrame();
  final image = f.image;
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final result = (
    rgba: data == null ? Uint8List(0) : data.buffer.asUint8List(),
    width: image.width,
    height: image.height,
  );
  image.dispose();
  codec.dispose();
  return result;
}

/// 对已解码的 RGBA 像素做分析（纯逻辑，便于离线测试）。
SceneAnalysis analyzeRgba(
  Uint8List rgba,
  int width,
  int height,
  List<RecipeLite> pool,
) {
  final features = computeFeatures(rgba, width, height);
  final r = matchRecipes(features, pool);
  return SceneAnalysis(
    features: features,
    matches: r.matches,
    fallback: r.fallback,
  );
}

/// 解码图片并分析。
Future<SceneAnalysis> analyzeImageBytes(
  Uint8List bytes,
  List<RecipeLite> pool,
) async {
  final d = await decodeToRgba(bytes);
  return analyzeRgba(d.rgba, d.width, d.height, pool);
}
