/// 沿用小程序首页的两页手动轮播：配方介绍 / 拍立得效果对比。
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app_theme.dart';

class LibraryHeroCarousel extends StatefulWidget {
  const LibraryHeroCarousel({
    super.key,
    required this.onExplore,
    required this.onCreatePhoto,
  });

  final VoidCallback onExplore;
  final VoidCallback onCreatePhoto;

  @override
  State<LibraryHeroCarousel> createState() => _LibraryHeroCarouselState();
}

class _LibraryHeroCarouselState extends State<LibraryHeroCarousel> {
  final _controller = PageController();
  int _page = 0;

  static const _eyebrow = 'FILM SIMULATION';
  static const _title = '富士胶片模拟\n让每一张照片都有故事';
  static const _description = '经典色彩 · 真实情感 · 属于你的影像风格';
  static const _eyebrowStyle = TextStyle(
    color: Colors.white,
    fontSize: 9,
    height: 1.4,
    fontWeight: FontWeight.w600,
    letterSpacing: 3,
  );
  static const _titleStyle = TextStyle(
    color: Colors.white,
    fontSize: 18,
    fontWeight: FontWeight.w800,
    height: 1.35,
  );
  static const _descriptionStyle = TextStyle(
    color: Colors.white,
    fontSize: 10,
    height: 1.5,
  );
  static const _comparisonLabelStyle = TextStyle(
    color: AppColors.muted,
    fontSize: 10.5,
    height: 1.4,
    fontWeight: FontWeight.w600,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scaler = MediaQuery.textScalerOf(context);
      double textHeight(String text, TextStyle style) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: Directionality.of(context),
          textScaler: scaler,
        )..layout(maxWidth: constraints.maxWidth - 36);
        final height = painter.height;
        painter.dispose();
        return height;
      }

      // 常规尺寸贴近原小程序 702×340；放大字号时让横幅随文案增高。
      final buttonHeight = math.max(48.0, scaler.scale(12) * 1.5 + 20);
      final contentHeight =
          36 +
          textHeight(_eyebrow, _eyebrowStyle) +
          10 +
          textHeight(_title, _titleStyle) +
          8 +
          textHeight(_description, _descriptionStyle) +
          12 +
          buttonHeight;
      final comparisonLabelHeight = textHeight('拍立得效果', _comparisonLabelStyle);
      // 两页共用高度，给对比照片、原生标签和按钮分别留位，翻页时列表不跳动。
      final photoContentHeight =
          28 + comparisonLabelHeight + 6 + 120 + 10 + buttonHeight;
      final height = math.max(
        constraints.maxWidth * 340 / 702,
        math.max(contentHeight, photoContentHeight),
      );
      final dotColor = _page == 0 ? Colors.white : AppColors.ink;
      return Semantics(
        container: true,
        label: '首页推荐，第 ${_page + 1} 页，共 2 页',
        child: Container(
          height: height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            boxShadow: const [
              BoxShadow(
                color: Color(0x20322A22),
                blurRadius: 24,
                offset: Offset(0, 12),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Stack(
              children: [
                PageView(
                  key: const ValueKey('library-hero-pages'),
                  controller: _controller,
                  onPageChanged: (page) => setState(() => _page = page),
                  children: [
                    _recipePage(buttonHeight),
                    _photoPage(buttonHeight, comparisonLabelHeight),
                  ],
                ),
                Positioned(
                  right: 14,
                  bottom: _page == 0 ? 14 : 14 + buttonHeight / 2 - 2.5,
                  child: ExcludeSemantics(
                    child: IgnorePointer(
                      child: Row(
                        children: [
                          for (var index = 0; index < 2; index++)
                            AnimatedContainer(
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 320),
                              width: index == _page ? 14 : 5,
                              height: 5,
                              margin: EdgeInsets.only(left: index == 0 ? 0 : 5),
                              decoration: BoxDecoration(
                                color: dotColor.withValues(
                                  alpha: index == _page ? 1 : 0.4,
                                ),
                                borderRadius: BorderRadius.circular(3),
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
      );
    },
  );

  Widget _recipePage(double buttonHeight) => Stack(
    fit: StackFit.expand,
    children: [
      Image.asset('assets/images/library-hero.jpg', fit: BoxFit.cover),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [Color(0x0D000000), Color(0x99000000)],
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(_eyebrow, style: _eyebrowStyle),
            const SizedBox(height: 10),
            const Text(_title, style: _titleStyle),
            const SizedBox(height: 8),
            const Text(_description, style: _descriptionStyle),
            const Spacer(),
            const SizedBox(height: 12),
            _action('探索配方', widget.onExplore, buttonHeight),
          ],
        ),
      ),
    ],
  );

  Widget _photoPage(double buttonHeight, double labelHeight) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFDDF1F8), Color(0xFFF9E2E8)],
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final artworkHeight = math.min(
                  constraints.maxHeight - labelHeight - 6,
                  constraints.maxWidth / _ComparisonArtwork.aspectRatio,
                );
                final artworkWidth =
                    artworkHeight * _ComparisonArtwork.aspectRatio;
                return Center(
                  child: SizedBox(
                    width: artworkWidth,
                    child: Column(
                      children: [
                        Row(
                          children: [
                            for (final (key, label) in const [
                              ('hero-comparison-original-label', '原图'),
                              ('hero-comparison-result-label', '拍立得效果'),
                            ])
                              Expanded(
                                child: Text(
                                  label,
                                  key: ValueKey(key),
                                  textAlign: TextAlign.center,
                                  style: _comparisonLabelStyle,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          key: const ValueKey('hero-comparison-artwork'),
                          width: artworkWidth,
                          height: artworkHeight,
                          child: const _ComparisonArtwork(),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          KeyedSubtree(
            key: const ValueKey('hero-photo-action'),
            child: _action('去拍立得', widget.onCreatePhoto, buttonHeight),
          ),
        ],
      ),
    ),
  );

  Widget _action(String label, VoidCallback onTap, double height) => SizedBox(
    height: height,
    child: OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: const Color(0xB320201E),
        side: const BorderSide(color: Colors.white38),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        textStyle: const TextStyle(fontSize: 12, height: 1.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label),
          const SizedBox(width: 6),
          const Icon(Icons.arrow_forward_rounded, size: 16),
        ],
      ),
    ),
  );
}

/// 按原素材的内容矩形显示照片；裁去烘焙标签及多余留白，不修改原图像素。
class _ComparisonArtwork extends StatelessWidget {
  const _ComparisonArtwork();

  static const _sourceSize = Size(1125, 750);
  static const _content = Rect.fromLTRB(96, 76, 1032, 690);
  static const aspectRatio = 936 / 614;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: '原图与拍立得效果对比',
    child: LayoutBuilder(
      builder: (context, constraints) {
        final scale = constraints.maxWidth / _content.width;
        final size = Size(
          _sourceSize.width * scale,
          _sourceSize.height * scale,
        );
        return ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: size.width,
            maxWidth: size.width,
            minHeight: size.height,
            maxHeight: size.height,
            child: Transform.translate(
              offset: Offset(-_content.left * scale, -_content.top * scale),
              child: Image.asset(
                'assets/images/library-hero-comparison.jpg',
                width: size.width,
                height: size.height,
                fit: BoxFit.fill,
                excludeFromSemantics: true,
              ),
            ),
          ),
        );
      },
    ),
  );
}
