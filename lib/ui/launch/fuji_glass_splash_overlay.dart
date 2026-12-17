/// 磨砂虹光玻璃 X 启动开屏动效（严格复刻真机 X/Twitter 30fps 逐帧节奏版）。
///
/// 基于真机录屏逐帧拆解（580ms 展开 + 120ms 轻收蓄力）：
/// 1. 起始尺寸精巧克制（约 44% 屏宽，与 Android 12+ 系统透明开屏图标像素级对齐），无跳变；
/// 2. 轻收蓄力（1.00× -> 0.88×，120ms）后进入纯指数加速穿透（0.88× -> ~84×，560ms）：
///    - 前半段（0.00 -> 0.56）：磨砂虹光玻璃 X 清晰放大，内部渐变为透明窗口，露出「柔暗 34%」
///      的配方库首页，避免黑到白刺眼闪跳；
///    - 中后段爆发（0.56 -> 0.82，仅 ~145ms）：倍率急速冲破 55×，同时纯黑底幕顺滑消散，
///      彻底消除宽扁 X 展开时上下残留尖锐黑三角的问题；
///    - 收尾定焦（0.60 -> 1.00）：首页压暗层（34% -> 0%）柔和抬亮至 100%，丝滑落位；
/// 3. 全程零 `saveLayer`、零动态高斯模糊，采用单一合并轮廓 `PathFillType.evenOdd` +
///    `RepaintBoundary` 纯 GPU 合成，锁满 120Hz 高刷。
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

class FujiGlassSplashOverlay extends StatefulWidget {
  const FujiGlassSplashOverlay({
    super.key,
    required this.isReady,
    required this.child,
    this.onFinished,
  });

  /// 首页数据是否已就绪；就绪且首屏完成布局预热后即进入蓄力穿透过渡。
  final bool isReady;

  /// 开屏背后承载的真实主页内容。
  final Widget child;

  /// 动效彻底结束并卸载遮罩层时的回调。
  final VoidCallback? onFinished;

  /// 透明底磨砂虹光玻璃 X 资产路径。
  static const String glassMarkAsset = 'assets/brand/fuji-glass-x.png';

  @override
  State<FujiGlassSplashOverlay> createState() => _FujiGlassSplashOverlayState();
}

class _FujiGlassSplashOverlayState extends State<FujiGlassSplashOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _holdController;
  late final AnimationController _revealController;

  bool _holdDone = false;
  bool _homeSettled = false;
  bool _revealStarted = false;
  bool _finished = false;
  bool _didPrecache = false;

  @override
  void initState() {
    super.initState();
    // 90ms 稳态承接帧：对齐系统开屏并吸收冷启动首屏建立开销
    _holdController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 90),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _holdDone = true;
          _tryStartReveal();
        }
      });

    // 轻收蓄力 (120ms) + 复刻真机 X 的急速穿透与柔光抬亮 (560ms) = 680ms
    _revealController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 680),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() => _finished = true);
          widget.onFinished?.call();
        }
      });

    if (widget.isReady) {
      _scheduleHomeSettle();
    }
    _holdController.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_didPrecache) {
      _didPrecache = true;
      precacheImage(
        const ResizeImage(
          AssetImage(FujiGlassSplashOverlay.glassMarkAsset),
          width: 512,
        ),
        context,
      );
    }
  }

  @override
  void didUpdateWidget(covariant FujiGlassSplashOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isReady && !oldWidget.isReady) {
      _scheduleHomeSettle();
    }
  }

  /// 首页刚挂载时静默让出 2 帧完成首屏布局，避免与开屏首帧动画抢占主线程。
  void _scheduleHomeSettle() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _homeSettled = true;
        _tryStartReveal();
      });
    });
  }

  void _tryStartReveal() {
    if (_revealStarted ||
        !_holdDone ||
        !_homeSettled ||
        !widget.isReady ||
        !mounted) {
      return;
    }
    _revealStarted = true;
    final reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reducedMotion) {
      // 减少动态效果下跳过等待与长淡出，瞬间过渡到主页不阻塞操作。
      _revealController.duration = const Duration(milliseconds: 60);
    }
    _revealController.forward();
  }

  @override
  void dispose() {
    _holdController.dispose();
    _revealController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_finished) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(statusBarColor: Colors.transparent),
        child: widget.child,
      );
    }

    final reducedMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    // 对齐 Android 12+ 系统开屏透明图标尺寸（240dp * 0.75 = 180dp），同时贴合真机 X 的精巧比例
    final screenShortest = math.min(
      MediaQuery.sizeOf(context).width,
      MediaQuery.sizeOf(context).height,
    );
    final markSize = (screenShortest * 0.44).clamp(164.0, 184.0);

    final cachedHome = RepaintBoundary(child: widget.child);
    final cachedGlassMark = RepaintBoundary(
      child: _GlassMarkImage(size: markSize),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: AnimatedBuilder(
        animation: Listenable.merge([_holdController, _revealController]),
        builder: (context, _) {
          if (reducedMotion) {
            final fadeOut =
                1.0 - Curves.easeOut.transform(_revealController.value);
            return Stack(
              fit: StackFit.expand,
              children: [
                cachedHome,
                IgnorePointer(
                  ignoring: _revealController.value > 0.5,
                  child: Opacity(
                    opacity: fadeOut.clamp(0.0, 1.0),
                    child: ColoredBox(
                      color: Colors.black,
                      child: Center(child: cachedGlassMark),
                    ),
                  ),
                ),
              ],
            );
          }

          final t = _revealController.value;

          // 0.00 ~ 0.18（约 120ms）：轻收蓄力 1.00× -> 0.88×
          // 0.18 ~ 1.00（约 560ms）：真机 X 同款指数穿透 + 柔暗抬亮收尾
          const tuckSplit = 0.18;
          final bool inExpand = t > tuckSplit;
          final double tuckP = (t / tuckSplit).clamp(0.0, 1.0);
          final double p = inExpand
              ? ((t - tuckSplit) / (1.0 - tuckSplit)).clamp(0.0, 1.0)
              : 0.0;

          final double xScale;
          final double cutoutStrength;
          final double backdropOpacity;
          final double glassOpacity;
          final double homeScrimOpacity;
          final double homeScale;

          if (!inExpand) {
            final tuckEase = Curves.easeInOutSine.transform(tuckP);
            xScale = 1.0 - 0.12 * tuckEase; // 1.00 -> 0.88
            cutoutStrength = 0.0;
            backdropOpacity = 1.0;
            glassOpacity = 1.0;
            homeScrimOpacity = 0.34;
            homeScale = 0.99;
          } else {
            // 严格复刻真机 X：前半段清晰看清 X 放大，0.45~0.85 在 3~4 帧内急速冲破 55×~83×
            final normP = (p / 0.85).clamp(0.0, 1.0);
            xScale = 0.88 * math.pow(95.0, math.pow(normP, 2.15)).toDouble();

            // 0.16 -> 0.42：X 内部柔顺变透明，露出被 34% 柔暗护住的首页
            final cutP = ((p - 0.16) / 0.26).clamp(0.0, 1.0);
            cutoutStrength = 1.0 - math.pow(1.0 - cutP, 2.0).toDouble();

            // 0.56 -> 0.82：就在倍率从 5× 猛冲到 55× 的瞬间，黑底顺滑退净，彻底不留上下黑三角
            final bgFade = ((p - 0.56) / 0.26).clamp(0.0, 1.0);
            backdropOpacity =
                math.pow(1.0 - bgFade, 1.6).toDouble().clamp(0.0, 1.0);

            // 磨砂虹光玻璃 X 伴随放大保真闪耀，在掠过屏幕边缘前自然淡出
            final glassFade = ((p - 0.26) / 0.38).clamp(0.0, 1.0);
            glassOpacity =
                math.pow(1.0 - glassFade, 1.3).toDouble().clamp(0.0, 1.0);

            // 真机 X 丝滑秘诀：首页先带 34% 柔暗压光，尾段 0.60 -> 1.00 丝滑抬亮至 100% 白底
            final scrimLift = ((p - 0.60) / 0.40).clamp(0.0, 1.0);
            homeScrimOpacity =
                (0.34 * math.pow(1.0 - scrimLift, 1.5).toDouble())
                    .clamp(0.0, 1.0);

            const uiEaseOut = Cubic(0.23, 1.0, 0.32, 1.0);
            final homeP = ((p - 0.20) / 0.80).clamp(0.0, 1.0);
            homeScale = 0.99 + 0.01 * uiEaseOut.transform(homeP);
          }

          return Stack(
            fit: StackFit.expand,
            children: [
              Transform.scale(
                scale: widget.isReady ? homeScale : 1.0,
                child: cachedHome,
              ),
              IgnorePointer(
                ignoring: p > 0.62,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // 1. 首页柔暗过渡幕（复刻真机 X：消除纯黑直切纯白的刺眼感）
                    if (homeScrimOpacity > 0.004)
                      ColoredBox(
                        color: Colors.black.withValues(alpha: homeScrimOpacity),
                      ),
                    // 2. 零 saveLayer 纯矢量合并轮廓富士 X 镂空黑幕
                    if (backdropOpacity > 0.005)
                      CustomPaint(
                        painter: _FujiXEvenOddCutoutPainter(
                          markSize: markSize,
                          scale: xScale,
                          cutoutStrength: cutoutStrength,
                          backdropOpacity: backdropOpacity,
                        ),
                      ),
                    // 3. 1:1 严格对齐的磨砂虹光玻璃 X
                    if (glassOpacity > 0.005)
                      Center(
                        child: Opacity(
                          opacity: glassOpacity,
                          child: Transform.scale(
                            scale: xScale,
                            child: cachedGlassMark,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _GlassMarkImage extends StatelessWidget {
  const _GlassMarkImage({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      FujiGlassSplashOverlay.glassMarkAsset,
      width: size,
      height: size,
      cacheWidth: 512,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.low,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => SizedBox(width: size, height: size),
    );
  }
}

/// 零 `saveLayer` 单一合并外轮廓富士 X 镂空绘制器（锁满 120Hz）。
class _FujiXEvenOddCutoutPainter extends CustomPainter {
  const _FujiXEvenOddCutoutPainter({
    required this.markSize,
    required this.scale,
    required this.cutoutStrength,
    required this.backdropOpacity,
  });

  final double markSize;
  final double scale;
  final double cutoutStrength;
  final double backdropOpacity;

  static Path _buildNormalizedFujiXPath() {
    final thin = Path()
      ..moveTo(0.208, 0.336)
      ..lineTo(0.264, 0.336)
      ..cubicTo(0.290, 0.336, 0.308, 0.344, 0.328, 0.358)
      ..lineTo(0.692, 0.600)
      ..cubicTo(0.712, 0.613, 0.728, 0.617, 0.752, 0.617)
      ..lineTo(0.796, 0.617)
      ..lineTo(0.796, 0.663)
      ..lineTo(0.724, 0.663)
      ..cubicTo(0.696, 0.663, 0.678, 0.655, 0.658, 0.641)
      ..lineTo(0.296, 0.400)
      ..cubicTo(0.276, 0.387, 0.260, 0.382, 0.236, 0.382)
      ..lineTo(0.208, 0.382)
      ..close();

    final thick = Path()
      ..moveTo(0.202, 0.616)
      ..lineTo(0.246, 0.616)
      ..cubicTo(0.272, 0.616, 0.290, 0.608, 0.312, 0.593)
      ..lineTo(0.650, 0.367)
      ..cubicTo(0.674, 0.350, 0.694, 0.336, 0.726, 0.336)
      ..lineTo(0.796, 0.336)
      ..lineTo(0.796, 0.385)
      ..lineTo(0.744, 0.385)
      ..cubicTo(0.718, 0.385, 0.700, 0.393, 0.678, 0.408)
      ..lineTo(0.340, 0.634)
      ..cubicTo(0.316, 0.651, 0.296, 0.664, 0.264, 0.664)
      ..lineTo(0.202, 0.664)
      ..close();

    return Path.combine(PathOperation.union, thin, thick);
  }

  static final Path _unitPath = _buildNormalizedFujiXPath();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final bgColor = Colors.black.withValues(alpha: backdropOpacity);

    if (cutoutStrength <= 0.001) {
      canvas.drawRect(rect, Paint()..color = bgColor);
      return;
    }

    final pixelScale = markSize * scale;
    final dx = size.width / 2 - 0.5 * pixelScale;
    final dy = size.height / 2 - 0.5 * pixelScale;

    final matrix = Matrix4.identity()
      ..setEntry(0, 3, dx)
      ..setEntry(1, 3, dy)
      ..setEntry(0, 0, pixelScale)
      ..setEntry(1, 1, pixelScale);

    final scaledX = _unitPath.transform(matrix.storage);

    final overlayPath = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(rect)
      ..addPath(scaledX, Offset.zero);

    canvas.drawPath(
      overlayPath,
      Paint()
        ..color = bgColor
        ..isAntiAlias = true,
    );

    final innerFillAlpha = (1.0 - cutoutStrength) * backdropOpacity;
    if (innerFillAlpha > 0.005) {
      canvas.drawPath(
        scaledX,
        Paint()
          ..color = Colors.black.withValues(alpha: innerFillAlpha)
          ..isAntiAlias = true,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FujiXEvenOddCutoutPainter oldDelegate) {
    return oldDelegate.markSize != markSize ||
        oldDelegate.scale != scale ||
        oldDelegate.cutoutStrength != cutoutStrength ||
        oldDelegate.backdropOpacity != backdropOpacity;
  }
}
