/// 品牌商标素材的**质量守卫测试**。
///
/// 背景：源素材（来自小程序仓库）的 alpha 形状是干净的，但 RGB 填充是一团
/// 模糊灰晕（不透明区 40% 是中间灰），合成到白纸上就是"糊成一团"，
/// 且**放大到实际绘制尺寸后任何降采样都救不了**（问题在素材里）。
/// 已用 `tool/make_crisp_logo.py` 按 alpha 形状填成纯色修复。
///
/// 本测试守住两件事：
/// 1. **素材不得再退回带灰晕的版本**（中间灰占比必须很低）
/// 2. **字形（alpha）必须与存档原图逐像素一致** —— 修复只改填充、不改标
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

const String shippedLogo = 'assets/brand/fujifilm-logo.png';
const String archivedOriginal = 'tool/brand-source/fujifilm-logo-original.png';

Future<({int w, int h, Uint8List rgba})> decode(String path) async {
  final bytes = File(path).readAsBytesSync();
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final img = frame.image;
  final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
  final r = (w: img.width, h: img.height, rgba: data!.buffer.asUint8List());
  img.dispose();
  codec.dispose();
  return r;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('★ 商标素材必须是"填充纯色"的清晰版，不得带灰晕', () async {
    final img = await decode(shippedLogo);
    expect(img.w, greaterThan(200), reason: '素材应有足够分辨率');

    var opaque = 0;
    var midGray = 0;
    for (var i = 0; i < img.rgba.length; i += 4) {
      final a = img.rgba[i + 3];
      if (a <= 200) continue; // 只看不透明区
      opaque++;
      final r = img.rgba[i];
      final g = img.rgba[i + 1];
      final b = img.rgba[i + 2];
      final maxc = r > g ? (r > b ? r : b) : (g > b ? g : b);
      final minc = r < g ? (r < b ? r : b) : (g < b ? g : b);
      // 灰色（三通道接近）且落在"中间灰"区间 → 计为软边像素
      final isGray = (maxc - minc) < 24;
      if (isGray && minc > 80 && maxc < 200) midGray++;
    }

    expect(opaque, greaterThan(1000));
    final ratio = midGray / opaque;
    expect(
      ratio,
      lessThan(0.10),
      reason:
          '不透明区中间灰占比 ${(ratio * 100).toStringAsFixed(1)}% —— '
          '素材疑似退回带灰晕的版本（清晰版实测 ~1.7%）',
    );
  });

  test('★ alpha 形状必须与存档原图逐像素一致（只改填充、不改标）', () async {
    final shipped = await decode(shippedLogo);
    final original = await decode(archivedOriginal);

    expect(shipped.w, original.w, reason: '尺寸不得改动');
    expect(shipped.h, original.h);

    var diff = 0;
    for (var i = 3; i < shipped.rgba.length; i += 4) {
      if (shipped.rgba[i] != original.rgba[i]) diff++;
    }
    expect(diff, 0, reason: 'alpha 有 $diff 个像素与原图不同 —— 修复不允许改动字形');
  });

  test('★ 红色元素必须保留（不能一并抹成黑）', () async {
    final img = await decode(shippedLogo);
    var red = 0;
    for (var i = 0; i < img.rgba.length; i += 4) {
      if (img.rgba[i + 3] <= 200) continue;
      final r = img.rgba[i];
      final g = img.rgba[i + 1];
      final b = img.rgba[i + 2];
      if (r > g + 40 && r > b + 40) red++;
    }
    expect(red, greaterThan(500), reason: '原素材含约 4000px 红色元素（"J" 上部），修复必须保留');
  });

  test('素材可被 plan 引用的路径解析到实际文件', () async {
    // plan 里的 brandLogo 是小程序包内路径，Flutter 侧映射到本工程 assets；
    // 这里只确认实际素材存在且可解码。
    expect(File(shippedLogo).existsSync(), isTrue);
    expect(
      File(archivedOriginal).existsSync(),
      isTrue,
      reason: '存档原图用于审计与形状比对，不能删',
    );
  });
}
