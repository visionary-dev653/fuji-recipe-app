/// 配方库：顶部紧凑轮播 + 精简四分类 + 无边距三列纯样片照片墙。
/// 文本搜索统一使用底部 Dock；场景筛选与搜索共用 RecipeRepository 单一语义数据源。
library;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';

import '../../core/cloud_images.dart';
import '../../core/models.dart';
import '../../core/recipe_repository.dart';
import '../app_motion.dart';
import '../app_theme.dart';
import '../import/import_page.dart';
import '../sample_image.dart';
import '../typec/usb_probe_page.dart';
import 'film_ticket_overlay.dart';
import 'library_hero_carousel.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({
    super.key,
    required this.repository,
    this.scrollController,
  });
  final RecipeRepository repository;
  final ScrollController? scrollController;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  ScrollController? _ownedScrollController;
  ScrollController get _scrollController =>
      widget.scrollController ?? (_ownedScrollController ??= ScrollController());
  final _recipesHeading = GlobalKey();
  String _keyword = '';
  // 仓库代表一次加载的快照；保留最近一次查询，换仓库或关键词变化时重新计算。
  RecipeRepository? _resultsRepository;
  String? _resultsKeyword;
  List<RecipeLite> _matches = const [];

  List<RecipeLite> get _searchResults {
    final normalized = _keyword.trim().toLowerCase();
    if (!identical(_resultsRepository, widget.repository) ||
        _resultsKeyword != normalized) {
      _matches = widget.repository.query(keyword: _keyword);
      _resultsRepository = widget.repository;
      _resultsKeyword = normalized;
    }
    return _matches;
  }

  @override
  void dispose() {
    _ownedScrollController?.dispose();
    super.dispose();
  }

  void _selectScene(String value) {
    if (_keyword == value) return;
    HapticFeedback.selectionClick();
    // 切换分类时保持页面原位不跳屏，仅原地更新下方照片墙内容
    setState(() => _keyword = value);
  }

  void _explore() {
    final target = _recipesHeading.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: AppMotion.duration(context, AppMotion.expand),
      curve: AppMotion.easeOut,
      alignment: 0.18,
    );
  }

  void _aboutLibrary() {
    final repo = widget.repository;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('关于配方库', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              Text(
                '收录 ${repo.curatedRecipes.length} 条 · 基础配方 ${repo.staticRecipes.length} 条',
              ),
              const SizedBox(height: 10),
              const Text('基础配方来源：Fuji X Weekly'),
              const SizedBox(height: 6),
              Text('基础库快照：${repo.meta.snapshot}'),
              const SizedBox(height: 10),
              const Text('配方参数及样片来源见详情页。'),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final results = _searchResults;
    final filtering = _keyword.isNotEmpty;
    final p = AppColors.of(context);
    final scenes = repo.sceneChips.isEmpty
        ? RecipeRepository.curatedSceneChips
        : repo.sceneChips;
    final dockSpace =
        AppTheme.dockClearance + MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: p.paper,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            // 手机端固定三列并排（对标 Instagram Explore 纯照片墙），宽屏自动扩展至 4~5 列
            final columns = (constraints.maxWidth / 128).floor().clamp(3, 5);
            return CustomScrollView(
              controller: _scrollController,
              scrollCacheExtent: const ScrollCacheExtent.pixels(900),
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '胶片配方顾问',
                                style: AppTheme.pageTitleOf(context),
                              ),
                            ),
                            TactilePress(
                              scale: AppMotion.compactPressScale,
                              child: IconButton(
                                icon: const Icon(Icons.usb_rounded, size: 21),
                                color: p.muted,
                                tooltip: 'USB 通路诊断',
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => const UsbProbePage(),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        // 切换分类时保留顶部轮播与文案原位不动，彻底消除切换跳屏
                        const SizedBox(height: 6),
                        Text(
                          '用富士，拍出你想要的世界',
                          style: TextStyle(color: p.muted, fontSize: 13),
                        ),
                        const SizedBox(height: 18),
                        LibraryHeroCarousel(
                          onExplore: _explore,
                          onCreatePhoto: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const ImportPage(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: _SceneBar(
                    scenes: scenes,
                    selected: _keyword,
                    onSelected: _selectScene,
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      key: _recipesHeading,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: AnimatedCountText(
                                filtering ? '场景配方' : '精选配方',
                                style: TextStyle(
                                  color: p.ink,
                                  fontSize: 21,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            AnimatedSize(
                              duration: AppMotion.duration(
                                context,
                                AppMotion.quick,
                              ),
                              curve: AppMotion.easeOut,
                              child: filtering
                                  ? Padding(
                                      padding: const EdgeInsets.only(right: 6),
                                      child: TactilePress(
                                        scale: AppMotion.compactPressScale,
                                        child: ActionChip(
                                          label: const Text('清除筛选'),
                                          onPressed: () => _selectScene(''),
                                          visualDensity: VisualDensity.compact,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                          ),
                                          labelStyle: TextStyle(
                                            color: p.ink,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                            AnimatedCountText(
                              '${results.length} / ${repo.recipes.length}',
                              alignment: Alignment.centerRight,
                              style: TextStyle(color: p.muted, fontSize: 12),
                            ),
                            TactilePress(
                              scale: AppMotion.compactPressScale,
                              child: IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: '配方数据来源',
                                onPressed: _aboutLibrary,
                                icon: Icon(
                                  Icons.info_outline_rounded,
                                  size: 17,
                                  color: p.muted,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        AnimatedCountText(
                          filtering
                              ? '「$_keyword」场景下的胶片灵感'
                              : '共 ${repo.recipes.length} 条 · 找到属于你的色彩',
                          style: TextStyle(color: p.muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
                if (results.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: EdgeInsets.only(bottom: dockSpace),
                      child: _EmptyState(onClear: () => _selectScene('')),
                    ),
                  )
                else
                  // Instagram 风格无边距三列纯样片照片墙：2px 极细留缝，零文字压图；
                  // 点哪张就从网格原位等比放大成 iPhone 玻璃质感胶片票根。
                  SliverPadding(
                    padding: EdgeInsets.only(bottom: 24 + dockSpace),
                    sliver: SliverGrid.builder(
                      key: const ValueKey('library-photo-wall'),
                      itemCount: results.length,
                      addAutomaticKeepAlives: false,
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        crossAxisSpacing: 2,
                        mainAxisSpacing: 2,
                        childAspectRatio: 0.86,
                      ),
                      itemBuilder: (context, index) {
                        final recipe = results[index];
                        return _PhotoWallTile(
                          recipe: recipe,
                          displayNumber: index + 1,
                          repository: repo,
                        );
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// 精简四分类筛选条：全部 / 人像 / 风景 / 静物。
class _SceneBar extends StatelessWidget {
  const _SceneBar({
    required this.scenes,
    required this.selected,
    required this.onSelected,
  });
  final List<String> scenes;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    final selectedTextColor = p.isDark ? const Color(0xFF121312) : Colors.white;
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: scenes.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final label = index == 0 ? '全部' : scenes[index - 1];
          final value = index == 0 ? '' : label;
          final isSelected = selected == value;
          return TactilePress(
            scale: AppMotion.compactPressScale,
            child: FilterChip(
              label: Text(label),
              selected: isSelected,
              showCheckmark: false,
              onSelected: (_) => onSelected(isSelected ? '' : value),
              backgroundColor: p.surface,
              selectedColor: p.ink,
              side: p.isDark && !isSelected
                  ? BorderSide(color: p.line, width: 0.6)
                  : BorderSide.none,
              shape: const StadiumBorder(),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              labelStyle: TextStyle(
                color: isSelected ? selectedTextColor : p.ink,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 照片墙单格：纯照片无文字遮罩，按下轻缩，点击原位测量 Rect 弹出玻璃胶片票根；
/// 样片加载失败时保留可点击且无障碍可达的「重试图片」按钮，不误触整卡。
class _PhotoWallTile extends StatelessWidget {
  const _PhotoWallTile({
    required this.recipe,
    required this.displayNumber,
    required this.repository,
  });

  final RecipeLite recipe;
  final int displayNumber;
  final RecipeRepository repository;

  void _openTicket(BuildContext context) {
    HapticFeedback.selectionClick();
    final renderBox = context.findRenderObject() as RenderBox?;
    final screen = MediaQuery.sizeOf(context);
    final Rect sourceRect;
    if (renderBox != null && renderBox.hasSize) {
      final topLeft = renderBox.localToGlobal(Offset.zero);
      sourceRect = topLeft & renderBox.size;
    } else {
      sourceRect = Rect.fromCenter(
        center: screen.center(Offset.zero),
        width: 120,
        height: 140,
      );
    }

    showFilmTicketExpand(
      context: context,
      repository: repository,
      recipe: recipe,
      displayNumber: displayNumber,
      sourceRect: sourceRect,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    final url = cloudImageUrl(recipe.coverRel);
    return RepaintBoundary(
      child: Semantics(
        button: true,
        label: '${recipe.titleZh}，${recipe.modelLabel}，查看配方',
        onTap: () => _openTicket(context),
        explicitChildNodes: true,
        child: TactilePress(
          child: Material(
            color: p.photoPlaceholder,
            child: InkWell(
              onTap: () => _openTicket(context),
              excludeFromSemantics: true,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (url.isEmpty) {
                    return Center(
                      child: ExcludeSemantics(
                        child: Icon(
                          Icons.image_outlined,
                          color: p.muted,
                          size: 22,
                        ),
                      ),
                    );
                  }
                  final dpr = MediaQuery.devicePixelRatioOf(context);
                  return SampleImage(
                    url: url,
                    fit: BoxFit.cover,
                    cacheWidth: (constraints.maxWidth * dpr)
                        .round()
                        .clamp(180, 420),
                    placeholderBuilder: (_) =>
                        ColoredBox(color: p.photoPlaceholder),
                    errorBuilder: (_, _, retry) => Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ExcludeSemantics(
                            child: Icon(
                              Icons.image_not_supported_outlined,
                              color: p.muted,
                              size: 20,
                            ),
                          ),
                          const SizedBox(height: 4),
                          TextButton(
                            onPressed: retry,
                            style: TextButton.styleFrom(
                              foregroundColor: p.ink,
                              minimumSize: Size.zero,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text(
                              '重试图片',
                              style: TextStyle(fontSize: 11),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onClear});
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.filter_alt_off_rounded, size: 42, color: p.muted),
          const SizedBox(height: 16),
          Text('没有匹配的配方', style: TextStyle(color: p.ink, fontSize: 17)),
          const SizedBox(height: 8),
          Text(
            '试试其他场景，或查看全部配方',
            style: TextStyle(color: p.muted, fontSize: 12),
          ),
          const SizedBox(height: 20),
          TextButton(onPressed: onClear, child: const Text('查看全部配方')),
        ],
      ),
    );
  }
}
