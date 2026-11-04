/// 更换品牌素材只能改变既有 logoBox，照片、白边和其他页脚像素保持一致。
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

Future<ui.Image> _logo() async {
  final bytes = File('assets/brand/fujifilm-logo.png').readAsBytesSync();
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

Future<ui.Image> _photo() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 1200, 900),
    Paint()..color = const Color(0xFF2457B8),
  );
  canvas.drawRect(
    const Rect.fromLTWH(600, 0, 600, 900),
    Paint()..color = const Color(0xFFF1C339),
  );
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(1200, 900);
  } finally {
    picture.dispose();
  }
}

Future<_Pixels> _render(
  WatermarkPlan plan,
  ui.Image photo, {
  ui.Image? logo,
}) async {
  final width = plan.canvasWidth.round();
  final height = plan.canvasHeight.round();
  final recorder = ui.PictureRecorder();
  final painter = WatermarkPainter.fujifilm(
    plan: plan,
    photo: photo,
    brandLogo: logo,
  );
  if (logo != null) {
    expect(
      painter.brandLogoSourceRect,
      isNull,
      reason: '官方紧裁SVG位图须使用完整字面，不能沿用AI素材裁框',
    );
    expect(painter.brandLogoViewport, isNull);
  }
  painter.paint(Canvas(recorder), Size(width.toDouble(), height.toDouble()));
  final picture = recorder.endRecording();
  ui.Image? image;
  try {
    image = await picture.toImage(width, height);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    return (width: width, height: height, rgba: data!.buffer.asUint8List());
  } finally {
    image?.dispose();
    picture.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final withDetails in [false, true]) {
    test('经典白边${withDetails ? '含参数右栏' : '居中品牌'}只在原logoBox内增加字标', () async {
      final logo = await _logo();
      final photo = await _photo();
      addTearDown(logo.dispose);
      addTearDown(photo.dispose);
      final plan = buildWatermarkPlan({
        'footerStyle': 'editorial',
        'borderWidth': 'medium',
        'sourceWidth': 1200,
        'sourceHeight': 900,
        'sourceType': 'jpg',
        'showTime': withDetails,
        'showParams': withDetails,
        'cameraModel': withDetails ? 'X-T5' : '',
        'paramsText': withDetails ? 'ISO400 f/2.8' : '',
        'authorName': withDetails ? 'Sample' : '',
      }, now: DateTime(2026, 10, 19, 12));
      final withoutLogo = await _render(plan, photo);
      final withLogo = await _render(plan, photo, logo: logo);
      expect(withLogo.width, withoutLogo.width);
      expect(withLogo.height, withoutLogo.height);

      final layout = buildEditorialFooterLayout(plan);
      final box = layout.logo!;
      final sx = withLogo.width / plan.canvasWidth;
      final sy = withLogo.height / plan.canvasHeight;
      // 包含覆盖部分像素的边界格；外部所有像素仍必须逐字节一致。
      final left = (box.x * sx).floor();
      final top = (box.y * sy).floor();
      final right = ((box.x + box.width) * sx).ceil();
      final bottom = ((box.y + box.height) * sy).ceil();
      var changedOutside = 0;
      var changedInside = 0;
      var blackInside = 0;
      var redInside = 0;
      String? firstOutside;
      for (var y = 0; y < withLogo.height; y++) {
        for (var x = 0; x < withLogo.width; x++) {
          final index = (y * withLogo.width + x) * 4;
          var changed = false;
          for (var channel = 0; channel < 4; channel++) {
            if (withLogo.rgba[index + channel] !=
                withoutLogo.rgba[index + channel]) {
              changed = true;
              break;
            }
          }
          if (!changed) continue;
          if (x < left || x >= right || y < top || y >= bottom) {
            changedOutside++;
            firstOutside ??= '($x, $y)';
            continue;
          }
          changedInside++;
          final r = withLogo.rgba[index];
          final g = withLogo.rgba[index + 1];
          final b = withLogo.rgba[index + 2];
          if (r < 80 && g < 80 && b < 80) blackInside++;
          if (r > g + 40 && r > b + 40) redInside++;
        }
      }
      expect(
        changedOutside,
        0,
        reason:
            '更换品牌图不得改变照片、边框、其他页脚或输出尺寸；'
            '首个框外差异=$firstOutside',
      );
      expect(changedInside, greaterThan(20), reason: 'logoBox不能退化成透明留白');
      expect(blackInside, greaterThan(20), reason: '原品牌位置应实际绘制黑色字标');
      expect(redInside, greaterThan(0), reason: '品牌图的红色标记在真实成片中也必须可见');
      for (final divider in layout.dividers) {
        final x = ((divider.x + divider.width / 2) * sx).floor();
        final y = ((divider.y + divider.height / 2) * sy).floor();
        final index = (y * withoutLogo.width + x) * 4;
        expect(withoutLogo.rgba.sublist(index, index + 4), [
          220,
          220,
          220,
          255,
        ], reason: '分隔线是独立版面元素，不应随品牌图为空而消失');
      }
    });
  }
}
