/// `FramePainter` 的离屏渲染测试。
///
/// 版面几何已由差分测试锁定；这里验证**绘制行为**里可以被量化的部分 ——
/// 尤其是"悬浮款背景必须虚化、而相纸窗口内必须保持锐利"这条观感契约。
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/frame_layouts.g.dart';
import 'package:film_recipe_advisor/core/watermark.dart';
import 'package:film_recipe_advisor/ui/import/frame_painter.dart';

/// 造一张「黑底 + 正中白色方块」的图 —— 用来验证照片是否被**拉伸**。
/// 白方块本身是正方形；若绘制链路是 cover 裁切，成片里它仍是正方形；
/// 若被拉伸填满一个非等比窗口，它的宽高比就会变成窗口的宽高比。
Future<ui.Image> centeredSquareImage(int w, int h, double square) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    Paint()..color = const Color(0xFF000000),
  );
  final side = math.min(w, h) * square;
  c.drawRect(
    Rect.fromCenter(center: Offset(w / 2, h / 2), width: side, height: side),
    Paint()..color = const Color(0xFFFFFFFF),
  );
  final pic = rec.endRecording();
  final img = await pic.toImage(w, h);
  pic.dispose();
  return img;
}

/// 白色区域的包围盒（像素）→ 宽高比。
Future<double> whiteBoxAspect(({int w, int h, Uint8List px}) r) async {
  var minX = r.w, maxX = -1, minY = r.h, maxY = -1;
  for (var y = 0; y < r.h; y++) {
    for (var x = 0; x < r.w; x++) {
      if (lumAt(r, x, y) > 200) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (maxX < 0) return 0;
  return (maxX - minX + 1) / (maxY - minY + 1);
}

/// 造一张「左半黑、右半白」的图：未虚化时中间有一条极锐的竖直边。
Future<ui.Image> splitImage(int w, int h) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(
    Rect.fromLTWH(0, 0, w / 2, h.toDouble()),
    Paint()..color = const Color(0xFF000000),
  );
  c.drawRect(
    Rect.fromLTWH(w / 2, 0, w / 2, h.toDouble()),
    Paint()..color = const Color(0xFFFFFFFF),
  );
  final pic = rec.endRecording();
  final img = await pic.toImage(w, h);
  pic.dispose();
  return img;
}

Future<ui.Image> solidImage(int w, int h, int argb) async {
  final rec = ui.PictureRecorder();
  Canvas(rec).drawRect(
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    Paint()..color = Color(argb),
  );
  final pic = rec.endRecording();
  final img = await pic.toImage(w, h);
  pic.dispose();
  return img;
}

Future<({int w, int h, Uint8List px})> renderAsync(
  Map<String, Object?> plan,
  ui.Image photo,
  ui.Image sprite, {
  int outW = 300,
}) async {
  final cw = (plan['canvasWidth'] as num).toDouble();
  final ch = (plan['canvasHeight'] as num).toDouble();
  final outH = (outW * ch / cw).round();
  final rec = ui.PictureRecorder();
  FramePainter(
    plan: plan,
    photo: photo,
    sprite: sprite,
  ).paint(Canvas(rec), Size(outW.toDouble(), outH.toDouble()));
  final pic = rec.endRecording();
  final img = await pic.toImage(outW, outH);
  final d = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
  pic.dispose();
  img.dispose();
  return (w: outW, h: outH, px: d!.buffer.asUint8List());
}

double lumAt(({int w, int h, Uint8List px}) r, int x, int y) {
  final i = (y * r.w + x) * 4;
  return 0.299 * r.px[i] + 0.587 * r.px[i + 1] + 0.114 * r.px[i + 2];
}

/// 某一行上相邻像素亮度差的最大值 —— 用来量化"有没有锐利边"。
double maxHStep(({int w, int h, Uint8List px}) r, int y) {
  var m = 0.0;
  for (var x = 1; x < r.w; x++) {
    m = math.max(m, (lumAt(r, x, y) - lumAt(r, x - 1, y)).abs());
  }
  return m;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, Object?> floatPlan() => buildSocialFramePlan({
    'frameKey': 'pol28-square-white',
    'frameLayout': socialFrameLayouts['pol28-square-white'],
    'sourceWidth': 1200,
    'sourceHeight': 900,
  }).toJson();

  test('★ 悬浮款：背景被虚化，而相纸窗口内保持锐利', () async {
    final photo = await splitImage(1200, 900);
    // 相纸用纯灰，便于把"纸"与"照片"区分开
    final sprite = await solidImage(2100, 2510, 0xFF808080);

    final plan = floatPlan();
    final r = await renderAsync(plan, photo, sprite);

    final sy = r.h / (plan['canvasHeight'] as num).toDouble();
    final cardTop = ((plan['cardY'] as num).toDouble() * sy).round();
    final winTop = ((plan['winY'] as num).toDouble() * sy).round();
    final winBottom =
        (((plan['winY'] as num).toDouble() + (plan['winH'] as num).toDouble()) *
                sy)
            .round();

    // 背景带：相纸之上（0 ~ cardTop 之间，取靠上一条）
    final bgY = math.max<int>(1, cardTop ~/ 4);
    // 窗口带：窗口内靠上一条
    final winY = math.min<int>(
      r.h - 2,
      winTop + math.max<int>(2, (winBottom - winTop) ~/ 4),
    );

    final bgStep = maxHStep(r, bgY);
    final winStep = maxHStep(r, winY);

    expect(
      winStep,
      greaterThan(80),
      reason: '窗口内的照片必须保持锐利（左黑右白应有一条约 255 的跳变），实测 $winStep',
    );
    expect(
      bgStep,
      lessThan(winStep / 3),
      reason:
          '背景必须明显比窗口内柔和（虚化生效），'
          '实测背景最大跳变 $bgStep vs 窗口 $winStep',
    );
    // 注意别用绝对阈值：bgBlur=0.006 是**很轻**的虚化，换算到输出尺度上
    // sigma ≈ 1.8px，黑白边仍有约 55 的过渡跳变。真正的契约是
    // 「背景明显比窗口内柔和」，故用相对判据（上面那条）。
    // 这里只兜底"完全没虚化"——那会是 ~255。
    expect(bgStep, lessThan(winStep / 2), reason: '背景若未虚化，跳变会接近窗口内的 $winStep');

    photo.dispose();
    sprite.dispose();
  });

  test('★ 非悬浮款的背景不应被虚化（虚化只作用于 float）', () async {
    final photo = await splitImage(1200, 900);
    final sprite = await solidImage(1376, 1624, 0xFFE8C33A);
    final plan = buildArtFramePlan({
      'frameKey': 'frame1-yellow',
      'frameLayout': artFrameLayouts['frame1-yellow'],
      'sourceWidth': 1200,
      'sourceHeight': 900,
    }).toJson();

    final r = await renderAsync(plan, photo, sprite);
    final py =
        ((plan['photoY'] as num).toDouble() *
                r.h /
                (plan['canvasHeight'] as num).toDouble())
            .round();
    final mid = math.min(
      r.h - 2,
      py +
          ((plan['photoHeight'] as num).toDouble() *
                      r.h /
                      (plan['canvasHeight'] as num).toDouble())
                  .round() ~/
              2,
    );
    expect(maxHStep(r, mid), greaterThan(80), reason: '艺术边框窗口内的照片应保持锐利');

    photo.dispose();
    sprite.dispose();
  });

  test('★ occluderPolygon 款能正常渲染（差集裁剪不抛错且照片仍可见）', () async {
    final photo = await splitImage(1200, 900);
    final sprite = await solidImage(2100, 2552, 0xFFF4F4F4);
    final plan = buildSocialFramePlan({
      'frameKey': 'pol19-wide-tape',
      'frameLayout': socialFrameLayouts['pol19-wide-tape'],
      'sourceWidth': 1200,
      'sourceHeight': 900,
    }).toJson();

    expect(plan['occluderPolygon'], isA<List>());
    final r = await renderAsync(plan, photo, sprite);
    // 窗口中心应能看见照片（黑或白，而不是素材底色）
    final cx =
        ((plan['photoX'] as num).toDouble() +
            (plan['photoWidth'] as num).toDouble() / 2) *
        r.w /
        (plan['canvasWidth'] as num).toDouble();
    final cy =
        ((plan['photoY'] as num).toDouble() +
            (plan['photoHeight'] as num).toDouble() / 2) *
        r.h /
        (plan['canvasHeight'] as num).toDouble();
    final l = lumAt(
      r,
      cx.round().clamp(0, r.w - 1),
      cy.round().clamp(0, r.h - 1),
    );
    expect(l < 60 || l > 200, isTrue, reason: '窗口中心应是照片（黑/白），实测亮度 $l');

    photo.dispose();
    sprite.dispose();
  });

  test('★★ fixed 款必须 cover 裁切而非拉伸（独立审计指出的真 bug）', () async {
    // pol4-white-write 的素材窗口比例约 0.652（竖长），而照片是 4:3 横图。
    // 直接 drawImageRect 拉伸会把正方形拉成 0.652 的竖长条。
    final photo = await centeredSquareImage(1200, 900, 0.35);
    // 素材用纯黑：这样"白色像素"就只剩照片里的方块，量包围盒才准
    //（相纸本身是 #F7F7F7，会被阈值当成白）
    final sprite = await solidImage(2100, 2558, 0xFF000000);
    final plan = buildSocialFramePlan({
      'frameKey': 'pol4-white-write',
      'frameLayout': socialFrameLayouts['pol4-white-write'],
      'sourceWidth': 1200,
      'sourceHeight': 900,
    }).toJson();

    final winAspect =
        (plan['photoWidth']! as num) / (plan['photoHeight']! as num);
    expect(winAspect, lessThan(0.9), reason: '这一款的窗口是竖长的（约 0.65），才会暴露拉伸问题');

    final r = await renderAsync(plan, photo, sprite, outW: 600);
    final aspect = await whiteBoxAspect(r);

    expect(
      aspect,
      closeTo(1.0, 0.15),
      reason:
          '白方块在成片里应仍是方形（cover 裁切）。'
          '实测 $aspect；若接近窗口比例 $winAspect 则说明被拉伸了',
    );

    photo.dispose();
    sprite.dispose();
  });

  test('★ bands 款的窗口就是照片尺寸，cover 与直接贴入等价（不该被此修复改变）', () async {
    final photo = await centeredSquareImage(1200, 900, 0.35);
    final sprite = await solidImage(2100, 3020, 0xFF000000);
    final plan = buildSocialFramePlan({
      'frameKey': 'soc1-pink',
      'frameLayout': socialFrameLayouts['soc1-pink'],
      'sourceWidth': 1200,
      'sourceHeight': 900,
    }).toJson();
    final winAspect =
        (plan['photoWidth']! as num) / (plan['photoHeight']! as num);
    expect(winAspect, closeTo(1200 / 900, 0.01), reason: 'bands 窗口 = 照片可见尺寸');

    final r = await renderAsync(plan, photo, sprite, outW: 600);
    expect(await whiteBoxAspect(r), closeTo(1.0, 0.15));
    photo.dispose();
    sprite.dispose();
  });

  test('素材缺失时不抛错（只画得出底色与照片）', () async {
    final photo = await splitImage(600, 400);
    final plan = buildSocialFramePlan({
      'frameKey': 'soc1-pink',
      'frameLayout': socialFrameLayouts['soc1-pink'],
      'sourceWidth': 600,
      'sourceHeight': 400,
    }).toJson();
    final r = await renderAsync(
      plan,
      photo,
      await solidImage(2, 2, 0x00000000),
    );
    expect(r.w, greaterThan(0));
    photo.dispose();
  });
}
