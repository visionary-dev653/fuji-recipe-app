/// 水印边框绘制层。
///
/// 版面**全部**来自 [WatermarkPlan] 与 [buildFooterLayout]（纯计算、已测），
/// 这里只负责照着画 —— 绘制层不含任何自己的尺寸推断，
/// 否则「算出来的」与「画出来的」会悄悄分叉。
///
/// 源实现在小程序侧用 canvas 2D 绘制（`import.js` 的 `renderPreview` /
/// `renderFooter`）；Flutter 侧用 [CustomPainter]，几何口径逐项对齐：
/// - 文本 `textBaseline='middle'` → 以**垂直中心**定位
/// - 字号取计划里的 px 值（画布坐标即像素坐标）
library;

import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/watermark.dart';
import '../../core/editorial_footer.dart';

/// 把 `#RRGGBB` 解析成 [Color]。
Color parseHexColor(String hex) {
  final h = hex.replaceFirst('#', '');
  final v = int.tryParse(h, radix: 16);
  if (v == null) return const Color(0xFF000000);
  return Color(h.length <= 6 ? 0xFF000000 | v : v);
}

/// 水印画布绘制器。
class WatermarkPainter extends CustomPainter {
  WatermarkPainter({
    required this.plan,
    required this.photo,
    this.brandLogo,
    this.brandLogoSourceRect,
    this.brandLogoViewport,
    this.footerLayout,
    this.paperColor = const Color(0xFFFFFFFF),
    this.drawQrPlaceholder = false,
  });

  /// 经典白边预览和导出共用三栏布局，字标使用官网矢量的完整字面。
  factory WatermarkPainter.fujifilm({
    required WatermarkPlan plan,
    required ui.Image? photo,
    ui.Image? brandLogo,
    String lensModel = '',
    Color paperColor = const Color(0xFFFFFFFF),
    bool drawQrPlaceholder = false,
  }) => WatermarkPainter(
    plan: plan,
    photo: photo,
    brandLogo: brandLogo,
    footerLayout: buildEditorialFooterLayout(plan, lensModel: lensModel),
    paperColor: paperColor,
    drawQrPlaceholder: drawQrPlaceholder,
  );

  final WatermarkPlan plan;

  /// 待绘制的照片（已按 EXIF 方向处理过）。
  final ui.Image? photo;

  /// 品牌 logo；为 null 时该位置留白（不画占位方块，避免污染成片）。
  final ui.Image? brandLogo;

  /// 源图的取样区域（像素）；null 使用整张图。
  final Rect? brandLogoSourceRect;

  /// 字标在既定 logoBox 中的归一化可见占位；null 使用整个框。
  final Rect? brandLogoViewport;

  final FooterLayout? footerLayout;

  final Color paperColor;

  /// 是否画分享码占位框。小程序侧这里是小程序码；
  /// Flutter 侧没有小程序码，默认不画（源实现的产品边界里它只是分享入口）。
  final bool drawQrPlaceholder;

  @override
  void paint(Canvas canvas, Size size) {
    // 计划坐标 → 目标尺寸的等比映射
    final sx = size.width / plan.canvasWidth;
    final sy = size.height / plan.canvasHeight;
    canvas.save();
    canvas.scale(sx, sy);

    // 相纸底
    canvas.drawRect(
      Rect.fromLTWH(0, 0, plan.canvasWidth, plan.canvasHeight),
      Paint()..color = paperColor,
    );

    // 照片：完整绘制、不裁切（与源实现一致）
    final img = photo;
    if (img != null) {
      final dst = Rect.fromLTWH(
        plan.photoX,
        plan.photoY,
        plan.photoWidth,
        plan.photoHeight,
      );
      canvas.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        dst,
        Paint()..filterQuality = FilterQuality.high,
      );
    }

    final layout = footerLayout ?? buildFooterLayout(plan);

    // 页脚底（源实现会先 clearRect 再填白）
    canvas.drawRect(
      Rect.fromLTWH(
        0,
        layout.footerTop,
        plan.canvasWidth,
        plan.canvasHeight - layout.footerTop,
      ),
      Paint()..color = parseHexColor(FooterLayout.backgroundColorHex),
    );

    // 品牌 logo
    final logo = brandLogo;
    final logoBox = layout.logo;
    if (logo != null && logoBox != null && logoBox.width > 0) {
      final viewport = brandLogoViewport ?? const Rect.fromLTWH(0, 0, 1, 1);
      canvas.drawImageRect(
        logo,
        brandLogoSourceRect ??
            Rect.fromLTWH(0, 0, logo.width.toDouble(), logo.height.toDouble()),
        Rect.fromLTWH(
          logoBox.x + logoBox.width * viewport.left,
          logoBox.y + logoBox.height * viewport.top,
          logoBox.width * viewport.width,
          logoBox.height * viewport.height,
        ),
        Paint()..filterQuality = FilterQuality.high,
      );
    }

    // 分享码占位（默认不画；仅调试时可开）
    if (drawQrPlaceholder) {
      canvas.drawRect(
        Rect.fromLTWH(layout.qrX, layout.qrY, layout.qrSize, layout.qrSize),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color(0x338A857C),
      );
    }

    for (final divider in layout.dividers) {
      canvas.drawRect(
        Rect.fromLTWH(divider.x, divider.y, divider.width, divider.height),
        Paint()..color = parseHexColor(divider.colorHex),
      );
    }

    // 文本
    for (final t in layout.texts) {
      final tp = TextPainter(
        text: TextSpan(
          text: t.text,
          style: TextStyle(
            color: parseHexColor(t.colorHex),
            fontSize: t.fontSize,
            fontFamily: 'sans-serif',
            fontWeight: t.bold ? FontWeight.bold : FontWeight.normal,
            // 源实现用 canvas 的 sans-serif；Flutter 默认字体即为系统无衬线
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: t.maxWidth ?? double.infinity);

      // textBaseline='middle' 口径：以垂直中心对齐
      final dy = t.centerY - tp.height / 2;
      final dx = t.align == 'right' ? t.x - tp.width : t.x;
      canvas.save();
      if (t.maxWidth != null) {
        canvas.clipRect(
          Rect.fromLTWH(
            t.align == 'right' ? t.x - t.maxWidth! : t.x,
            layout.footerTop,
            t.maxWidth!,
            plan.canvasHeight - layout.footerTop,
          ),
        );
      }
      tp.paint(canvas, Offset(dx, dy));
      canvas.restore();
      tp.dispose();
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant WatermarkPainter old) =>
      old.plan != plan ||
      old.photo != photo ||
      old.brandLogo != brandLogo ||
      old.brandLogoSourceRect != brandLogoSourceRect ||
      old.brandLogoViewport != brandLogoViewport ||
      old.footerLayout != footerLayout ||
      old.paperColor != paperColor ||
      old.drawQrPlaceholder != drawQrPlaceholder;
}
