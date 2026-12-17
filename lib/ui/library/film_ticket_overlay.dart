/// 缩略图原位直出「iPhone 玻璃质感胶片票根」等比放大弹层（120Hz 零重排优化版）。
///
/// 严格落实用户要求与 `animation-performance` / `interrupt-ui` 规范：
/// 1. 从第 0 毫秒起即为完整的胶片票根（带左右半圆撕口、虚线齿孔、标题与编号），
///    全程不改变组件尺寸与内部排版，仅靠单层纯 GPU `Transform.translate + Transform.scale`
///    从缩略图原位等比放大到屏幕中央，彻底消除“先出图片再突变票根”的割裂感；
/// 2. 全层仅保留 1 层轻度背景毛玻璃（sigma <= 14），消除嵌套 BackdropFilter 掉帧；
/// 3. 关闭动画一开始即放行底层触摸（可中断），下拉未达阈值时丝滑回弹；
/// 4. 支持在票根内左右滑看同组其余样片，底部晚半拍（+140ms）弹簧弹出：左爱心 / 中导入 / 右收藏。
library;

import 'dart:math' as math;
import 'dart:ui' show ImageFilter, Rect, lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/cloud_images.dart';
import '../../core/models.dart';
import '../../core/recipe_repository.dart';
import '../app_motion.dart';
import '../app_scope.dart';
import '../app_theme.dart';
import '../detail/recipe_detail_page.dart';
import '../sample_image.dart';
import '../typec/import_page.dart' as typec;

/// 内存态点赞集合（与本地持久化「收藏」独立，对应左侧爱心按钮）。
final Set<String> _likedRecipeIds = <String>{};

/// 从指定缩略图在屏幕中的 [sourceRect] 直接以完整玻璃胶片票根形态原位等比放大。
Future<void> showFilmTicketExpand({
  required BuildContext context,
  required RecipeRepository repository,
  required RecipeLite recipe,
  required int displayNumber,
  required Rect sourceRect,
}) {
  return Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: false,
      transitionDuration: AppMotion.expand,
      reverseTransitionDuration: AppMotion.collapse,
      pageBuilder: (routeContext, animation, secondaryAnimation) =>
          _FilmTicketExpandModal(
        repository: repository,
        recipe: recipe,
        displayNumber: displayNumber,
        sourceRect: sourceRect,
        routeAnimation: animation,
      ),
    ),
  );
}

class _FilmTicketExpandModal extends StatefulWidget {
  const _FilmTicketExpandModal({
    required this.repository,
    required this.recipe,
    required this.displayNumber,
    required this.sourceRect,
    required this.routeAnimation,
  });

  final RecipeRepository repository;
  final RecipeLite recipe;
  final int displayNumber;
  final Rect sourceRect;
  final Animation<double> routeAnimation;

  @override
  State<_FilmTicketExpandModal> createState() => _FilmTicketExpandModalState();
}

class _FilmTicketExpandModalState extends State<_FilmTicketExpandModal>
    with TickerProviderStateMixin {
  Recipe? _fullRecipe;
  late List<String> _imageUrls;
  late final PageController _pageController;
  int _currentPage = 0;

  late bool _liked;
  late final AnimationController _heartController;
  late final AnimationController _importPulseController;
  late final AnimationController _dragResetController;
  bool _importing = false;

  // 下拉手势位移及丝滑回弹起点
  double _dragOffsetY = 0.0;
  double _dragResetStartY = 0.0;

  @override
  void initState() {
    super.initState();
    _liked = _likedRecipeIds.contains(widget.recipe.id);
    final cover = cloudImageUrl(widget.recipe.coverRel);
    _imageUrls = cover.isEmpty ? const [] : [cover];
    _pageController = PageController();

    _heartController = AnimationController(
      vsync: this,
      duration: AppMotion.normal,
    );
    _importPulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
    _dragResetController = AnimationController(
      vsync: this,
      duration: AppMotion.normal,
    )..addListener(() {
        if (!mounted) return;
        final ease = AppMotion.easeOut.transform(_dragResetController.value);
        setState(() {
          _dragOffsetY = lerpDouble(_dragResetStartY, 0.0, ease)!;
        });
      });

    _loadFullRecipe();
  }

  Future<void> _loadFullRecipe() async {
    try {
      final full = await widget.repository.findFullById(widget.recipe.id);
      if (!mounted || full == null) return;
      final urls = <String>[];
      final seen = <String>{};
      for (final rel in full.images) {
        final u = cloudImageUrl(rel);
        if (u.isNotEmpty && seen.add(u)) {
          urls.add(u);
        }
      }
      final cover = cloudImageUrl(widget.recipe.coverRel);
      if (urls.isEmpty && cover.isNotEmpty) {
        urls.add(cover);
      }
      setState(() {
        _fullRecipe = full;
        if (urls.isNotEmpty) {
          _imageUrls = urls;
        }
      });
    } catch (_) {
      // 详情预加载失败不影响封面票根展示
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    _heartController.dispose();
    _importPulseController.dispose();
    _dragResetController.dispose();
    super.dispose();
  }

  void _toggleLike() {
    HapticFeedback.lightImpact();
    setState(() {
      _liked = !_liked;
      if (_liked) {
        _likedRecipeIds.add(widget.recipe.id);
      } else {
        _likedRecipeIds.remove(widget.recipe.id);
      }
    });
    if (!MediaQuery.disableAnimationsOf(context)) {
      _heartController.forward(from: 0);
    }
  }

  Future<void> _toggleFavorite(BuildContext messengerContext) async {
    final scope = AppScope.maybeOf(context);
    if (scope == null) return;
    HapticFeedback.selectionClick();
    final rawEntry = scope.favorites.entries
        .where((e) => e['id'] == widget.recipe.id)
        .firstOrNull;
    try {
      final added = await scope.favorites.toggle(widget.recipe);
      if (!mounted || !messengerContext.mounted) return;
      if (!added) {
        ScaffoldMessenger.of(messengerContext)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('已取消收藏「${widget.recipe.titleZh}」'),
              duration: const Duration(seconds: 3),
              action: SnackBarAction(
                label: '撤销',
                onPressed: () {
                  if (rawEntry != null) {
                    scope.favorites.restoreEntry(rawEntry);
                  } else {
                    scope.favorites.toggle(widget.recipe);
                  }
                },
              ),
            ),
          );
      }
    } catch (_) {
      if (!mounted || !messengerContext.mounted) return;
      ScaffoldMessenger.of(messengerContext)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('收藏状态保存失败，请稍后重试')),
        );
    }
  }

  Future<void> _triggerImport() async {
    if (_importing) return;
    HapticFeedback.mediumImpact();
    setState(() => _importing = true);

    final fullFuture = _fullRecipe != null
        ? Future<Recipe?>.value(_fullRecipe)
        : widget.repository.findFullById(widget.recipe.id);

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (!reduceMotion) {
      await _importPulseController.forward(from: 0);
    }

    final full = await fullFuture;
    if (!mounted) return;
    setState(() => _importing = false);
    _importPulseController.reset();

    if (full == null) {
      _openDetail();
      return;
    }

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => typec.ImportPage(recipe: full),
      ),
    );
  }

  void _openDetail() {
    HapticFeedback.selectionClick();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RecipeDetailPage(
          repository: widget.repository,
          recipeId: widget.recipe.id,
        ),
      ),
    );
  }

  void _dismiss() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  void _springBackDrag() {
    _dragResetStartY = _dragOffsetY;
    _dragResetController.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final screen = media.size;
    final reduceMotion = media.disableAnimations;

    // 票根固定最终几何尺寸：从第 0 帧即以完整票根布局渲染，动画全程仅做纯 GPU 位移与等比缩放。
    // 横屏/矮窗下先确定安全上界，避免 clamp(min, max) 因 max < min 抛出 RangeError。
    final cardWidth = math.min(344.0, math.max(220.0, screen.width - 42));
    final maxPhotoHeight = math.max(120.0, screen.height * 0.46);
    final minPhotoHeight = math.min(250.0, maxPhotoHeight);
    final photoHeight = (cardWidth * 1.12).clamp(minPhotoHeight, maxPhotoHeight);
    const tearHeight = 24.0;
    const footerHeight = 84.0;
    final cardHeight = 12 + photoHeight + tearHeight + footerHeight;

    final targetCenter = Offset(
      screen.width / 2,
      media.padding.top +
          math.max(
            cardHeight / 2 + 24,
            (screen.height - media.padding.top - media.padding.bottom - 88) / 2,
          ),
    );
    final targetTopLeft = Offset(
      targetCenter.dx - cardWidth / 2,
      targetCenter.dy - cardHeight / 2,
    );

    // 起始缩放比例对齐点击的那张缩略图宽度，起手即是精致的迷你票根
    final startScale =
        (widget.sourceRect.width / cardWidth).clamp(0.24, 0.65);
    final deltaOffset = widget.sourceRect.center - targetCenter;

    final favorites = AppScope.maybeOf(context)?.favorites;

    // 预构造固定尺寸的完整票根子树，并隔离在 RepaintBoundary 中，120Hz 缩放零重排零重绘
    final ticketCard = RepaintBoundary(
      child: SizedBox(
        width: cardWidth,
        height: cardHeight,
        child: _buildCompleteGlassTicket(
          cardWidth: cardWidth,
          photoHeight: photoHeight,
        ),
      ),
    );

    return AnimatedBuilder(
      animation: widget.routeAnimation,
      builder: (context, _) {
        final rawT = widget.routeAnimation.value;
        final isClosing =
            widget.routeAnimation.status == AnimationStatus.reverse;

        // 主体采用统一的 AppMotion 减速曲线，收起时同样对称跟手
        final expandT = reduceMotion
            ? rawT
            : (isClosing
                ? AppMotion.easeInOut.transform(rawT)
                : AppMotion.easeOut.transform(rawT));

        final dragRatio = (_dragOffsetY.abs() / 240.0).clamp(0.0, 1.0);
        final backdropT = (expandT * (1.0 - dragRatio * 0.72)).clamp(0.0, 1.0);

        // 纯 GPU 矩阵：从缩略图原位（startScale）直接等比放大到中央（1.00×）
        // 关闭时把下拉偏移按 expandT 线性归零，确保卡片精确落回原缩略图，不错位不跳变。
        final currentScale =
            lerpDouble(startScale, 1.0, expandT)! * (1.0 - dragRatio * 0.06);
        final currentTranslate = Offset(
          deltaOffset.dx * (1.0 - expandT),
          deltaOffset.dy * (1.0 - expandT) + _dragOffsetY * expandT,
        );
        // 极短前 14% 快速融现（避免首帧生硬闪现，同时立刻呈现完整票根）
        final ticketOpacity = (rawT / 0.14).clamp(0.0, 1.0);

        // 底部三颗按钮比票根晚半拍（约 +120ms）柔和弹出
        final buttonsRaw = ((rawT - 0.36) / 0.64).clamp(0.0, 1.0);
        final buttonsEase = reduceMotion
            ? buttonsRaw
            : AppMotion.gentleSpring.transform(buttonsRaw);
        final buttonsOpacity =
            (buttonsRaw * (1.0 - dragRatio * 1.4)).clamp(0.0, 1.0);

        // 单层轻度背景毛玻璃（sigma <= 14，遵循 animation-performance 120Hz 预算）
        final blurSigma = reduceMotion ? 0.0 : 14.0 * backdropT;
        final palette = AppColors.of(context);

        return IgnorePointer(
          // interrupt-ui 规范：开始关闭时立刻放行底层照片墙触摸，不阻塞连续点图
          ignoring: isClosing,
          child: ScaffoldMessenger(
            child: Scaffold(
              backgroundColor: Colors.transparent,
              resizeToAvoidBottomInset: false,
              body: Builder(
                builder: (scaffoldContext) => Stack(
                  fit: StackFit.expand,
                  children: [
                // 1. 单层通透毛玻璃背景幕
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _dismiss,
                  child: blurSigma > 0.4
                      ? BackdropFilter(
                          filter: ImageFilter.blur(
                            sigmaX: blurSigma,
                            sigmaY: blurSigma,
                          ),
                          child: ColoredBox(
                            color: palette.scrim.withValues(
                              alpha: (palette.isDark ? 0.80 : 0.76) * backdropT,
                            ),
                          ),
                        )
                      : ColoredBox(
                          color: palette.scrim.withValues(
                            alpha: (palette.isDark ? 0.86 : 0.80) * backdropT,
                          ),
                        ),
                ),

                // 2. 顶部极简轻提示（多图时仍常驻「完整参数」入口，不藏重要操作）
                Positioned(
                  top: media.padding.top + 10,
                  left: 20,
                  right: 20,
                  child: Opacity(
                    opacity: buttonsOpacity,
                    child: Row(
                      children: [
                        _GlassChipPill(
                          onTap: _dismiss,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.close_rounded,
                                size: 15,
                                color: palette.ink,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '收起',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: palette.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        if (_imageUrls.length > 1) ...[
                          _GlassChipPill(
                            child: AnimatedCountText(
                              '${_currentPage + 1} / ${_imageUrls.length}',
                              alignment: Alignment.center,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: palette.muted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        _GlassChipPill(
                          onTap: _openDetail,
                          child: Text(
                            '完整参数 ↗',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: palette.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // 3. 首帧即完整票根 · 纯 GPU 位移与等比放大
                Positioned(
                  left: targetTopLeft.dx,
                  top: targetTopLeft.dy,
                  width: cardWidth,
                  height: cardHeight,
                  child: GestureDetector(
                    onVerticalDragStart: (_) {
                      if (_dragResetController.isAnimating) {
                        _dragResetController.stop();
                      }
                    },
                    onVerticalDragUpdate: (details) {
                      setState(() {
                        _dragOffsetY = (_dragOffsetY + details.delta.dy)
                            .clamp(-90.0, 260.0);
                      });
                    },
                    onVerticalDragEnd: (details) {
                      if (_dragOffsetY > 90 ||
                          (details.primaryVelocity ?? 0) > 600) {
                        _dismiss();
                      } else {
                        _springBackDrag();
                      }
                    },
                    onVerticalDragCancel: _springBackDrag,
                    child: Opacity(
                      opacity: ticketOpacity,
                      child: Transform.translate(
                        offset: currentTranslate,
                        child: Transform.scale(
                          scale: currentScale,
                          child: ticketCard,
                        ),
                      ),
                    ),
                  ),
                ),

                // 4. 晚半拍弹出的底部三颗按钮：左=爱心，中=导入，右=收藏
                Positioned(
                  left: 24,
                  right: 24,
                  top: targetTopLeft.dy + cardHeight + 22 + _dragOffsetY * 0.45,
                  child: IgnorePointer(
                    ignoring: buttonsRaw < 0.4,
                    child: Opacity(
                      opacity: buttonsOpacity,
                      child: Transform.translate(
                        offset: Offset(0, 20 * (1.0 - buttonsEase)),
                        child: Transform.scale(
                          scale: 0.90 + 0.10 * buttonsEase,
                          child: favorites == null
                              ? _buildActionRow(
                                  scaffoldContext,
                                  isFavorite: false,
                                )
                              : ListenableBuilder(
                                  listenable: favorites,
                                  builder: (_, _) => _buildActionRow(
                                    scaffoldContext,
                                    isFavorite: favorites.isFavorite(
                                      widget.recipe.id,
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildCompleteGlassTicket({
    required double cardWidth,
    required double photoHeight,
  }) {
    const radius = 26.0;
    const notchR = 11.0;
    final tearY = 12 + photoHeight + 12;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final decodeW = (cardWidth * dpr).round().clamp(480, 960);
    final p = AppColors.of(context);

    return AnimatedBuilder(
      animation: _importPulseController,
      builder: (context, child) {
        final v = _importPulseController.value;
        final pulseScale = v == 0
            ? 1.0
            : (v < 0.35
                ? lerpDouble(1.0, 0.96, v / 0.35)!
                : lerpDouble(0.96, 1.015, (v - 0.35) / 0.65)!);
        return Transform.scale(scale: pulseScale, child: child);
      },
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: [
            BoxShadow(
              color: p.isDark
                  ? const Color(0x66000000)
                  : const Color(0x281A1D19),
              blurRadius: 36,
              offset: const Offset(0, 18),
            ),
            BoxShadow(
              color: p.accent.withValues(alpha: p.isDark ? 0.18 : 0.08),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipPath(
          clipper: _FilmTicketClipper(
            borderRadius: radius,
            tearY: tearY,
            notchRadius: notchR,
          ),
          child: CustomPaint(
            foregroundPainter: _TicketGlassRimPainter(
              borderRadius: radius,
              tearY: tearY,
              notchRadius: notchR,
              isDark: p.isDark,
            ),
            child: Container(
              decoration: BoxDecoration(
                // 高通透 iPhone 玻璃相纸渐变（零额外嵌套 BackdropFilter，120Hz 满帧）
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: p.isDark
                      ? [
                          const Color(0xFF232623).withValues(alpha: 0.95),
                          const Color(0xFF1A1C1A).withValues(alpha: 0.92),
                          const Color(0xFF202320).withValues(alpha: 0.94),
                        ]
                      : [
                          Colors.white.withValues(alpha: 0.94),
                          const Color(0xFFF4F6F3).withValues(alpha: 0.86),
                          Colors.white.withValues(alpha: 0.92),
                        ],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 样片画框（支持左右滑看同组其余样片）
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                    child: SizedBox(
                      height: photoHeight,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _buildSwipeablePhotos(decodeWidth: decodeW),
                            if (_imageUrls.length > 1)
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 12,
                                child: Center(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.black.withValues(alpha: 0.34),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        for (var i = 0;
                                            i < _imageUrls.length;
                                            i++)
                                          AnimatedContainer(
                                            duration: AppMotion.duration(
                                              context,
                                              AppMotion.quick,
                                            ),
                                            curve: AppMotion.easeOut,
                                            margin: const EdgeInsets.symmetric(
                                              horizontal: 2.5,
                                            ),
                                            width: i == _currentPage ? 14 : 5,
                                            height: 5,
                                            decoration: BoxDecoration(
                                              color: Colors.white.withValues(
                                                alpha: i == _currentPage
                                                    ? 0.96
                                                    : 0.45,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(3),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // 虚线撕口齿孔
                  SizedBox(
                    height: 24,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: CustomPaint(
                        painter: _DashedLinePainter(
                          color: p.line.withValues(alpha: 0.95),
                        ),
                      ),
                    ),
                  ),
                  // 票根底部配方信息（点击看完整参数）
                  Expanded(
                    child: InkWell(
                      onTap: _openDetail,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    widget.recipe.titleZh,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: p.ink,
                                      fontSize: 20,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${widget.recipe.modelLabel}  ·  查看完整参数',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: p.muted,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  'NO.',
                                  style: TextStyle(
                                    color: p.muted,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 1.1,
                                  ),
                                ),
                                Text(
                                  widget.displayNumber
                                      .toString()
                                      .padLeft(2, '0'),
                                  style: TextStyle(
                                    color: p.accent,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    height: 1.05,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSwipeablePhotos({required int decodeWidth}) {
    if (_imageUrls.isEmpty) {
      return const ColoredBox(
        color: Color(0xFFE6E5DF),
        child: Center(
          child: Icon(Icons.image_outlined, color: AppColors.muted, size: 36),
        ),
      );
    }
    if (_imageUrls.length == 1) {
      return SampleImage(
        url: _imageUrls.first,
        fit: BoxFit.cover,
        cacheWidth: decodeWidth,
      );
    }
    return PageView.builder(
      key: const ValueKey('ticket-photo-pager'),
      controller: _pageController,
      physics: const BouncingScrollPhysics(),
      itemCount: _imageUrls.length,
      onPageChanged: (index) {
        HapticFeedback.selectionClick();
        setState(() => _currentPage = index);
      },
      itemBuilder: (context, index) {
        final photo = SampleImage(
          url: _imageUrls[index],
          fit: BoxFit.cover,
          cacheWidth: decodeWidth,
        );
        return AnimatedBuilder(
          animation: _pageController,
          child: photo,
          builder: (context, child) {
            final page = _pageController.hasClients
                ? (_pageController.page ?? _currentPage.toDouble())
                : _currentPage.toDouble();
            final delta = (page - index).clamp(-1.0, 1.0);
            final scale = 1.0 - delta.abs() * 0.045;
            final opacity = (1.0 - delta.abs() * 0.20).clamp(0.0, 1.0);
            return Transform.scale(
              scale: scale,
              child: Opacity(opacity: opacity, child: child),
            );
          },
        );
      },
    );
  }

  Widget _buildActionRow(
    BuildContext messengerContext, {
    required bool isFavorite,
  }) {
    final p = AppColors.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        // 左侧：爱心
        AnimatedBuilder(
          animation: _heartController,
          builder: (context, child) {
            final t = _heartController.value;
            final pop = t == 0 ? 1.0 : 1.0 + 0.20 * math.sin(t * math.pi);
            return Transform.scale(scale: pop, child: child);
          },
          child: _GlassCircleAction(
            key: const ValueKey('ticket-like-button'),
            tooltip: _liked ? '取消喜欢' : '喜欢',
            onTap: _toggleLike,
            child: AnimatedIconSwap(
              child: Icon(
                _liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                key: ValueKey(_liked),
                size: 23,
                color: _liked ? const Color(0xFFE04B4B) : p.ink,
              ),
            ),
          ),
        ),
        const SizedBox(width: 18),
        // 中间：导入（带专属光脉冲动效）
        _GlassImportButton(
          key: const ValueKey('ticket-import-button'),
          importing: _importing,
          pulseAnimation: _importPulseController,
          onTap: _triggerImport,
        ),
        const SizedBox(width: 18),
        // 右侧：收藏（同步真实 FavoritesRepository）
        _GlassCircleAction(
          key: const ValueKey('ticket-favorite-button'),
          tooltip: isFavorite ? '取消收藏' : '收藏配方',
          onTap: () => _toggleFavorite(messengerContext),
          child: AnimatedIconSwap(
            child: Icon(
              isFavorite
                  ? Icons.bookmark_rounded
                  : Icons.bookmark_outline_rounded,
              key: ValueKey(isFavorite),
              size: 23,
              color: isFavorite ? p.accent : p.ink,
            ),
          ),
        ),
      ],
    );
  }
}

class _GlassChipPill extends StatelessWidget {
  const _GlassChipPill({required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    final content = Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
      decoration: BoxDecoration(
        color: p.glassTint.withValues(alpha: p.isDark ? 0.86 : 0.88),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: p.glassBorder.withValues(alpha: p.isDark ? 0.45 : 0.96),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: p.isDark ? 0.32 : 0.09),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
    if (onTap == null) return content;
    return TactilePress(
      scale: AppMotion.compactPressScale,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Center(child: content),
        ),
      ),
    );
  }
}

class _GlassCircleAction extends StatelessWidget {
  const _GlassCircleAction({
    super.key,
    required this.tooltip,
    required this.onTap,
    required this.child,
  });

  final String tooltip;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    return Tooltip(
      message: tooltip,
      child: TactilePress(
        scale: AppMotion.compactPressScale,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: p.isDark
                    ? [
                        const Color(0xFF2B2F2B).withValues(alpha: 0.96),
                        const Color(0xFF1F221F).withValues(alpha: 0.90),
                      ]
                    : [
                        Colors.white.withValues(alpha: 0.96),
                        const Color(0xFFF3F4F0).withValues(alpha: 0.88),
                      ],
              ),
              border: Border.all(
                color: p.glassBorder.withValues(alpha: p.isDark ? 0.45 : 0.98),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: p.isDark ? 0.42 : 0.12),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}

class _GlassImportButton extends StatelessWidget {
  const _GlassImportButton({
    super.key,
    required this.importing,
    required this.pulseAnimation,
    required this.onTap,
  });

  final bool importing;
  final Animation<double> pulseAnimation;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    return Tooltip(
      message: '导入到富士机身',
      child: TactilePress(
        scale: AppMotion.compactPressScale,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedBuilder(
            animation: pulseAnimation,
            builder: (context, child) {
              final v = pulseAnimation.value;
              final ringScale = 1.0 + v * 0.45;
              final ringAlpha = v == 0 ? 0.0 : (1.0 - v).clamp(0.0, 1.0) * 0.5;
              return Stack(
                alignment: Alignment.center,
                children: [
                  if (ringAlpha > 0.01)
                    Transform.scale(
                      scale: ringScale,
                      child: Container(
                        width: 126,
                        height: 54,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: p.accent.withValues(alpha: ringAlpha),
                            width: 2.2,
                          ),
                        ),
                      ),
                    ),
                  child!,
                ],
              );
            },
            child: Container(
              height: 54,
              padding: const EdgeInsets.symmetric(horizontal: 26),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: p.isDark
                      ? const [Color(0xFFF5F4EE), Color(0xFFE4E2DA)]
                      : const [Color(0xF0252824), Color(0xFA141614)],
                ),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.28),
                  width: 1.1,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x36141614),
                    blurRadius: 22,
                    offset: Offset(0, 10),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedIconSwap(
                    child: importing
                        ? SizedBox(
                            key: const ValueKey('importing'),
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: p.isDark ? AppColors.ink : Colors.white,
                            ),
                          )
                        : Icon(
                            Icons.usb_rounded,
                            key: const ValueKey('idle'),
                            size: 18,
                            color: p.isDark ? AppColors.ink : Colors.white,
                          ),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    '导入',
                    style: TextStyle(
                      color: p.isDark ? AppColors.ink : Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 带两侧半圆撕口的实体胶片票根裁剪器。
class _FilmTicketClipper extends CustomClipper<Path> {
  const _FilmTicketClipper({
    required this.borderRadius,
    required this.tearY,
    required this.notchRadius,
  });

  final double borderRadius;
  final double tearY;
  final double notchRadius;

  @override
  Path getClip(Size size) {
    final outer = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(borderRadius),
        ),
      );

    if (notchRadius <= 0.5 || tearY >= size.height - borderRadius) {
      return outer;
    }

    final notches = Path()
      ..addOval(Rect.fromCircle(center: Offset(0, tearY), radius: notchRadius))
      ..addOval(
        Rect.fromCircle(
          center: Offset(size.width, tearY),
          radius: notchRadius,
        ),
      );

    return Path.combine(PathOperation.difference, outer, notches);
  }

  @override
  bool shouldReclip(covariant _FilmTicketClipper oldClipper) {
    return oldClipper.borderRadius != borderRadius ||
        oldClipper.tearY != tearY ||
        oldClipper.notchRadius != notchRadius;
  }
}

/// iPhone 玻璃票根高光细描边（带撕口轮廓跟随）。
class _TicketGlassRimPainter extends CustomPainter {
  const _TicketGlassRimPainter({
    required this.borderRadius,
    required this.tearY,
    required this.notchRadius,
    required this.isDark,
  });

  final double borderRadius;
  final double tearY;
  final double notchRadius;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final clipper = _FilmTicketClipper(
      borderRadius: borderRadius,
      tearY: tearY,
      notchRadius: notchRadius,
    );
    final path = clipper.getClip(size);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? [
                Colors.white.withValues(alpha: 0.28),
                Colors.white.withValues(alpha: 0.08),
                const Color(0xFF56B892).withValues(alpha: 0.22),
              ]
            : [
                Colors.white.withValues(alpha: 0.96),
                Colors.white.withValues(alpha: 0.42),
                const Color(0xFFD6DDD9).withValues(alpha: 0.78),
              ],
      ).createShader(Offset.zero & size);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _TicketGlassRimPainter oldDelegate) {
    return oldDelegate.borderRadius != borderRadius ||
        oldDelegate.tearY != tearY ||
        oldDelegate.notchRadius != notchRadius ||
        oldDelegate.isDark != isDark;
  }
}

class _DashedLinePainter extends CustomPainter {
  const _DashedLinePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    const dashWidth = 5.0;
    const dashSpace = 4.5;
    double x = 0;
    final y = size.height / 2;
    while (x < size.width) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + dashWidth, size.width), y),
        paint,
      );
      x += dashWidth + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedLinePainter oldDelegate) =>
      oldDelegate.color != color;
}
