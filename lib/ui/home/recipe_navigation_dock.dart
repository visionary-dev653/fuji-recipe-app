/// 参考 React Bits Pro Mobile 3 的 Flutter 原生 Dock。
/// 导航胶囊与搜索框共用暖白玻璃表面，通过宽度、透明度和位移连续过渡。
library;

import 'dart:math' as math;
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models.dart';
import '../../core/recipe_repository.dart';
import '../app_motion.dart';
import '../app_theme.dart';

class DockDestination {
  const DockDestination(this.label, this.icon);
  final String label;
  final IconData icon;
}

class RecipeNavigationDock extends StatefulWidget {
  const RecipeNavigationDock({
    super.key,
    required this.repository,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.onRecipeSelected,
    required this.onSearchChanged,
    this.favoriteCount = 0,
    this.destinations = const [
      DockDestination('配方库', Icons.grid_view_rounded),
      DockDestination('玩法', Icons.auto_awesome_outlined),
      DockDestination('我的配方', Icons.bookmark_outline_rounded),
    ],
  });

  final RecipeRepository repository;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final ValueChanged<RecipeLite> onRecipeSelected;
  final ValueChanged<bool> onSearchChanged;
  final int favoriteCount;
  final List<DockDestination> destinations;

  @override
  State<RecipeNavigationDock> createState() => _RecipeNavigationDockState();
}

class _RecipeNavigationDockState extends State<RecipeNavigationDock>
    with SingleTickerProviderStateMixin {
  static const _height = 64.0;
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  late final AnimationController _animation;
  bool _searchOpen = false;
  // 动画与输入选区都可能重建面板，只在仓库或规范词变化时筛选。
  RecipeRepository? _resultsRepository;
  String? _resultsKeyword;
  List<RecipeLite> _matches = const [];

  AppPalette get _palette => AppColors.of(context);
  Color get _foreground => _palette.ink;
  Color get _secondary => _palette.muted;

  List<RecipeLite> _searchResults(String keyword) {
    final normalized = keyword.trim().toLowerCase();
    if (!identical(_resultsRepository, widget.repository) ||
        _resultsKeyword != normalized) {
      _matches = widget.repository.query(keyword: keyword);
      _resultsRepository = widget.repository;
      _resultsKeyword = normalized;
    }
    return _matches;
  }

  bool get _reduceMotion => MediaQuery.disableAnimationsOf(context);

  // 辅助阅读时使用实底，前景对比不再依赖照片和模糊合成。
  bool get _solidGlass {
    final media = MediaQuery.of(context);
    return media.highContrast ||
        media.accessibleNavigation ||
        media.disableAnimations;
  }

  @override
  void initState() {
    super.initState();
    _animation =
        AnimationController(
          vsync: this,
          duration: AppMotion.expand,
          reverseDuration: AppMotion.collapse,
        )..addStatusListener((status) {
          if (status == AnimationStatus.dismissed && !_searchOpen) {
            _searchController.clear();
          }
        });
    _searchController.addListener(_queryChanged);
  }

  void _queryChanged() => setState(() {});

  @override
  void dispose() {
    _animation.dispose();
    _searchController.removeListener(_queryChanged);
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _openSearch() {
    if (_searchOpen) return;
    HapticFeedback.selectionClick();
    // 每次打开都是新会话；即使关闭动画尚未结束也不沿用上一轮输入。
    _searchController.clear();
    setState(() => _searchOpen = true);
    widget.onSearchChanged(true);
    if (_reduceMotion) {
      _animation.value = 1;
    } else {
      _animation.forward();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _searchOpen) _searchFocus.requestFocus();
    });
  }

  void _closeSearch() {
    if (!_searchOpen) return;
    HapticFeedback.selectionClick();
    _searchFocus.unfocus();
    setState(() => _searchOpen = false);
    if (_reduceMotion) {
      _animation.value = 0;
      _searchController.clear();
      widget.onSearchChanged(false);
    } else {
      // 收起键盘与胶囊后再解除背景冻结，避免关闭时底层页面先被键盘挤动。
      _animation.reverse().whenCompleteOrCancel(() {
        if (mounted && !_searchOpen && _animation.isDismissed) {
          widget.onSearchChanged(false);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_searchOpen,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && _searchOpen) _closeSearch();
    },
    child: Focus(
      onKeyEvent: (_, event) {
        if (_searchOpen &&
            event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape) {
          _closeSearch();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final media = MediaQuery.of(context);
          final expandedWidth = math.min(480.0, constraints.maxWidth - 40);
          final closedWidth = math.min(248.0, expandedWidth);
          final bottom =
              math.max(media.viewInsets.bottom, media.padding.bottom) + 16;
          final panelHeight = math.min(
            280.0,
            math.max(
              0.0,
              constraints.maxHeight -
                  bottom -
                  _height -
                  12 -
                  media.padding.top -
                  16,
            ),
          );
          return AnimatedBuilder(
            animation: _animation,
            builder: (context, _) {
              final t = AppMotion.easeOut.transform(_animation.value);
              final visible = _searchOpen || !_animation.isDismissed;
              final width = lerpDouble(closedWidth, expandedWidth, t)!;
              return Stack(
                children: [
                  if (visible)
                    Positioned.fill(
                      child: ExcludeSemantics(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _closeSearch,
                          child: ColoredBox(
                            color: Colors.black.withValues(alpha: 0.12 * t),
                          ),
                        ),
                      ),
                    ),
                  if (visible && panelHeight > 48)
                    Positioned(
                      left: 20,
                      right: 20,
                      bottom: bottom + _height + 12,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: IgnorePointer(
                          ignoring: !_searchOpen,
                          child: Transform.translate(
                            offset: Offset(0, 14 * (1 - t)),
                            child: SizedBox(
                              width: expandedWidth,
                              child: _results(panelHeight, reveal: t),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 20,
                    right: 20,
                    bottom: bottom,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: _glassSurface(
                        key: const ValueKey('navigation-dock-surface'),
                        width: width,
                        height: _height,
                        radius: _height / 2,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            ExcludeSemantics(
                              excluding: _searchOpen,
                              child: IgnorePointer(
                                ignoring: _searchOpen,
                                child: Opacity(
                                  opacity: (1 - t * 2).clamp(0, 1),
                                  child: Transform.translate(
                                    offset: Offset(0, -8 * t),
                                    child: SizedBox(
                                      width: closedWidth,
                                      child: _navigation(closedWidth),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (visible)
                              Positioned.fill(
                                child: ExcludeSemantics(
                                  excluding: !_searchOpen,
                                  child: IgnorePointer(
                                    ignoring: !_searchOpen,
                                    child: Opacity(
                                      opacity: ((t - 0.2) / 0.8).clamp(0, 1),
                                      child: _searchField(),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    ),
  );

  Widget _navigation(double width) {
    final p = _palette;
    final highContrast = MediaQuery.highContrastOf(context);
    final navWidth = width - 80;
    final itemWidth = navWidth / widget.destinations.length;
    final indicatorSize = math.min(48.0, itemWidth);
    final activePillColors = p.isDark
        ? [
            Colors.white.withValues(alpha: 0.18),
            Colors.white.withValues(alpha: _solidGlass ? 0.18 : 0.10),
          ]
        : [
            Colors.white.withValues(alpha: 0.94),
            Colors.white.withValues(alpha: _solidGlass ? 0.94 : 0.60),
          ];
    return Padding(
      // 玻璃表面为描边显式预留 1px，总内缩仍为 8px。
      padding: const EdgeInsets.all(7),
      child: Row(
        children: [
          SizedBox(
            width: navWidth,
            height: 48,
            child: Stack(
              children: [
                AnimatedPositioned(
                  duration: _reduceMotion ? Duration.zero : AppMotion.normal,
                  curve: AppMotion.easeOut,
                  left:
                      widget.selectedIndex * itemWidth +
                      (itemWidth - indicatorSize) / 2,
                  top: 0,
                  width: indicatorSize,
                  height: 48,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: highContrast ? _foreground : null,
                      gradient: highContrast
                          ? null
                          : LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: activePillColors,
                            ),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: highContrast
                            ? _foreground
                            : p.glassBorder.withValues(
                                alpha: p.isDark ? 0.35 : 0.9,
                              ),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: p.isDark ? 0.28 : 0.08,
                          ),
                          blurRadius: 10,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (var i = 0; i < widget.destinations.length; i++)
                      SizedBox(
                        width: itemWidth,
                        height: 48,
                        child: Semantics(
                          label: widget.destinations[i].label,
                          value: i == 2 && widget.favoriteCount > 0
                              ? '${widget.favoriteCount} 条收藏'
                              : null,
                          button: true,
                          selected: widget.selectedIndex == i,
                          onTap: () => widget.onDestinationSelected(i),
                          child: ExcludeSemantics(
                            child: TactilePress(
                              scale: AppMotion.compactPressScale,
                              child: TweenAnimationBuilder<Color?>(
                                duration: _reduceMotion
                                    ? Duration.zero
                                    : AppMotion.quick,
                                curve: AppMotion.easeOut,
                                tween: ColorTween(
                                  end: widget.selectedIndex == i
                                      ? (highContrast
                                            ? p.paper
                                            : _foreground)
                                      : _secondary,
                                ),
                                builder: (context, color, _) => IconButton(
                                  tooltip: widget.destinations[i].label,
                                  onPressed: () =>
                                      widget.onDestinationSelected(i),
                                  color: color,
                                  iconSize: 23,
                                  icon: Icon(widget.destinations[i].icon),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 1,
            height: 24,
            color: _foreground.withValues(alpha: 0.12),
          ),
          const SizedBox(width: 7),
          SizedBox(
            width: 48,
            height: 48,
            child: TactilePress(
              scale: AppMotion.compactPressScale,
              child: IconButton(
                tooltip: '搜索配方',
                onPressed: _openSearch,
                color: _secondary,
                iconSize: 23,
                icon: const Icon(Icons.search_rounded),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _searchField() {
    final hasQuery = _searchController.text.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(left: 18, right: 8),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 22, color: _secondary),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              key: const ValueKey('dock-search-field'),
              controller: _searchController,
              focusNode: _searchFocus,
              textInputAction: TextInputAction.search,
              cursorColor: _foreground,
              style: TextStyle(color: _foreground, fontSize: 14),
              decoration: InputDecoration(
                hintText: '搜索配方、机型、场景',
                hintStyle: TextStyle(color: _secondary, fontSize: 13),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          AnimatedSize(
            duration: _reduceMotion ? Duration.zero : AppMotion.quick,
            curve: AppMotion.easeOut,
            child: AnimatedIconSwap(
              child: hasQuery
                  ? IconButton(
                      key: const ValueKey('dock-search-clear'),
                      tooltip: '清空输入',
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        _searchController.clear();
                      },
                      color: _secondary,
                      iconSize: 18,
                      icon: const Icon(Icons.cancel_rounded),
                    )
                  : const SizedBox.shrink(
                      key: ValueKey('dock-search-clear-none'),
                    ),
            ),
          ),
          TactilePress(
            scale: AppMotion.compactPressScale,
            child: IconButton(
              tooltip: '关闭搜索',
              onPressed: _closeSearch,
              color: _secondary,
              iconSize: 21,
              icon: const Icon(Icons.close_rounded),
            ),
          ),
        ],
      ),
    );
  }

  Widget _glassSurface({
    Key? key,
    double? width,
    double? height,
    BoxConstraints? constraints,
    required double radius,
    bool dense = false,
    double reveal = 1,
    required Widget child,
  }) {
    final p = _palette;
    final solid = _solidGlass;
    final borderRadius = BorderRadius.circular(radius);
    final shadowBase = p.isDark ? Colors.black : _foreground;
    return Container(
      key: key,
      width: width,
      height: height,
      constraints: constraints,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: shadowBase.withValues(
              alpha: (p.isDark ? 0.42 : 0.11) * reveal,
            ),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
          BoxShadow(
            color: shadowBase.withValues(
              alpha: (p.isDark ? 0.18 : 0.04) * reveal,
            ),
            blurRadius: 2,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          // 模糊与渐变共用完整圆角边界；描边后画，避免被滤镜再次采样成接缝。
          enabled: !solid && reveal > 0,
          filter: ImageFilter.blur(sigmaX: 20 * reveal, sigmaY: 20 * reveal),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                stops: const [0, 0.42, 1],
                colors: solid
                    ? List.filled(3, p.surface.withValues(alpha: reveal))
                    : [
                        p.glassTint.withValues(
                          alpha: (dense ? 0.94 : 0.84) * reveal,
                        ),
                        p.paper.withValues(
                          alpha: (dense ? 0.90 : 0.68) * reveal,
                        ),
                        p.surface.withValues(
                          alpha: (dense ? 0.92 : 0.78) * reveal,
                        ),
                      ],
              ),
            ),
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: borderRadius,
                border: Border.all(
                  color: (solid ? _foreground : p.glassBorder).withValues(
                    alpha: (solid ? 0.16 : (p.isDark ? 0.48 : 0.78)) * reveal,
                  ),
                ),
              ),
              child: Padding(
                // 描边不再参与 Container 的自动 padding，保留原内容尺寸。
                padding: const EdgeInsets.all(1),
                // 淡入只包内容，避免把 BackdropFilter 放进 Opacity 离屏层。
                child: reveal == 1
                    ? child
                    : Opacity(opacity: reveal, child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _results(double maxHeight, {double reveal = 1}) {
    final query = _searchController.text.trim();
    final matches = _searchResults(query);
    final results = query.isEmpty ? matches.take(4).toList() : matches;
    final headerText = query.isEmpty ? '推荐配方' : '找到 ${matches.length} 条配方';
    return _glassSurface(
      key: const ValueKey('dock-search-results'),
      constraints: BoxConstraints(maxHeight: maxHeight),
      radius: 22,
      dense: true,
      reveal: reveal,
      child: ListView.builder(
        shrinkWrap: true,
        padding: const EdgeInsets.all(8),
        itemCount: 1 + math.max(1, results.length),
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Semantics(
                liveRegion: true,
                child: AnimatedCountText(
                  headerText,
                  style: TextStyle(color: _secondary, fontSize: 11),
                ),
              ),
            );
          }
          if (results.isEmpty) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 22),
              child: Text(
                '没有匹配的配方',
                style: TextStyle(color: _foreground, fontSize: 14),
              ),
            );
          }
          final recipe = results[index - 1];
          return TextButton(
            onPressed: () {
              _closeSearch();
              widget.onRecipeSelected(recipe);
            },
            style: TextButton.styleFrom(
              foregroundColor: _foreground,
              minimumSize: const Size(0, 52),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              alignment: Alignment.centerLeft,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    recipe.titleZh,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 90),
                  child: Text(
                    recipe.modelLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: _secondary, fontSize: 10),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
