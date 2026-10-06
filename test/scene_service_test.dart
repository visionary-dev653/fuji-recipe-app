/// `scene_service.dart` 测试：画面特征 → 配方匹配的完整链路。
///
/// 解码层（`dart:ui`）依赖真实图片，放在下面的分组里用**合成 PNG** 覆盖；
/// 纯统计 + 匹配部分用合成 RGBA 直接跑，便于精确构造分支。
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/recipe_repository.dart';
import 'package:film_recipe_advisor/core/scene_analyzer.dart';
import 'package:film_recipe_advisor/core/scene_service.dart';

Uint8List solid(int w, int h, int r, int g, int b) {
  final out = Uint8List(w * h * 4);
  for (var i = 0; i < out.length; i += 4) {
    out[i] = r;
    out[i + 1] = g;
    out[i + 2] = b;
    out[i + 3] = 255;
  }
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RecipeRepository repo;

  setUpAll(() async {
    repo = await RecipeRepository.load();
  });

  group('analyzeRgba：特征 → 匹配', () {
    test('暖黄画面能匹配出配方，且结果来自真实库', () {
      final r = analyzeRgba(solid(32, 32, 230, 200, 120), 32, 32, repo.recipes);
      expect(r.features.sampleCount, 32 * 32);
      expect(r.features.warmRatio, greaterThan(1.0), reason: '偏暖');
      expect(r.matches, isNotEmpty);

      final ids = repo.recipes.map((x) => x.id).toSet();
      for (final m in r.matches) {
        expect(ids, contains(m.id), reason: '推荐必须来自真实库');
      }
    });

    test('★ 匹配池只含传入的库 —— 不掺入外部数据', () {
      final tiny = repo.recipes.take(3).toList();
      final r = analyzeRgba(solid(16, 16, 120, 120, 120), 16, 16, tiny);
      final allowed = tiny.map((x) => x.id).toSet();
      for (final m in r.matches) {
        expect(allowed, contains(m.id));
      }
    });

    test('全透明画面不崩，且走兜底（无有效像素 = 无信号）', () {
      final px = Uint8List(16 * 16 * 4); // 全 0：alpha=0，全部不计
      final r = analyzeRgba(px, 16, 16, repo.recipes);
      expect(r.features.sampleCount, 0);
      expect(r.features.darkRatio, 1);
      // 无信号 → 兜底推荐，不应抛错
      expect(r.matches, isNotEmpty);
    });

    test('★ 非常小的图（1x1）也能跑通', () {
      final r = analyzeRgba(solid(1, 1, 30, 30, 30), 1, 1, repo.recipes);
      expect(r.features.sampleCount, 1);
      expect(r.matches, isNotEmpty);
    });

    test('特征对象与 computeFeatures 直接结果一致（服务层未做二次加工）', () {
      final px = solid(8, 8, 200, 180, 100);
      final direct = computeFeatures(px, 8, 8);
      final viaService = analyzeRgba(px, 8, 8, repo.recipes).features;
      expect(viaService.toJson(), direct.toJson());
    });
  });

  group('解码层（dart:ui）', () {
    test('★ 合成的 PNG 能被解码为 RGBA，且尺寸被限制在 analyzeSize 内', () async {
      // 直接构造一张 4x3 的纯色 PNG（最小合法 PNG 由解码器校验）
      final png = await _solidPng(4, 3, 255, 0, 0);
      final d = await decodeToRgba(png);
      expect(d.width, 4);
      expect(d.height, 3);
      expect(d.rgba.length, 4 * 3 * 4);
      // 首像素应是红色
      expect(d.rgba[0], greaterThan(200));
      expect(d.rgba[1], lessThan(60));
      expect(d.rgba[2], lessThan(60));
      expect(d.rgba[3], 255);
    });

    test('★ 完整链路：PNG → 分析 → 推荐（用真实库）', () async {
      final png = await _solidPng(24, 24, 235, 205, 125);
      final r = await analyzeImageBytes(png, repo.recipes);
      expect(r.features.sampleCount, 24 * 24);
      expect(r.features.warmRatio, greaterThan(1.0));
      expect(r.matches, isNotEmpty);
    });
  });
}

/// 生成一张纯色 PNG。用 `dart:ui` 画好再编码，避免手工拼 PNG 字节。
Future<Uint8List> _solidPng(int w, int h, int r, int g, int b) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    Paint()..color = Color.fromARGB(255, r, g, b),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}
