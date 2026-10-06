/// `buildSocialFramePlan` 对原始 JS 的**差分测试**。
///
/// 黄金文件由 `tool/gen_socialframe_golden.js` 直接 require 源仓库的
/// `watermark.js` 并喂入真实 `socialFrameLayouts.js`（37 款）生成，
/// 覆盖三种 layoutMode 与全部特殊字段（overlayFrame / occluderPolygon /
/// textLayer / windowPolygon）。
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
    File('test/golden/socialframe_plan.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final cases = golden['cases'] as List<dynamic>;
  final layouts = golden['layouts'] as Map<String, dynamic>;

  group('常量与款式表', () {
    test('MAX_CANVAS_* 与源实现一致', () {
      final c = golden['constants'] as Map<String, dynamic>;
      expect(maxCanvasDimension, c['MAX_CANVAS_DIMENSION']);
      expect(maxCanvasPixels, c['MAX_CANVAS_PIXELS']);
    });

    test('款式表的 key/label/file/dot 与源实现逐项一致', () {
      final frames = golden['frames'] as List<dynamic>;
      expect(socialFrames.length, frames.length);
      for (var i = 0; i < frames.length; i++) {
        final g = frames[i] as Map<String, dynamic>;
        expect(socialFrames[i].key, g['key'], reason: '第 $i 项 key');
        expect(socialFrames[i].label, g['label'], reason: '第 $i 项 label');
        expect(socialFrames[i].file, g['file'], reason: '第 $i 项 file');
        expect(socialFrames[i].dot, g['dot'], reason: '第 $i 项 dot');
      }
    });

    test('★ 拍立得新款必须排在区段最前（源实现 2026-09-30 拍板）', () {
      final keys = socialFrames.map((f) => f.key).toList();
      final idx = keys.indexOf('pol28-square-white');
      expect(idx, greaterThan(0));
      // 其后应全是拍立得款，且 pol1/pol2 紧随其后
      expect(keys[idx + 1], 'pol1-foil');
      expect(keys[idx + 2], 'pol2-classic');
    });

    test('★★ 生成的 Dart 布局常量必须与源布局逐字段一致', () {
      expect(gen.socialFrameLayouts.length, layouts.length);
      for (final e in layouts.entries) {
        expect(
          sig(gen.socialFrameLayouts[e.key]),
          sig(e.value),
          reason: '布局 ${e.key} 与源仓库不一致',
        );
      }
    });

    test('布局表逐款可解析', () {
      for (final e in layouts.entries) {
        final g = (e.value as Map).cast<String, Object?>();
        expect(g['canvas'], isA<List>(), reason: '${e.key} 缺 canvas');
        expect(g['win'], isA<Map>(), reason: '${e.key} 缺 win');
      }
    });

    test('缺失布局的款被如实记录（无布局即不可用）', () {
      expect(
        golden['missingLayout'],
        isEmpty,
        reason: '当前 27 款都有布局；若有缺失应在此显式暴露',
      );
      expect((golden['usableKeys'] as List).length, socialFrames.length);
    });
  });

  group('buildSocialFramePlan（差分）', () {
    for (final c in cases) {
      test(c['name'] as String, () {
        final o = (c['options'] as Map).cast<String, Object?>();
        if (c['threw'] == true) {
          expect(
            () => buildSocialFramePlan(o),
            throwsA(isA<FormatException>()),
            reason: '源实现抛错：${c['error']}',
          );
        } else {
          final plan = buildSocialFramePlan(o);
          expect(
            sig(plan.toJson()),
            sig(c['result']),
            reason: '[${c['name']}] 计划与原始 JS 不一致',
          );
        }
      });
    }
  });

  group('★ 画布上限（三种模式都要守住）', () {
    test('三种 layoutMode 的巨图都被缩到 12MP 以内且不越单边', () {
      final byMode = <String, String>{};
      for (final e in layouts.entries) {
        final g = (e.value as Map).cast<String, Object?>();
        final mode = '${g['layoutMode'] ?? 'bands'}';
        byMode.putIfAbsent(mode, () => e.key);
      }
      expect(byMode.keys.toSet(), {'bands', 'fixed', 'float'});

      for (final e in byMode.entries) {
        final key = e.value;
        if (!socialFrames.any((f) => f.key == key)) continue; // 布局有但款式表没有
        final p = buildSocialFramePlan({
          'frameKey': key,
          'frameLayout': layouts[key],
          'sourceWidth': 8000,
          'sourceHeight': 8000,
        });
        expect(
          p.canvasWidth * p.canvasHeight,
          lessThanOrEqualTo(maxCanvasPixels.toDouble()),
          reason: '${e.key}（${e.key}）面积越线在 iOS 上是**静默失效**',
        );
        expect(p.canvasWidth, lessThanOrEqualTo(maxCanvasDimension.toDouble()));
        expect(
          p.canvasHeight,
          lessThanOrEqualTo(maxCanvasDimension.toDouble()),
        );
      }
    });
  });

  group('三种模式的几何特征', () {
    Map<String, Object?> layoutOf(String key) =>
        (layouts[key] as Map).cast<String, Object?>();

    test('★ 悬浮款画布恒为 3:4，与照片比例无关', () {
      for (final wh in [
        [4000.0, 3000.0],
        [1000.0, 8000.0],
        [8000.0, 1000.0],
      ]) {
        final p = buildSocialFramePlan({
          'frameKey': 'pol28-square-white',
          'frameLayout': layoutOf('pol28-square-white'),
          'sourceWidth': wh[0],
          'sourceHeight': wh[1],
        });
        expect(
          p.canvasHeight / p.canvasWidth,
          closeTo(4 / 3, 0.002),
          reason: '悬浮款构图必须完全一致',
        );
      }
    });

    test('★ 有文字层的款必须返回 frameBaseFile 与 textLayer', () {
      final p = buildSocialFramePlan({
        'frameKey': 'pol20-write-dingge',
        'frameLayout': layoutOf('pol20-write-dingge'),
        'sourceWidth': 4000,
        'sourceHeight': 3000,
      });
      final j = p.toJson();
      expect(j['frameBaseFile'], isNotNull);
      expect(j['textLayer'], isA<Map>());
      final tl = (j['textLayer'] as Map);
      expect(tl['w'], greaterThan(0));
      expect(tl['h'], greaterThan(0));
    });

    test('★ 有 overlayFrame 的款必须返回窗口挖孔与照片外扩裁切', () {
      final p = buildSocialFramePlan({
        'frameKey': 'pol10-slide-frame',
        'frameLayout': layoutOf('pol10-slide-frame'),
        'sourceWidth': 4000,
        'sourceHeight': 3000,
      });
      final j = p.toJson();
      expect(j['overlayFrame'], isTrue);
      expect(j['photoClipWidth'], greaterThan(j['overlayHoleWidth'] as num));
      expect(j['photoClipX'], lessThanOrEqualTo(j['overlayHoleX'] as num));
    });

    test('★ 有 occluderPolygon 的款返回缩放后的遮挡轮廓', () {
      final p = buildSocialFramePlan({
        'frameKey': 'pol19-wide-tape',
        'frameLayout': layoutOf('pol19-wide-tape'),
        'sourceWidth': 4000,
        'sourceHeight': 3000,
      });
      final j = p.toJson();
      expect(j['occluderPolygon'], isA<List>());
      expect((j['occluderPolygon'] as List), isNotEmpty);
    });

    test('★ pan 只在可拖动的款上生效', () {
      final p = buildSocialFramePlan({
        'frameKey': 'pol28-square-white',
        'frameLayout': layoutOf('pol28-square-white'),
        'sourceWidth': 4000,
        'sourceHeight': 3000,
        'panX': 0.3,
        'panY': -0.3,
      });
      final j = p.toJson();
      if (j['panEnabled'] == true) {
        expect(j['panX'], 0.3);
        expect(j['panY'], -0.3);
      } else {
        expect(j['panX'], 0);
        expect(j['panY'], 0);
      }
    });
  });
}
