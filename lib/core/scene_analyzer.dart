/// 本地画面特征统计。
///
/// 逐行移植自小程序 `subpackages/capture/utils/scene-analyzer.js` 的
/// [computeFeatures]（`analyzeImage` 是 wx 环境的解码包装，Flutter 侧改用
/// 自己的解码路径，不在此文件内）。
///
/// 定位（源实现注释）：**纯确定性计算** —— 不联网、不上传、不调用大模型。
///
/// 正确性由 `test/scene_features_golden_test.dart` 对原始 JS 做差分比对保证。
///
/// ⚠️ 移植时踩平的两个 JS ↔ Dart 语义差异（若照抄会静默算错）：
///
/// 1. **取模**：JS `%` 保留被除数符号（`-1.5 % 6 === -1.5`），
///    而 Dart `%` 对正除数恒返回非负（`-1.5 % 6 == 4.5`）。
///    色相公式 `60 * (((g-b)/d) % 6)` 里 g-b 可正可负 → 必须用
///    `double.remainder()`（截断求余，与 JS 一致）。
///
/// 2. **四舍五入**：JS `Math.round` 是「向 +∞ 取半」（`Math.round(-0.5) === -0`），
///    而 Dart `num.round()` 是「远离零取半」（`(-0.5).round() == -1`）。
///    本模块的中间量虽非负，但仍统一用 [_jsRound] 以免日后改动踩雷。
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// 降采样边长上限，统计用足够、内存可控。
const int analyzeSize = 256;

/// 暗部阈值。
const int yDark = 40;

/// 亮部阈值。
const int yBright = 220;

/// 低于此饱和度视作无彩色。
const double satNeutral = 0.12;

/// 色相占比。
class HueShare {
  const HueShare({
    required this.warm,
    required this.green,
    required this.blue,
    required this.neutral,
  });

  /// 红/橙/黄。
  final double warm;

  /// 黄绿~青。
  final double green;

  /// 青~蓝~紫。
  final double blue;

  /// 无彩色。
  final double neutral;

  Map<String, Object?> toJson() => {
    'warm': warm,
    'green': green,
    'blue': blue,
    'neutral': neutral,
  };

  @override
  String toString() =>
      'HueShare(warm: $warm, green: $green, blue: $blue, neutral: $neutral)';
}

/// 画面特征。
class SceneFeatures {
  const SceneFeatures({
    required this.brightnessMean,
    required this.darkRatio,
    required this.brightRatio,
    required this.contrastStd,
    required this.warmRatio,
    required this.satMean,
    required this.hueShare,
    required this.skinRatio,
    required this.sampleCount,
  });

  final double brightnessMean;
  final double darkRatio;
  final double brightRatio;
  final double contrastStd;

  /// `mean(R)/mean(B)`。全黑/纯中性灰 → 1；纯红黄（sumB=0）→ 2.5 上界。
  final double warmRatio;

  final double satMean;
  final HueShare hueShare;
  final double skinRatio;

  /// 参与统计的像素数（alpha < 16 的透明像素不计）。
  final int sampleCount;

  Map<String, Object?> toJson() => {
    'brightnessMean': brightnessMean,
    'darkRatio': darkRatio,
    'brightRatio': brightRatio,
    'contrastStd': contrastStd,
    'warmRatio': warmRatio,
    'satMean': satMean,
    'hueShare': hueShare.toJson(),
    'skinRatio': skinRatio,
    'sampleCount': sampleCount,
  };

  @override
  String toString() => 'SceneFeatures(${toJson()})';
}

/// 统计一张 RGBA 像素缓冲的特征。
///
/// [data] 为 RGBA 顺序、每像素 4 字节；[width] × [height] 必须与长度自洽。
SceneFeatures computeFeatures(Uint8List data, int width, int height) {
  var n = 0;
  var sumR = 0;
  // 注意：源实现也累计了 sumG 但从未使用（warmRatio 只用 sumR/sumB）。
  // 这里不再保留该变量，避免"看起来在用"的误导。行为完全一致。
  var sumB = 0;
  var sumY = 0.0;
  var sumY2 = 0.0;
  var dark = 0;
  var bright = 0;
  var sumS = 0.0;
  var hueWarm = 0;
  var hueGreen = 0;
  var hueBlue = 0;
  var neutral = 0;
  var skin = 0;

  for (var i = 0; i + 3 < data.length; i += 4) {
    final a = data[i + 3];
    if (a < 16) continue; // 透明像素不计
    final r = data[i];
    final g = data[i + 1];
    final b = data[i + 2];
    n++;
    sumR += r;
    sumB += b;

    final y = 0.299 * r + 0.587 * g + 0.114 * b;
    sumY += y;
    sumY2 += y * y;
    if (y < yDark) dark++;
    if (y > yBright) bright++;

    // HSV（0-255 域计算，避免浮点比较歧义）
    final max = r > g ? (r > b ? r : b) : (g > b ? g : b);
    final min = r < g ? (r < b ? r : b) : (g < b ? g : b);
    final d = max - min;
    final s = max == 0 ? 0.0 : d / max;
    sumS += s;

    if (s < satNeutral || d == 0) {
      neutral++;
    } else {
      double h;
      if (max == r) {
        // ⚠️ 必须用 remainder（截断求余）：Dart 的 `%` 对正除数恒非负，
        //    会把 g<b 的情况算成完全不同的色相。
        h = 60 * ((g - b) / d).remainder(6);
      } else if (max == g) {
        h = 60 * (((b - r) / d) + 2);
      } else {
        h = 60 * (((r - g) / d) + 4);
      }
      if (h < 0) h += 360;
      if (h < 70 || h >= 330) {
        hueWarm++; // 红/橙/黄
      } else if (h < 170) {
        hueGreen++; // 黄绿~青
      } else {
        hueBlue++; // 青~蓝~紫
      }
    }

    // 经典 RGB 肤色启发式（y 范围排除极暗剪影与高光）
    if (r > 95 &&
        g > 40 &&
        b > 20 &&
        r > g &&
        r > b &&
        (r - g).abs() > 15 &&
        y > 40 &&
        y < 250) {
      skin++;
    }
  }

  if (n == 0) {
    return const SceneFeatures(
      brightnessMean: 0,
      darkRatio: 1,
      brightRatio: 0,
      contrastStd: 0,
      warmRatio: 1,
      satMean: 0,
      hueShare: HueShare(warm: 0, green: 0, blue: 0, neutral: 1),
      skinRatio: 0,
      sampleCount: 0,
    );
  }

  final meanY = sumY / n;
  final variance = (sumY2 / n - meanY * meanY).clamp(0, double.infinity);
  // warmRatio：mean(R)/mean(B)。全黑/纯中性灰 sumR=sumB=0 → 中性 1；
  // 纯红黄图 sumB=0 但 sumR>0 → 按极暖取上界 2.5
  final double warmRatio;
  if (sumR == 0 && sumB == 0) {
    warmRatio = 1;
  } else if (sumB == 0) {
    warmRatio = 2.5;
  } else {
    warmRatio = sumR / sumB;
  }

  return SceneFeatures(
    brightnessMean: _round2(meanY),
    darkRatio: _round3(dark / n),
    brightRatio: _round3(bright / n),
    // 用平台 sqrt：与 JS Math.sqrt 同为 IEEE 正确舍入，不会差最后一位。
    // 手写牛顿迭代反而可能引入精度偏差。
    contrastStd: _round2(math.sqrt(variance)),
    warmRatio: _round3(warmRatio),
    satMean: _round3(sumS / n),
    hueShare: HueShare(
      warm: _round3(hueWarm / n),
      green: _round3(hueGreen / n),
      blue: _round3(hueBlue / n),
      neutral: _round3(neutral / n),
    ),
    skinRatio: _round3(skin / n),
    sampleCount: n,
  );
}

/// JS `Math.round`：向 +∞ 取半。Dart 的 `round()` 是远离零取半，二者不同。
double _jsRound(double v) => (v + 0.5).floorToDouble();

double _round2(double v) => _jsRound(v * 100) / 100;
double _round3(double v) => _jsRound(v * 1000) / 1000;
