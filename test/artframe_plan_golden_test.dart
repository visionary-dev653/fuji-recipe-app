/// `buildArtFramePlan` 对原始 JS 的**差分测试**。
///
/// 黄金文件由 `tool/gen_artframe_golden.js` 直接 require 源仓库的
/// `watermark.js` 并喂入真实 `artFrameLayouts.js` 生成。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/frame_layouts.g.dart' as gen;
import 'package:film_recipe_advisor/core/watermark.dart';

Object? canon(Object? v) {
  if (v is Map) {
    final keys = v.keys.map((k) => '$k').toList()..sort();
    return {for (final k in keys) k: canon(v[k])};
  }
  if (v is List) return v.map(canon).toList();
  if (v is num) {
    if (v is double && v == v.roundToDouble() && v.isFinite) return v.toInt();
    return v;
  }
  return v;
}

String sig(Object? v) => jsonEncode(canon(v));

void main() {
  final golden = jsonDecode(
    File('test/golden/artframe_plan.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final cases = golden['cases'] as List<dynamic>;
  final layoutsRaw = golden['layouts'] as Map<String, dynamic>;

  Map<String, Object?> opt(dynamic raw) {
    final o = (raw as Map).cast<String, Object?>();
    // frameLayout 在 JSON 里是普通对象，Dart 侧直接用
    return o;
  }

  group('常量与款式表', () {
    test('MAX_CANVAS_* 与源实现一致', () {
      final c = golden['constants'] as Map<String, dynamic>;
      expect(maxCanvasDimension, c['MAX_CANVAS_DIMENSION']);
      expect(maxCanvasPixels, c['MAX_CANVAS_PIXELS']);
    });

    test('六款艺术边框的 key/label/file/dot 与源实现一致', () {
      final frames = golden['frames'] as List<dynamic>;
      expect(artFrames.length, frames.length);
      for (var i = 0; i < frames.length; i++) {
        final g = frames[i] as Map<String, dynamic>;
        expect(artFrames[i].key, g['key']);
        expect(artFrames[i].label, g['label']);
        expect(artFrames[i].file, g['file']);
        expect(artFrames[i].dot, g['dot']);
      }
    });

    test('★★ 生成的 Dart 布局常量必须与源布局逐字段一致', () {
      // frame_layouts.g.dart 由 tool/gen_frame_layouts.js 从源仓库生成；
      // 这条断言把它与「直接来自源 JS」的黄金布局表锁在一起 ——
      // 生成器写错、或有人手改生成文件，都会当场暴露。
      expect(gen.artFrameLayouts.length, layoutsRaw.length);
      for (final e in layoutsRaw.entries) {
        expect(
          sig(gen.artFrameLayouts[e.key]),
          sig(e.value),
          reason: '布局 ${e.key} 与源仓库不一致',
        );
      }
    });

    test('布局表逐款可解析且几何一致', () {
      for (final e in layoutsRaw.entries) {
        final g = (e.value as Map).cast<String, Object?>();
        final layout = ArtFrameLayout.fromJson(g);
        final canvas = (g['canvas'] as List).cast<num>();
        expect(layout.canvasWidth, canvas[0]);
        expect(layout.canvasHeight, canvas[1]);
        final win = (g['win'] as Map).cast<String, Object?>();
        expect(layout.win.x, win['x']);
        expect(layout.win.y, win['y']);
        expect(layout.win.w, win['w']);
        expect(layout.win.h, win['h']);
        expect(layout.bg, g['bg']);
      }
    });
  });

  group('buildArtFramePlan（差分）', () {
    for (final c in cases) {
      test(c['name'] as String, () {
        final o = opt(c['options']);
        if (c['threw'] == true) {
          expect(
            () => buildArtFramePlan(o),
            throwsA(isA<FormatException>()),
            reason: '源实现抛错：${c['error']}',
          );
        } else {
          final plan = buildArtFramePlan(o);
          expect(
            sig(plan.toJson()),
            sig(c['result']),
            reason: '[${c['name']}] 计划与原始 JS 不一致',
          );
        }
      });
    }
  });

  group('★ 画布上限（源实现里最贵的静默事故）', () {
    test('超大照片被缩到 12MP 以内，且单边不越线', () {
      for (final wh in [
        [20000.0, 3000.0],
        [8000.0, 8000.0],
        [12000.0, 9000.0],
      ]) {
        final p = buildArtFramePlan({
          'frameKey': artFrames.first.key,
          'frameLayout': layoutsRaw[artFrames.first.key],
          'sourceWidth': wh[0],
          'sourceHeight': wh[1],
        });
        expect(
          p.canvasWidth * p.canvasHeight,
          lessThanOrEqualTo(maxCanvasPixels.toDouble()),
          reason: '面积越线在 iOS 上是**静默失效**',
        );
        expect(p.canvasWidth, lessThanOrEqualTo(maxCanvasDimension.toDouble()));
        expect(
          p.canvasHeight,
          lessThanOrEqualTo(maxCanvasDimension.toDouble()),
        );
      }
    });
  });

  group('窗口比例夹逼', () {
    test('★ 极端比例被夹到 0.75 ~ 1.33', () {
      final wide = buildArtFramePlan({
        'frameKey': artFrames.first.key,
        'frameLayout': layoutsRaw[artFrames.first.key],
        'sourceWidth': 6000,
        'sourceHeight': 2000,
      });
      expect(wide.photoRatio, 1.33);

      final tall = buildArtFramePlan({
        'frameKey': artFrames.first.key,
        'frameLayout': layoutsRaw[artFrames.first.key],
        'sourceWidth': 2000,
        'sourceHeight': 6000,
      });
      expect(tall.photoRatio, 0.75);
    });

    test('★ windowMode=square 时比例恒为 1', () {
      final p = buildArtFramePlan({
        'frameKey': artFrames.first.key,
        'frameLayout': layoutsRaw[artFrames.first.key],
        'sourceWidth': 6000,
        'sourceHeight': 2000,
        'windowMode': 'square',
      });
      expect(p.photoRatio, 1.0);
    });

    test('panX/panY 夹逼到 [-0.5, 0.5]', () {
      final p = buildArtFramePlan({
        'frameKey': artFrames.first.key,
        'frameLayout': layoutsRaw[artFrames.first.key],
        'sourceWidth': 4000,
        'sourceHeight': 3000,
        'panX': -9,
        'panY': 9,
      });
      final j = p.toJson();
      expect(j['panX'], -0.5);
      expect(j['panY'], 0.5);
    });
  });
}
