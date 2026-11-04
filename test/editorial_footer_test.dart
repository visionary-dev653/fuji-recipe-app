/// 参考三栏页脚的真实像素回归：相机信息 / FUJIFILM / 参数与署名。
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:film_recipe_advisor/core/editorial_footer.dart';
import 'package:film_recipe_advisor/core/watermark.dart';
import 'package:film_recipe_advisor/ui/import/watermark_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Pixels = ({int width, int height, Uint8List rgba});

WatermarkPlan _referencePlan() => buildWatermarkPlan({
  'footerStyle': 'editorial',
  'borderWidth': 'medium',
  'sourceWidth': 1200,
  'sourceHeight': 800,
  'sourceType': 'jpg',
  'showTime': false,
  'cameraModel': 'FUJIFILM X-H2',
  'paramsText': '48mm f/6.3 1/5400s ISO500',
  'authorName': '三峡之巅 | 不到120不名字',
}, now: DateTime(2026, 10, 19, 12));

Future<ui.Image> _sourcePhoto() async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    const Rect.fromLTWH(0, 0, 1200, 800),
    Paint()..color = const Color(0xFF2457B8),
  );
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(1200, 800);
  } finally {
    picture.dispose();
  }
}

Future<ui.Image> _sourceLogo() async {
  final codec = await ui.instantiateImageCodec(
    File('assets/brand/fujifilm-logo.png').readAsBytesSync(),
  );
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

Future<_Pixels> _renderReference(WatermarkPlan plan) async {
  final photo = await _sourcePhoto();
  final logo = await _sourceLogo();
  final recorder = ui.PictureRecorder();
  final width = plan.canvasWidth.round();
  final height = plan.canvasHeight.round();
  WatermarkPainter.fujifilm(
    plan: plan,
    photo: photo,
    brandLogo: logo,
  ).paint(Canvas(recorder), Size(width.toDouble(), height.toDouble()));
  final picture = recorder.endRecording();
  ui.Image? rendered;
  try {
    rendered = await picture.toImage(width, height);
    final data = await rendered.toByteData(format: ui.ImageByteFormat.rawRgba);
    return (width: width, height: height, rgba: data!.buffer.asUint8List());
  } finally {
    rendered?.dispose();
    picture.dispose();
    photo.dispose();
    logo.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('1200×800中边框保持照片几何，页脚紧接照片且遵循1280×155参考比例', () {
    final plan = _referencePlan();
    final layout = buildEditorialFooterLayout(
      plan,
      lensModel: 'XF 16-80mm F4 R OIS WR',
    );
    expect(plan.photoX, 40);
    expect(plan.photoY, 40);
    expect(plan.photoWidth, 1200);
    expect(plan.photoHeight, 800);
    expect(plan.canvasWidth, 1280);
    expect(layout.footerTop, 840);
    expect(plan.bottom, 155);
    expect(plan.canvasHeight, 995);

    FooterText text(String content) =>
        layout.texts.firstWhere((line) => line.text == content);
    final model = text('FUJIFILM X-H2');
    expect(model.x, 44);
    expect(model.centerY, 840 + 55);
    expect(model.fontSize, 28);
    expect(model.maxWidth, 532);
    expect(model.colorHex, '#111111');
    final lens = text('XF 16-80mm F4 R OIS WR');
    expect(lens.x, 44);
    expect(lens.centerY, 840 + 98);
    expect(lens.fontSize, 23);
    expect(lens.maxWidth, 532);
    expect(lens.colorHex, '#999999');
    final params = text('48mm f/6.3 1/5400s ISO500');
    expect(params.x, 846);
    expect(params.centerY, 840 + 55);
    expect(params.fontSize, 28);
    expect(params.maxWidth, 390);
    expect(params.colorHex, '#111111');
    final author = text('三峡之巅 | 不到120不名字');
    expect(author.x, 846);
    expect(author.centerY, 840 + 98);
    expect(author.fontSize, 23);
    expect(author.maxWidth, 390);
    expect(author.colorHex, '#999999');
    expect(layout.texts, hasLength(4));

    final logo = layout.logo!;
    expect(logo.x, 600);
    expect(logo.width, 200);
    expect(logo.height, closeTo(200 * 29.5 / 176.5, 0.000001));
    expect(logo.y + logo.height / 2, closeTo(840 + 155 / 2, 0.000001));
    final divider = layout.dividers.single;
    expect(divider.x, 820);
    expect(divider.y, 840 + 35);
    expect(divider.width, 2);
    expect(divider.height, 77);
    expect(divider.colorHex, '#DCDCDC');
    expect(layout.qrSize, 0);
  });

  test('参考页脚不输出日期或by前缀，参数开关只隐藏曝光参数', () {
    final plan = buildWatermarkPlan({
      'footerStyle': 'editorial',
      'borderWidth': 'medium',
      'sourceWidth': 1200,
      'sourceHeight': 800,
      'cameraModel': 'FUJIFILM X-H2',
      'paramsText': '48mm f/6.3 1/5400s ISO500',
      'authorName': '三峡之巅 | 不到120不名字',
      'showTime': true,
      'showParams': false,
    }, now: DateTime(2026, 10, 19, 12));
    final layout = buildEditorialFooterLayout(plan);
    expect(
      layout.texts.map((line) => line.text),
      orderedEquals(['FUJIFILM X-H2', '三峡之巅 | 不到120不名字']),
    );
    expect(layout.dividers, hasLength(1));

    final empty = buildWatermarkPlan({
      'footerStyle': 'editorial',
      'borderWidth': 'medium',
      'sourceWidth': 1200,
      'sourceHeight': 800,
      'showTime': true,
    }, now: DateTime(2026, 10, 19, 12));
    final emptyLayout = buildEditorialFooterLayout(empty);
    expect(emptyLayout.texts, isEmpty, reason: '时间不能使无器材信息的页脚出现虚构文字');
    expect(emptyLayout.dividers, isEmpty);
    expect(
      emptyLayout.logo!.x,
      (empty.canvasWidth - emptyLayout.logo!.width) / 2,
    );
  });

  test('默认与显式legacy保持原toJson契约和无分隔线布局', () {
    final options = <String, Object?>{
      'borderWidth': 'medium',
      'sourceWidth': 1200,
      'sourceHeight': 800,
      'cameraModel': 'FUJIFILM X-H2',
      'authorName': '三峡之巅 | 不到120不名字',
    };
    final now = DateTime(2026, 10, 19, 12);
    final legacy = buildWatermarkPlan(options, now: now);
    final explicitLegacy = buildWatermarkPlan({
      ...options,
      'footerStyle': 'legacy',
    }, now: now);
    expect(legacy.toJson(), explicitLegacy.toJson());
    expect(legacy.toJson().containsKey('footerStyle'), isFalse);
    final layout = buildFooterLayout(legacy);
    expect(layout.dividers, isEmpty);
    expect(layout.texts.every((line) => line.maxWidth == null), isTrue);
    expect(
      legacy.canvasHeight,
      legacy.photoHeight + legacy.padding * 2 + legacy.bottom,
    );
  });

  test('三栏页脚对巨图仍遵守画布上限并按整幅宽度等比缩放', () {
    for (final source in const [Size(40000, 25000), Size(8000, 6000)]) {
      final plan = buildWatermarkPlan({
        'footerStyle': 'editorial',
        'borderWidth': 'wide',
        'sourceWidth': source.width,
        'sourceHeight': source.height,
        'cameraModel': 'FUJIFILM X-H2',
      });
      expect(plan.outputScale, lessThan(1));
      expect(plan.canvasWidth, lessThanOrEqualTo(maxCanvasDimension));
      expect(plan.canvasHeight, lessThanOrEqualTo(maxCanvasDimension));
      expect(
        plan.canvasWidth * plan.canvasHeight,
        lessThanOrEqualTo(maxCanvasPixels),
      );
      expect(
        plan.photoWidth / plan.photoHeight,
        closeTo(source.aspectRatio, 0.001),
      );
      expect(plan.photoX, plan.padding);
      expect(plan.photoY, plan.padding);
      expect(
        plan.canvasWidth,
        closeTo(plan.photoWidth + plan.padding * 2, 0.000001),
      );
      expect(plan.bottom / plan.canvasWidth, closeTo(155 / 1280, 0.000001));
      final layout = buildEditorialFooterLayout(plan);
      expect(layout.footerTop, plan.photoY + plan.photoHeight);
      expect(
        plan.canvasHeight,
        closeTo(layout.footerTop + plan.bottom, 0.000001),
      );
      expect(
        layout.dividers.single.x / plan.canvasWidth,
        closeTo(820 / 1280, 0.000001),
      );
    }
  });

  test('参考三栏页脚中栏有鲜红品牌标记，右侧分别绘制黑参数和灰署名', () async {
    final plan = _referencePlan();
    final pixels = await _renderReference(plan);
    final sx = pixels.width / 1280;
    final sy = pixels.height / plan.canvasHeight;
    final photoEnd = (plan.photoY + plan.photoHeight) * sy;
    var red = 0;
    var redX = 0;
    var officialRed = 0;
    var rightParameters = 0;
    var rightAuthor = 0;
    for (var y = photoEnd.floor(); y < pixels.height; y++) {
      final referenceY = (y - photoEnd) / sx;
      for (var x = 0; x < pixels.width; x++) {
        final index = (y * pixels.width + x) * 4;
        final r = pixels.rgba[index];
        final g = pixels.rgba[index + 1];
        final b = pixels.rgba[index + 2];
        if (r > g + 60 && r > b + 60) {
          red++;
          redX += x;
          if (r > 200 && g < 70 && b < 90) officialRed++;
        }
        final referenceX = x / sx;
        if (referenceX < 846 || referenceX >= 1236) continue;
        if (referenceY >= 35 && referenceY < 75 && r < 70 && g < 70 && b < 70) {
          rightParameters++;
        }
        if (referenceY >= 80 &&
            referenceY < 120 &&
            r > 90 &&
            r < 200 &&
            (r - g).abs() < 8 &&
            (g - b).abs() < 8) {
          rightAuthor++;
        }
      }
    }
    expect(red, greaterThan(0), reason: '页脚必须实际绘制红色FUJIFILM标记');
    expect(
      redX / red / pixels.width,
      inInclusiveRange(0.47, 0.64),
      reason: '参考字标在中栏，不能沿用旧版偏右的logo位置',
    );
    expect(officialRed, greaterThan(0), reason: '官方红应为鲜红，不能沿用AI素材的暗红');
    expect(rightParameters, greaterThan(40), reason: '右上区域应实际绘制黑色拍摄参数');
    expect(rightAuthor, greaterThan(40), reason: '右下区域应实际绘制灰色署名');
  });
}
