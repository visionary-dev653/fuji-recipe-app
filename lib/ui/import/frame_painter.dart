/// 艺术边框 / 社交卡 / 拍立得边框的绘制层。
///
/// 版面**全部**来自已差分验证的 `buildArtFramePlan` / `buildSocialFramePlan`，
/// 本文件只负责照着画。转写自小程序 `import.js` 的
/// `drawArtFrameBase` / `drawSocialFrameBase` / `drawSocialBands` /
/// `drawArtFramePhoto` / `drawPhotoCoverRect` / `drawSocialFrameOverlay` /
/// `drawSocialTextLayer`。
///
/// **仍未迁移的绘制能力**（诚实标注）：
/// - 四边形窗口（windowPolygon）的**仿射三分片映射**：源实现用
///   `solveAffineForTriangle` + `expandTriangleForSeamlessJoin` 把照片按三角形贴合
///   到歪斜窗口。当前 43 款布局里已无款使用该字段（唯一那款 pol3-tape-dark 已下线），
///   故未移植；若将来重新启用歪斜窗口款，需补上。
///
/// 已补齐（曾标注为未做）：
/// - float 悬浮款的虚化背景 → 用 `ui.ImageFilter.blur`（源实现因小程序 canvas 无
///   `ctx.filter` 才手写模糊金字塔；Flutter 原生支持，一层 saveLayer 即可）
/// - occluderPolygon 差集裁剪 → `Path.combine(PathOperation.difference, ...)`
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
    // 注意 float 款**不能**在 _base 里铺底色 —— 铺了就把这块背景盖掉
    // （这是 float 与其余款的唯一绘制差异，源实现注释里专门写了）。
    canvas.drawRect(
      Rect.fromLTWH(0, 0, cw, ch),
      Paint()..color = _parseColor(_s('bg', '#F7F7F5')),
    );
    if (photo == null) return;

    // 源实现当年因为小程序 canvas 2d **不支持 ctx.filter**，才用「离屏小画布多级放大
    // + 多层偏移叠加」手写等效模糊（还踩过"超大倍率放大退化成最近邻 → 马赛克"的坑）。
    // Flutter 原生支持图像滤镜，一层 saveLayer 即可，不必复刻那套金字塔。
    //
    // 模糊量口径沿用源实现：`bgBlur` = 模糊半径 / 画布短边
    //（源注释「小画布短边 = 1/(2×bgBlur)」），故 sigma = 短边 × bgBlur。
    final sigma = math.max(1.0, math.min(cw, ch) * _d('bgBlur', 0.006));
    canvas.saveLayer(
      Rect.fromLTWH(0, 0, cw, ch),
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: sigma,
          sigmaY: sigma,
          tileMode: TileMode.clamp,
        ),
    );
    _drawPhotoCover(canvas, 0, 0, cw, ch, withPan: true);
    canvas.restore();

    // 背景压暗：源实现按 bgDim 叠一层黑（当前布局 bgDim=1，即不压暗）
    final dim = _d('bgDim', 1);
    if (dim < 1) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, cw, ch),
        Paint()..color = Colors.black.withValues(alpha: (1 - dim).clamp(0, 1)),
      );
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
      // 圆角上限：源实现 traceWindowPath 显式取 min(corner, 边/2)。
      // Skia 的 RRect 内部也会归一化过大的圆角，但**显式写出来**语义更清楚，
      // 也避免依赖框架内部行为（独立审计提出的差异点，已对齐）。
      final cx = math.min(_d('cornerX'), pw / 2);
      final cy = math.min(_d('cornerY'), ph / 2);
      canvas.save();
      Path window = Path();
      if (cx > 0 || cy > 0) {
        window.addRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(px, py, pw, ph),
            topLeft: Radius.elliptical(cx, cy),
            topRight: Radius.elliptical(cx, cy),
            bottomLeft: Radius.elliptical(cx, cy),
            bottomRight: Radius.elliptical(cx, cy),
          ),
        );
      } else {
        window.addRect(Rect.fromLTWH(px, py, pw, ph));
      }

      // 批注修复（图层顺序）：窗口内压在照片之上的边框装饰（如左上角胶带）要从
      // 窗口路径里**挖掉** —— 照片不覆盖装饰，素材里的胶带就显示在照片之上。
      // 比「补画一层边框」更精确：装饰保持素材原像素、边缘无接缝。
      final occ = plan['occluderPolygon'];
      if (occ is List && occ.length >= 3) {
        final occPath = Path()
          ..addPolygon([
            for (final p in occ)
              Offset(
                ((p as Map)['x'] as num).toDouble(),
                (p['y'] as num).toDouble(),
              ),
          ], true);
        window = Path.combine(PathOperation.difference, window, occPath);
      }
      canvas.clipPath(window);
      _drawWindowPhoto(canvas, px, py, pw, ph);
      canvas.restore();
      return;
    }

    if (plan['layoutMode'] == 'float') {
      // 悬浮款：窗口固定，窗内 cover 居中裁切 + 可拖动选位
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(px, py, pw, ph));
      _drawWindowPhoto(canvas, px, py, pw, ph);
      canvas.restore();
      return;
    }

    // fixed / bands：**按 cover 比例裁切**贴入窗口。
    //
    // ⚠️ 这里曾经写成「直接 drawImageRect 拉伸填满」—— 错的。
    // 源实现 `drawArtFramePhoto` 的常规路径（import.js 1166-1177）是：
    //   fit = max(photoWidth/visibleWidth, photoHeight/visibleHeight)
    //   再按 fit 放大、居中裁掉溢出部分（panX/panY 调偏移）。
    // 原因：**窗口比例不等于照片比例**——
    //   · bands 款的窗口就是「照片可见尺寸」，fit 恒为 1，两种写法恰好等价
    //     （所以只测 bands 发现不了）；
    //   · fixed 款的窗口是**素材自带的窗口**（如 pol4-white-write 为 0.652），
    //     与照片比例差得远，直接贴入会把照片拉伸变形。
    // 实测多款 fit 落在 1.06–2.09，故 fixed 款此前是**肉眼可见的变形**。
    // 独立审计（Codex）指出此点，已对照源实现核实并修正。
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(px, py, pw, ph));
    _drawWindowPhoto(canvas, px, py, pw, ph);
    canvas.restore();
  }

  /// **窗口内**照片：转写自源实现 `drawArtFramePhoto` 的常规路径
  /// （import.js 1166-1177）。
  ///
  /// ⚠️ 别和下面那个 [\_drawPhotoCover] 混用 —— 源实现有**两套** cover 公式：
  /// - 窗口内照片（本函数）：`translate(photoX - cropOffset) → scale(fit) → drawImage`
  /// - 悬浮款背景（[\_drawPhotoCover]）：`translate(中心) → scale(fit) → translate(-srcW/2 + cropX)`
  ///
  /// 两者并**不等价**（差一个 (fit+1) 因子）。我最初把背景那套用到了窗口上，
  /// 结果裁切偏到右侧：实测「居中白方块」跑到窗口右缘并被切掉一半。
  /// 修复后两端各归其位 —— 这是独立审计 + 像素测量一起定位出来的。
  void _drawWindowPhoto(
    Canvas canvas,
    double px,
    double py,
    double pw,
    double ph,
  ) {
    final img = photo;
    if (img == null) return;
    final srcW = _d('visibleWidth', img.width.toDouble());
    final srcH = _d('visibleHeight', img.height.toDouble());
    if (srcW <= 0 || srcH <= 0) return;

    final fit = math.max(pw / srcW, ph / srcH);
    final overflowX = srcW - pw / fit;
    final overflowY = srcH - ph / fit;
    final cropOffsetX = overflowX / 2 * (1 - 2 * _d('panX'));
    final cropOffsetY = overflowY / 2 * (1 - 2 * _d('panY'));

    canvas.save();
    canvas.translate(px - cropOffsetX, py - cropOffsetY);
    canvas.scale(fit, fit);
    canvas.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      Rect.fromLTWH(0, 0, srcW, srcH),
      Paint()..filterQuality = FilterQuality.high,
    );
    canvas.restore();
  }

  /// 按 cover 比例把照片铺进目标矩形（**悬浮款背景专用**）。
  ///
  /// 转写自源实现 `drawPhotoCoverRect`。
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
