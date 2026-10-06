/// `watermark.dart` 对原始 JS 的**差分测试**。
///
/// 黄金文件由 `tool/gen_watermark_golden.js` 直接 require 源仓库的
/// `utils/watermark.js` 生成（脚本内把全局 Date 冻结到固定时刻，
/// Dart 侧用同一个 `now` 传入，保证日期文案可复现）。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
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
    File('test/golden/watermark_plan.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final cases = golden['cases'] as List<dynamic>;
  final fd = golden['fixedDate'] as Map<String, dynamic>;
  final now = DateTime(
    fd['y'] as int,
    fd['m'] as int,
    fd['d'] as int,
    fd['hh'] as int,
    fd['mm'] as int,
    fd['ss'] as int,
  );

  Map<String, Object?> opts(dynamic raw) =>
      (raw as Map).cast<String, Object?>();

  group('常量与源实现一致', () {
    test('阈值/档位/类型表', () {
      final c = golden['constants'] as Map<String, dynamic>;
      expect(cardWidth, c['CARD_WIDTH']);
      expect(maxCanvasDimension, c['MAX_CANVAS_DIMENSION']);
      expect(maxCanvasPixels, c['MAX_CANVAS_PIXELS']);
      expect(targetPage, c['TARGET_PAGE']);
      expect(
        outputFileTypes,
        (c['OUTPUT_FILE_TYPES'] as Map).cast<String, Object?>(),
      );

      final bw = (c['BORDER_WIDTHS'] as Map).cast<String, dynamic>();
      expect(borderWidths.length, bw.length);
      for (final k in bw.keys) {
        final src = bw[k] as Map;
        expect(borderWidths[k]!.label, src['label'], reason: '$k label');
        expect(borderWidths[k]!.padding, src['padding'], reason: '$k padding');
      }
    });
  });

  group('buildWatermarkPlan（差分）', () {
    for (final c in cases) {
      test(c['name'] as String, () {
        final o = opts(c['options']);
        if (c['threw'] == true) {
          expect(
            () => buildWatermarkPlan(o, now: now),
            throwsA(isA<FormatException>()),
            reason: '源实现抛错：${c['error']}',
          );
        } else {
          final plan = buildWatermarkPlan(o, now: now);
          expect(
            sig(plan.toJson()),
            sig(c['result']),
            reason: '[${c['name']}] 计划与原始 JS 不一致',
          );
        }
      });
    }
  });

  group('方向变换（差分）', () {
    final list = golden['orientationTransforms'] as List<dynamic>;
    for (final c in list) {
      test('${c['o']}', () {
        expect(
          sig(getOrientationTransform(c['o'] as String, 400, 300)),
          sig(c['t']),
        );
      });
    }
  });

  group('分享码', () {
    test('buildShareTarget', () {
      final t = buildShareTarget();
      expect(
        sig({'page': t.page, 'scene': t.scene}),
        sig(golden['shareTarget']),
      );
    });

    for (final c in golden['decodedScenes'] as List<dynamic>) {
      test('decodeScene(${c['scene']})', () {
        final out = c['out'] as Map;
        if (out['ok'] == true) {
          expect(decodeScene(c['scene']), out['value']);
        } else {
          expect(
            () => decodeScene(c['scene']),
            throwsA(isA<FormatException>()),
          );
        }
      });
    }

    for (final c in golden['decodeSceneErrors'] as List<dynamic>) {
      test('decodeScene 无效输入(${c['scene']})', () {
        final out = c['out'] as Map;
        if (out['ok'] == true) {
          expect(decodeScene(c['scene']), out['value']);
        } else {
          expect(
            () => decodeScene(c['scene']),
            throwsA(isA<FormatException>()),
          );
        }
      });
    }
  });

  group('★ 画布上限这条静默事故线', () {
    test('超大照片被缩到 12MP 以内', () {
      for (final o in [
        {'borderWidth': 'narrow', 'sourceWidth': 20000, 'sourceHeight': 3000},
        {'borderWidth': 'medium', 'sourceWidth': 8000, 'sourceHeight': 8000},
        {'borderWidth': 'wide', 'sourceWidth': 12000, 'sourceHeight': 9000},
      ]) {
        final p = buildWatermarkPlan(o, now: now);
        expect(
          p.canvasWidth * p.canvasHeight,
          lessThanOrEqualTo(maxCanvasPixels.toDouble()),
          reason: '$o 的面积越线会导致 iOS 上**静默失效**',
        );
        expect(p.canvasWidth, lessThanOrEqualTo(maxCanvasDimension.toDouble()));
        expect(
          p.canvasHeight,
          lessThanOrEqualTo(maxCanvasDimension.toDouble()),
        );
      }
    });

    test('缩放时必须**同时**缩小边框与页脚 —— 否则夹逼不收敛', () {
      final p = buildWatermarkPlan({
        'borderWidth': 'wide',
        'sourceWidth': 12000,
        'sourceHeight': 9000,
      }, now: now);
      expect(p.outputScale, lessThan(1));
      // 画布尺寸必须与「照片 + 边框 + 页脚」严格自洽
      expect(p.canvasWidth, closeTo(p.photoWidth + p.padding * 2, 0.001));
      expect(
        p.canvasHeight,
        closeTo(p.photoHeight + p.padding * 2 + p.bottom, 0.001),
      );
    });

    test('照片比例在缩放前后保持（不裁切不拉伸）', () {
      final p = buildWatermarkPlan({
        'borderWidth': 'medium',
        'sourceWidth': 8000,
        'sourceHeight': 8000,
      }, now: now);
      expect(p.photoRatio, closeTo(1.0, 0.01));
    });
  });

  group('方向与文本清洗', () {
    test('★ 旋转方向会交换照片宽高', () {
      final up = buildWatermarkPlan({
        'borderWidth': 'medium',
        'sourceWidth': 4000,
        'sourceHeight': 3000,
      }, now: now);
      final right = buildWatermarkPlan({
        'borderWidth': 'medium',
        'sourceWidth': 4000,
        'sourceHeight': 3000,
        'sourceOrientation': 'right',
      }, now: now);
      expect(up.photoWidth, greaterThan(up.photoHeight));
      expect(right.photoWidth, lessThan(right.photoHeight));
    });

    test('★ cleanText：数字 0 也是假值 → 空串（与 JS 的 `value || ""` 一致）', () {
      expect(cleanText(0, 20), '');
      expect(cleanText('0', 20), '0');
      expect(cleanText('  a   b  ', 20), 'a b');
      expect(cleanText('abcdef', 3), 'abc');
      expect(cleanText(null, 20), '');
    });

    test('★ 日期文案本地格式化', () {
      final p = buildWatermarkPlan({
        'borderWidth': 'medium',
        'sourceWidth': 1000,
        'sourceHeight': 1000,
      }, now: now);
      expect(p.dateTimeText, '2026.10.06 23:45:07');
      expect(p.dateText, '2026.10.06');
    });
  });

  group('页脚版面（逐项断言，源实现无等价纯函数故不做差分）', () {
    test('有页脚信息：两栏 + logo + 分享码的几何关系', () {
      final p = buildWatermarkPlan({
        'borderWidth': 'medium',
        'sourceWidth': 4000,
        'sourceHeight': 3000,
        'cameraModel': 'X-T30 III',
        'paramsText': 'Provia · DR400',
        'authorName': '张三',
      }, now: now);
      final L = buildFooterLayout(p);

      expect(L.footerTop, p.canvasHeight - p.bottom);

      // 分享码贴右，垂直居中于页脚
      expect(L.qrX, p.canvasWidth - p.padding - p.qrSize);
      expect(L.qrY, L.footerTop + (p.bottom - p.qrSize) / 2);

      // 左栏两行：机型（粗）+ 时间
      final model = L.texts.firstWhere((x) => x.text == 'X-T30 III');
      final time = L.texts.firstWhere((x) => x.text == p.dateTimeText);
      final right = L.texts.firstWhere((x) => x.align == 'right');
      expect(model.align, 'left');
      expect(model.bold, isTrue);
      expect(model.fontSize, p.modelFontSize);
      expect(model.colorHex, '#111111');
      expect(time.align, 'left');
      expect(time.bold, isFalse);
      expect(time.colorHex, '#8A857C');

      // 右栏把参数与作者用 '  ·  ' 连起来
      expect(right.text, 'Provia · DR400  ·  by 张三');
      expect(right.align, 'right');

      // logo 位于右栏文字左侧，且与第一行垂直居中对齐
      expect(L.logo, isNotNull);
      expect(L.logo!.path, p.brandLogo);
      expect(L.logo!.width, p.brandLogoWidth);
    });

    test('★ 行中心 = 内容顶 + 字号/2，两行间距由 lineGap 决定', () {
      final p = buildWatermarkPlan({
        'borderWidth': 'medium',
        'sourceWidth': 4000,
        'sourceHeight': 3000,
        'cameraModel': 'M',
      }, now: now);
      final L = buildFooterLayout(p);
      final contentTop = L.footerTop + (p.bottom - p.footerContentH) / 2;
      final model = L.texts.firstWhere((x) => x.text == 'M');
      expect(model.centerY, closeTo(contentTop + p.modelFontSize / 2, 1e-9));
      final time = L.texts.firstWhere((x) => x.align == 'left' && x != model);
      expect(
        time.centerY,
        closeTo(
          contentTop + p.modelFontSize + p.lineGap + p.metaFontSize / 2,
          1e-9,
        ),
      );
    });

    test('★ 无页脚信息：logo 居中、无文字', () {
      final p = buildWatermarkPlan({
        'borderWidth': 'medium',
        'sourceWidth': 4000,
        'sourceHeight': 3000,
        'showTime': false,
        'showParams': false,
      }, now: now);
      expect(p.hasFooterInfo, isFalse);

      final L = buildFooterLayout(p);
      expect(L.texts, isEmpty);
      final footerCenter = L.footerTop + p.bottom / 2;
      expect(L.logo!.x, (p.canvasWidth - p.brandLogoWidth) / 2);
      expect(L.logo!.y, footerCenter - p.brandLogoHeight / 2);
      expect(L.qrY, footerCenter - p.qrSize / 2);
    });

    test('★ 只勾参数不勾时间：仍算「有页脚信息」，但不画时间行', () {
      final p = buildWatermarkPlan({
        'borderWidth': 'medium',
        'sourceWidth': 4000,
        'sourceHeight': 3000,
        'showTime': false,
        'paramsText': 'P',
      }, now: now);
      expect(p.hasFooterInfo, isTrue);
      final L = buildFooterLayout(p);
      expect(L.texts.any((x) => x.text == p.dateTimeText), isFalse);
      expect(L.texts.any((x) => x.align == 'right'), isTrue);
    });

    test('★ 页脚所有元素都落在画布内', () {
      final p = buildWatermarkPlan({
        'borderWidth': 'wide',
        'sourceWidth': 6000,
        'sourceHeight': 4000,
        'cameraModel': 'X-T5',
        'paramsText': 'Velvia',
        'authorName': 'AB',
      }, now: now);
      final L = buildFooterLayout(p);

      for (final t in L.texts) {
        expect(t.centerY, greaterThanOrEqualTo(L.footerTop));
        expect(t.centerY, lessThanOrEqualTo(p.canvasHeight));
      }
      expect(L.logo!.x, greaterThanOrEqualTo(0));
      expect(L.logo!.x + L.logo!.width, lessThanOrEqualTo(p.canvasWidth));
      expect(L.qrX + L.qrSize, lessThanOrEqualTo(p.canvasWidth));
      expect(L.qrY + L.qrSize, lessThanOrEqualTo(p.canvasHeight));
    });
  });
}
