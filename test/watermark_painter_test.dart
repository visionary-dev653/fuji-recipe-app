/// `WatermarkPainter` 离屏渲染测试。
///
/// 版面几何已由 `watermark_plan_golden_test.dart` 差分锁定；这里只验证
/// **绘制层是否忠实执行了那个版面** —— 用真实像素读回断言，
/// 因为「算得对但画错了」在真机截图之外很难发现。
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/watermark.dart';
import 'package:film_recipe_advisor/ui/import/watermark_painter.dart';

/// 生成一张纯色 ui.Image。
Future<ui.Image> solidImage(int w, int h, Color c) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    Paint()..color = c,
  );
  final pic = recorder.endRecording();
  final img = await pic.toImage(w, h);
  pic.dispose();
  return img;
}

const photoColor = Color(0xFF3366CC);
const paperWhite = Color(0xFFFFFFFF);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// 把 painter 渲染成像素，返回 (width, height, rgba)。
  Future<({int w, int h, Uint8List px})> render(
    WatermarkPlan plan,
    ui.Image? photo, {
    int outW = 400,
  }) async {
    final outH = (outW * plan.canvasHeight / plan.canvasWidth).round();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final painter = WatermarkPainter(plan: plan, photo: photo);
    painter.paint(canvas, Size(outW.toDouble(), outH.toDouble()));
    final pic = recorder.endRecording();
    final img = await pic.toImage(outW, outH);
    final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    pic.dispose();
    img.dispose();
    return (w: outW, h: outH, px: data!.buffer.asUint8List());
  }

  Color at(({int w, int h, Uint8List px}) r, int x, int y) {
    final i = (y * r.w + x) * 4;
    return Color.fromARGB(r.px[i + 3], r.px[i], r.px[i + 1], r.px[i + 2]);
  }

  test('★ 相纸底色铺满整张画布（四角必须是纸色，不能是黑）', () async {
    final photo = await solidImage(1200, 900, photoColor);
    final plan = buildWatermarkPlan({
      'borderWidth': 'medium',
      'sourceWidth': 1200,
      'sourceHeight': 900,
      'cameraModel': 'X-T30 III',
      'paramsText': 'Provia',
    });
    final r = await render(plan, photo);

    // 四角：应在照片之外 → 纸色（页脚区也填白）
    expect(at(r, 1, 1), paperWhite, reason: '左上角应为相纸白');
    expect(at(r, r.w - 2, 1), paperWhite, reason: '右上角应为相纸白');
    expect(at(r, 1, r.h - 2), paperWhite, reason: '左下角应为相纸白');
    expect(at(r, r.w - 2, r.h - 2), paperWhite, reason: '右下角应为相纸白');

    photo.dispose();
  });

  test('★ 照片画在计划的窗口矩形里（中心是照片色）', () async {
    final photo = await solidImage(1200, 900, photoColor);
    final plan = buildWatermarkPlan({
      'borderWidth': 'medium',
      'sourceWidth': 1200,
      'sourceHeight': 900,
    });
    final r = await render(plan, photo);

    final sx = r.w / plan.canvasWidth;
    final sy = r.h / plan.canvasHeight;
    final cx = ((plan.photoX + plan.photoWidth / 2) * sx).round();
    final cy = ((plan.photoY + plan.photoHeight / 2) * sy).round();
    expect(at(r, cx, cy), photoColor, reason: '照片窗口中心应为照片色');

    // 窗口内左上角内侧一点也应是照片
    final ix = ((plan.photoX + 4) * sx).round();
    final iy = ((plan.photoY + 4) * sy).round();
    expect(at(r, ix, iy), photoColor);

    photo.dispose();
  });

  test('★ 照片不得越过窗口边界（上方一行必须是纸色）', () async {
    final photo = await solidImage(1200, 900, photoColor);
    final plan = buildWatermarkPlan({
      'borderWidth': 'wide',
      'sourceWidth': 1200,
      'sourceHeight': 900,
    });
    final r = await render(plan, photo);
    final sy = r.h / plan.canvasHeight;
    final sx = r.w / plan.canvasWidth;
    final cx = ((plan.photoX + plan.photoWidth / 2) * sx).round();

    // 离边缘取样：窗口边缘有抗锯齿混色（实测 y=20 是混色、y<=19 纯白），
    // 必须离开边缘足够远才采得到干净纸色。
    final yAbove = ((plan.photoY - 20) * sy).floor();
    expect(yAbove, greaterThanOrEqualTo(0));
    expect(at(r, cx, yAbove), paperWhite, reason: '照片上边缘之外应是纸色');

    // 窗口内一点点：必须是照片色（证明窗口位置没有偏移）
    final yInside = ((plan.photoY + 20) * sy).ceil();
    expect(at(r, cx, yInside), photoColor, reason: '窗口内应是照片色');

    // 窗口下边缘之下（页脚之上一段）也应是纸色
    final yBelow = ((plan.photoY + plan.photoHeight + 20) * sy).floor();
    if (yBelow < r.h) {
      expect(at(r, cx, yBelow), paperWhite, reason: '照片下边缘之外应是纸色');
    }
    photo.dispose();
  });

  test('★ 页脚区为白色且文字被绘制（存在深色像素）', () async {
    final photo = await solidImage(1200, 900, photoColor);
    final plan = buildWatermarkPlan({
      'borderWidth': 'medium',
      'sourceWidth': 1200,
      'sourceHeight': 900,
      'cameraModel': 'X-T30 III 很长的机型名',
    });
    final r = await render(plan, photo);
    final L = buildFooterLayout(plan);
    final sy = r.h / plan.canvasHeight;

    // 页脚背景（避开文字，取最靠近左边缘的列）
    final yMid = ((L.footerTop + plan.bottom / 2) * sy).round().clamp(
      0,
      r.h - 1,
    );
    expect(at(r, 0, yMid), paperWhite, reason: '页脚最左列应为纸白');

    // 页脚区存在明显深色像素 = 文字确实画上了
    var dark = 0;
    final y0 = (L.footerTop * sy).round().clamp(0, r.h - 1);
    for (var y = y0; y < r.h; y++) {
      for (var x = 0; x < r.w; x++) {
        final c = at(r, x, y);
        if (c.r < 0.35 && c.g < 0.35 && c.b < 0.35) dark++;
      }
    }
    expect(dark, greaterThan(20), reason: '页脚应绘制出深色文字像素');

    photo.dispose();
  });

  test('★ 无照片时也要铺满相纸（不出现空洞）', () async {
    final plan = buildWatermarkPlan({
      'borderWidth': 'narrow',
      'sourceWidth': 800,
      'sourceHeight': 600,
    });
    final r = await render(plan, null);
    for (final p in [
      [1, 1],
      [r.w - 2, 1],
      [1, r.h - 2],
      [r.w - 2, r.h - 2],
      [r.w ~/ 2, r.h ~/ 2],
    ]) {
      expect(
        at(r, p[0], p[1]),
        paperWhite,
        reason: '无照片时 (${p[0]},${p[1]}) 应是纸色',
      );
    }
  });

  test('parseHexColor', () {
    expect(parseHexColor('#FFFFFF'), const Color(0xFFFFFFFF));
    expect(parseHexColor('#111111'), const Color(0xFF111111));
    expect(parseHexColor('8A857C'), const Color(0xFF8A857C));
    expect(parseHexColor('乱码'), const Color(0xFF000000));
  });
}
