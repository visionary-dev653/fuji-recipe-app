/// 艺术边框 / 社交卡 / 拍立得边框的绘制层。
///
/// 版面**全部**来自已差分验证的 `buildArtFramePlan` / `buildSocialFramePlan`，
/// 本文件只负责照着画。转写自小程序 `import.js` 的
/// `drawArtFrameBase` / `drawSocialFrameBase` / `drawSocialBands` /
/// `drawArtFramePhoto` / `drawPhotoCoverRect` / `drawSocialFrameOverlay` /
/// `drawSocialTextLayer`。
///
/// **尚未迁移的绘制能力**（诚实标注，见文末清单）：
/// - float 悬浮款的**虚化背景**：源实现用「离屏小画布多级放大 + 多层偏移叠加」
///   等效实现模糊（因为小程序 canvas 2d 不支持 ctx.filter），约 60 行且强依赖
///   真机插值行为。Flutter 可直接用 `ImageFilter.blur`，但两侧观感无法逐像素比对，
///   故本轮未做 —— float 款暂按「相纸 + 窗口照片」渲染，背景留底色。
/// - 四边形窗口（windowPolygon）与遮挡轮廓（occluderPolygon）的仿射/差集裁剪：
///   当前 43 款布局里 windowPolygon 已无款使用（唯一那款已下线），
///   occluderPolygon 仅 pol19 一款使用。
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// 按计划把边框与照片画到画布上。
///
/// [plan] 是 `buildArtFramePlan` / `buildSocialFramePlan` 的结果；
/// [sprite] 是该款的素材图；[textImage] 仅手写拍立得需要。
class FramePainter extends CustomPainter {
  const FramePainter({
    required this.plan,
    required this.photo,
    required this.sprite,
    this.textImage,
  });

  final Map<String, Object?> plan;
  final ui.Image? photo;
  final ui.Image? sprite;
  final ui.Image? textImage;

  double _d(String k, [double fallback = 0]) =>
      (plan[k] as num?)?.toDouble() ?? fallback;

  String _s(String k, [String fallback = '']) => '${plan[k] ?? fallback}';

  bool _b(String k) => plan[k] == true;

  @override
  void paint(Canvas canvas, Size size) {
    final cw = _d('canvasWidth');
    final ch = _d('canvasHeight');
    if (cw <= 0 || ch <= 0) return;

    canvas.save();
    canvas.scale(size.width / cw, size.height / ch);
    canvas.clipRect(Rect.fromLTWH(0, 0, cw, ch));

    _backdrop(canvas, cw, ch); // 仅 float 款有意义
    _base(canvas, cw, ch);
    _photo(canvas);
    _overlay(canvas, cw, ch);
    _text(canvas);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant FramePainter old) =>
      old.plan != plan ||
      old.photo != photo ||
      old.sprite != sprite ||
      old.textImage != textImage;

  // ── 底 ────────────────────────────────────────────────────────────────

  void _backdrop(Canvas canvas, double cw, double ch) {
    if (plan['layoutMode'] != 'float') return;
    // ⚠️ 源实现在这里是「照片的虚化版铺满」，本实现暂用底色代替（见文件头说明）。
    //    注意 float 款**不能**在 _base 里铺底色 —— 那会盖掉背景。
    canvas.drawRect(
      Rect.fromLTWH(0, 0, cw, ch),
      Paint()..color = _parseColor(_s('bg', '#F7F7F5')),
    );
    if (photo != null) {
      _drawPhotoCover(canvas, 0, 0, cw, ch, withPan: true);
      // 背景压暗：源实现按 bgDim 叠一层黑
      final dim = _d('bgDim', 1);
      if (dim < 1) {
        canvas.drawRect(
          Rect.fromLTWH(0, 0, cw, ch),
          Paint()
            ..color = Colors.black.withValues(alpha: (1 - dim).clamp(0, 1)),
        );
      }
    }
  }

  void _base(Canvas canvas, double cw, double ch) {
    final spriteImg = sprite;

    if (plan['mode'] == 'art') {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, cw, ch),
        Paint()..color = _parseColor(_s('bg', '#18181A')),
      );
      _drawSpriteFull(canvas, cw, ch);
      return;
    }

    // 社交/拍立得
    if (plan['layoutMode'] == 'float') {
      // 相纸只占画布中间一块，**不铺底色**（铺了就把背景盖掉）
      if (spriteImg != null) {
        canvas.drawImageRect(
          spriteImg,
          Rect.fromLTWH(
            0,
            0,
            spriteImg.width.toDouble(),
            spriteImg.height.toDouble(),
          ),
          Rect.fromLTWH(_d('cardX'), _d('cardY'), _d('cardW'), _d('cardH')),
          Paint()..filterQuality = FilterQuality.high,
        );
      }
      return;
    }

    canvas.drawRect(
      Rect.fromLTWH(0, 0, cw, ch),
      Paint()..color = _parseColor(_s('bg', '#FFFFFF')),
    );

    if (plan['layoutMode'] == 'fixed') {
      // overlayFrame 款：底不画素材，改由 _overlay 挖孔后再画（见下）
      if (_b('overlayFrame')) return;
      _drawSpriteFull(canvas, cw, ch);
      return;
    }

    _bands(canvas, cw, ch);
  }

  void _drawSpriteFull(Canvas canvas, double cw, double ch) {
    final s = sprite;
    if (s == null) return;
    canvas.drawImageRect(
      s,
      Rect.fromLTWH(0, 0, s.width.toDouble(), s.height.toDouble()),
      Rect.fromLTWH(0, 0, cw, ch),
      Paint()..filterQuality = FilterQuality.high,
    );
  }

  /// 分区贴图（bands）：上/下通带 + 左右竖带，窗口处留给照片。
  void _bands(Canvas canvas, double cw, double ch) {
    final s = sprite;
    if (s == null) return;
    final artW = _d('artW');
    final artH = _d('artH');
    final srcX = _d('srcWinX');
    final srcY = _d('srcWinY');
    final srcW = _d('srcWinW');
    final srcH = _d('srcWinH');
    final topBandH = _d('topBandH');
    final bottomBandH = _d('bottomBandH');
    final photoH = _d('photoHeight');
    final photoW = _d('photoWidth');
    final sideLW = _d('sideLW');
    final sideRW = _d('sideRW');

    void blit(
      double sx,
      double sy,
      double sw,
      double sh,
      double dx,
      double dy,
      double dw,
      double dh,
    ) {
      if (sw <= 0 || sh <= 0 || dw <= 0 || dh <= 0) return;
      canvas.drawImageRect(
        s,
        Rect.fromLTWH(sx, sy, sw, sh),
        Rect.fromLTWH(dx, dy, dw, dh),
        Paint()..filterQuality = FilterQuality.high,
      );
    }

    // 上带
    blit(0, 0, artW, srcY, 0, 0, cw, topBandH);
    // 下带
    blit(
      0,
      srcY + srcH,
      artW,
      artH - srcY - srcH,
      0,
      topBandH + photoH,
      cw,
      bottomBandH,
    );
    // 左带
    blit(0, srcY, srcX, srcH, 0, topBandH, sideLW, photoH);
    // 右带
    blit(
      srcX + srcW,
      srcY,
      artW - srcX - srcW,
      srcH,
      sideLW + photoW,
      topBandH,
      sideRW,
      photoH,
    );
  }

  // ── 照片 ──────────────────────────────────────────────────────────────

  void _photo(Canvas canvas) {
    if (photo == null) return;
    final px = _d('photoX');
    final py = _d('photoY');
    final pw = _d('photoWidth');
    final ph = _d('photoHeight');
    if (pw <= 0 || ph <= 0) return;

    if (plan['mode'] == 'art') {
      // 艺术边框：窗口圆角（整幅非等比贴图后圆角椭圆化）后 cover 贴入
      final cx = _d('cornerX');
      final cy = _d('cornerY');
      canvas.save();
      if (cx > 0 || cy > 0) {
        final rrect = RRect.fromRectAndCorners(
          Rect.fromLTWH(px, py, pw, ph),
          topLeft: Radius.elliptical(cx, cy),
          topRight: Radius.elliptical(cx, cy),
          bottomLeft: Radius.elliptical(cx, cy),
          bottomRight: Radius.elliptical(cx, cy),
        );
        canvas.clipRRect(rrect);
      } else {
        canvas.clipRect(Rect.fromLTWH(px, py, pw, ph));
      }
      _drawPhotoCover(canvas, px, py, pw, ph, withPan: _b('panEnabled'));
      canvas.restore();
      return;
    }

    if (plan['layoutMode'] == 'float') {
      // 悬浮款：窗口固定，窗内 cover 居中裁切 + 可拖动选位
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(px, py, pw, ph));
      _drawPhotoCover(canvas, px, py, pw, ph, withPan: _b('panEnabled'));
      canvas.restore();
      return;
    }

    // fixed / bands：直接贴入窗口（窗口几何已按照片比例算好）
    canvas.drawImageRect(
      photo!,
      Rect.fromLTWH(0, 0, photo!.width.toDouble(), photo!.height.toDouble()),
      Rect.fromLTWH(px, py, pw, ph),
      Paint()..filterQuality = FilterQuality.high,
    );
  }

  /// 按 cover 比例把照片铺进目标矩形，可带拖动选位。
  ///
  /// 转写自源实现 `drawPhotoCoverRect`：先算 cover 比例 fit，
  /// 再按 pan 从裁切余量里取偏移。
  void _drawPhotoCover(
    Canvas canvas,
    double dx,
    double dy,
    double dw,
    double dh, {
    required bool withPan,
  }) {
    final img = photo;
    if (img == null) return;
    // Flutter 的解码器已按 EXIF 转正，所以图像尺寸即"可见"尺寸 —— 与源实现
    // resolvePhotoTransform 的第二分支（尺寸等于 visible 时用单位变换）一致。
    final srcW = _d('visibleWidth', img.width.toDouble());
    final srcH = _d('visibleHeight', img.height.toDouble());
    if (srcW <= 0 || srcH <= 0) return;

    final fit = math.max(dw / srcW, dh / srcH);
    final overflowX = srcW - dw / fit;
    final overflowY = srcH - dh / fit;
    final panX = _d('panX');
    final panY = _d('panY');
    final cropX = withPan ? overflowX / 2 * (1 - 2 * panX) : overflowX / 2;
    final cropY = withPan ? overflowY / 2 * (1 - 2 * panY) : overflowY / 2;

    canvas.save();
    canvas.translate(dx + dw / 2, dy + dh / 2);
    canvas.scale(fit, fit);
    canvas.translate(-srcW / 2 + cropX, -srcH / 2 + cropY);
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      Rect.fromLTWH(0, 0, srcW, srcH),
      Paint()..filterQuality = FilterQuality.high,
    );
    canvas.restore();
  }

  // ── 覆盖层（overlayFrame：窗口挖孔）──────────────────────────────────

  void _overlay(Canvas canvas, double cw, double ch) {
    if (!_b('overlayFrame')) return;
    final s = sprite;
    if (s == null) return;
    final r = _d('overlayHoleCornerRadius');
    final path = Path()
      ..addRect(Rect.fromLTWH(0, 0, cw, ch))
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            _d('overlayHoleX'),
            _d('overlayHoleY'),
            _d('overlayHoleWidth'),
            _d('overlayHoleHeight'),
          ),
          Radius.circular(r),
        ),
      )
      ..fillType = PathFillType.evenOdd;

    canvas.save();
    canvas.clipPath(path);
    canvas.drawImageRect(
      s,
      Rect.fromLTWH(0, 0, s.width.toDouble(), s.height.toDouble()),
      Rect.fromLTWH(0, 0, cw, ch),
      Paint()..filterQuality = FilterQuality.high,
    );
    canvas.restore();
  }

  // ── 手写文字层 ────────────────────────────────────────────────────────

  void _text(Canvas canvas) {
    final tl = plan['textLayer'];
    final img = textImage;
    if (img == null || tl is! Map) return;
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      Rect.fromLTWH(
        (tl['x'] as num).toDouble(),
        (tl['y'] as num).toDouble(),
        (tl['w'] as num).toDouble(),
        (tl['h'] as num).toDouble(),
      ),
      Paint()..filterQuality = FilterQuality.high,
    );
  }
}

/// `#RRGGBB` → [Color]。
Color _parseColor(String hex) {
  final h = hex.replaceFirst('#', '');
  final v = int.tryParse(h, radix: 16);
  if (v == null) return const Color(0xFF000000);
  return Color(h.length <= 6 ? 0xFF000000 | v : v);
}
