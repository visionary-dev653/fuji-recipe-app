/// 沿用小程序首页的两页手动轮播：配方介绍 / 拍立得效果对比。
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_motion.dart';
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
      // 宽度收窄三分之一（保留 2/3 宽度居中），并按比例等比缩放高度与内部图文。
      final cardWidth = constraints.maxWidth * (2 / 3);
      final scale = (cardWidth / 350.0).clamp(0.72, 1.0);
      final scaler = MediaQuery.textScalerOf(context);
      final pad = 16.0 * scale;
      final eyebrowStyle = _eyebrowStyle.copyWith(
        fontSize: math.max(9.0, 9.5 * scale),
        letterSpacing: 2.2 * scale,
      );
      final titleStyle = _titleStyle.copyWith(
        fontSize: math.max(15.0, 17.5 * scale),
      );
      final descriptionStyle = _descriptionStyle.copyWith(
        fontSize: math.max(10.5, 11.0 * scale),
      );
      final comparisonLabelStyle = _comparisonLabelStyle.copyWith(
        fontSize: math.max(10.0, 10.5 * scale),
      );

      final baseTextStyle = DefaultTextStyle.of(context).style;
      double textHeight(String text, TextStyle style, {double? maxWidth}) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: baseTextStyle.merge(style)),
          textDirection: Directionality.of(context),
          textScaler: scaler,
        )..layout(maxWidth: maxWidth ?? math.max(80.0, cardWidth - pad * 2));
        final height = painter.height;
        painter.dispose();
        return height;
      }

      final buttonHeight = math.max(38.0, scaler.scale(11.5 * scale) * 1.45 + 16);
      final contentHeight =
          pad * 2 +
          textHeight(_eyebrow, eyebrowStyle) +
          6 * scale +
          textHeight(_title, titleStyle) +
          6 * scale +
          textHeight(_description, descriptionStyle) +
          10 * scale +
          buttonHeight;
      // 对比图顶部两列标题各占半宽，按真实半宽测量换行高度，320px + 2x 大字号也不溢出。
      final comparisonLabelHeight = textHeight(
        '拍立得效果',
        comparisonLabelStyle,
        maxWidth: math.max(40.0, (cardWidth - pad * 2) / 2),
      );
      final minArtworkHeight =
          math.min(96.0 * scale, (cardWidth - pad * 2) / _ComparisonArtwork.aspectRatio);
      final photoContentHeight =
          pad * 1.8 +
          comparisonLabelHeight +
          5 * scale +
          minArtworkHeight +
          8 * scale +
          buttonHeight;
      final height = math.max(
        cardWidth * 340 / 702,
        math.max(contentHeight, photoContentHeight),
      );
      final dotColor = _page == 0 ? Colors.white : AppColors.ink;
      return Center(
        child: Semantics(
          container: true,
          label: '首页推荐，第 ${_page + 1} 页，共 2 页',
          child: Container(
            width: cardWidth,
            height: height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24 * scale),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x1E322A22),
                  blurRadius: 22,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24 * scale),
              child: Stack(
                children: [
                  PageView(
                    key: const ValueKey('library-hero-pages'),
                    controller: _controller,
                    onPageChanged: (page) => setState(() => _page = page),
                    children: [
                      _recipePage(
                        buttonHeight: buttonHeight,
                        pad: pad,
                        scale: scale,
                        eyebrowStyle: eyebrowStyle,
                        titleStyle: titleStyle,
                        descriptionStyle: descriptionStyle,
                      ),
                      _photoPage(
                        buttonHeight: buttonHeight,
                        labelHeight: comparisonLabelHeight,
                        pad: pad,
                        scale: scale,
                        labelStyle: comparisonLabelStyle,
                      ),
                    ],
                  ),
                  AnimatedPositioned(
                    duration: AppMotion.duration(context, AppMotion.normal),
                    curve: AppMotion.easeOut,
                    right: 12 * scale,
                    bottom: _page == 0
                        ? 12 * scale
                        : 12 * scale + buttonHeight / 2 - 2.5,
                    child: ExcludeSemantics(
                      child: IgnorePointer(
                        child: Row(
                          children: [
                            for (var index = 0; index < 2; index++)
                              AnimatedContainer(
                                duration: AppMotion.duration(
                                  context,
                                  AppMotion.normal,
                                ),
                                curve: AppMotion.easeOut,
                                width: index == _page ? 12 : 4.5,
                                height: 4.5,
                                margin: EdgeInsets.only(
                                  left: index == 0 ? 0 : 4.5,
                                ),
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
        ),
      );
    },
  );

  Widget _recipePage({
    required double buttonHeight,
    required double pad,
    required double scale,
    required TextStyle eyebrowStyle,
    required TextStyle titleStyle,
    required TextStyle descriptionStyle,
  }) => Stack(
    fit: StackFit.expand,
    children: [
      LayoutBuilder(
        builder: (context, constraints) {
          final dpr = MediaQuery.devicePixelRatioOf(context);
          final decodeWidth = constraints.maxWidth.isFinite
              ? (constraints.maxWidth * dpr).round().clamp(320, 1080)
              : 640;
          return Image.asset(
            'assets/images/library-hero.jpg',
            fit: BoxFit.cover,
            cacheWidth: decodeWidth,
            gaplessPlayback: true,
          );
        },
      ),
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
        padding: EdgeInsets.all(pad),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_eyebrow, style: eyebrowStyle),
            SizedBox(height: 6 * scale),
            Text(_title, style: titleStyle),
            SizedBox(height: 5 * scale),
            Text(_description, style: descriptionStyle),
            const Spacer(),
            SizedBox(height: 8 * scale),
            _action('探索配方', widget.onExplore, buttonHeight, scale),
          ],
        ),
      ),
    ],
  );

  Widget _photoPage({
    required double buttonHeight,
    required double labelHeight,
    required double pad,
    required double scale,
    required TextStyle labelStyle,
  }) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFFDDF1F8), Color(0xFFF9E2E8)],
      ),
    ),
    child: Padding(
      padding: EdgeInsets.fromLTRB(pad, pad * 0.85, pad, pad * 0.85),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final artworkHeight = math.max(
                  24.0,
                  math.min(
                    constraints.maxHeight - labelHeight - 5 * scale,
                    constraints.maxWidth / _ComparisonArtwork.aspectRatio,
                  ),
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
                                  style: labelStyle,
                                ),
                              ),
                          ],
                        ),
                        SizedBox(height: 5 * scale),
                        Expanded(
                          child: Center(
                            child: AspectRatio(
                              aspectRatio: _ComparisonArtwork.aspectRatio,
                              child: SizedBox(
                                key: const ValueKey('hero-comparison-artwork'),
                                width: artworkWidth,
                                height: artworkHeight,
                                child: const _ComparisonArtwork(),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          SizedBox(height: 8 * scale),
          KeyedSubtree(
            key: const ValueKey('hero-photo-action'),
            child: _action('去拍立得', widget.onCreatePhoto, buttonHeight, scale),
          ),
        ],
      ),
    ),
  );

  Widget _action(
    String label,
    VoidCallback onTap,
    double height,
    double scale,
  ) => TactilePress(
    scale: AppMotion.compactPressScale,
    child: SizedBox(
      height: height,
      child: OutlinedButton(
        onPressed: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          backgroundColor: const Color(0xB820201E),
          side: const BorderSide(color: Colors.white38),
          padding: EdgeInsets.symmetric(horizontal: 13 * scale),
          textStyle: TextStyle(fontSize: 11.5 * scale, height: 1.4),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label),
            SizedBox(width: 5 * scale),
            Icon(Icons.arrow_forward_rounded, size: 14.5 * scale),
          ],
        ),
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
