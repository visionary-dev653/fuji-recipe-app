/// 配方库：参考小程序首页的暖白纸感、摄影横幅与双列样片。
/// 文本搜索统一使用底部Dock；场景标签及收录置顶顺序继续由仓库提供。
library;

import 'package:flutter/material.dart';

import '../../core/cloud_images.dart';
import '../../core/models.dart';
import '../../core/recipe_repository.dart';
import '../detail/recipe_detail_page.dart';
import '../app_theme.dart';
import '../sample_image.dart';
import '../import/import_page.dart';
import '../typec/usb_probe_page.dart';
import 'library_hero_carousel.dart';
import '../community/community_feed_page.dart';

const _paper = AppColors.paper;
const _ink = AppColors.ink;
const _muted = AppColors.muted;

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key, required this.repository});
  final RecipeRepository repository;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  final _scrollController = ScrollController();
  final _recipesHeading = GlobalKey();
  String _keyword = '';
  // 仓库代表一次加载的快照；保留最近一次查询，换仓库时重新计算。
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
    _scrollController.dispose();
    super.dispose();
  }

  void _selectScene(String value) {
    setState(() => _keyword = value);
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  void _explore() {
    final target = _recipesHeading.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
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
    final theme = Theme.of(context);
    final dockSpace =
        AppTheme.dockClearance + MediaQuery.paddingOf(context).bottom;

    // 与全应用共用色值，场景筛选保留相同的暖白表面。
    return Theme(
      data: theme.copyWith(
        scaffoldBackgroundColor: _paper,
        colorScheme: theme.colorScheme.copyWith(
          primary: _ink,
          onPrimary: Colors.white,
          surface: _paper,
          onSurface: _ink,
          outline: const Color(0xFFDAD6CF),
        ),
        textSelectionTheme: const TextSelectionThemeData(cursorColor: _ink),
      ),
      child: Scaffold(
        backgroundColor: _paper,
        body: SafeArea(
          bottom: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final columns = (constraints.maxWidth / 190).floor().clamp(2, 4);
              return CustomScrollView(
                controller: _scrollController,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  '胶片配方顾问',
                                  style: AppTheme.pageTitle,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.usb_rounded, size: 21),
                                color: _muted,
                                tooltip: 'USB 通路诊断',
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => const UsbProbePage(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (!filtering) ...[
                            const SizedBox(height: 8),
                            const Text(
                              '用富士，拍出你想要的世界',
                              style: TextStyle(color: _muted, fontSize: 13),
                            ),
                            const SizedBox(height: 22),
                            LibraryHeroCarousel(
                              onExplore: _explore,
                              onCreatePhoto: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => const ImportPage(),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: _SceneBar(
                      scenes: repo.sceneChips,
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
                                child: Text(
                                  filtering ? '场景配方' : '精选配方',
                                  style: const TextStyle(
                                    color: _ink,
                                    fontSize: 21,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              Text(
                                '${results.length} / ${repo.recipes.length}',
                                style: const TextStyle(
                                  color: _muted,
                                  fontSize: 12,
                                ),
                              ),
                              TextButton(
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => const CommunityFeedPage(),
                                  ),
                                ),
                                child: const Text('社区'),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: '配方数据来源',
                                onPressed: _aboutLibrary,
                                icon: const Icon(
                                  Icons.info_outline_rounded,
                                  size: 17,
                                  color: _muted,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            filtering
                                ? '「$_keyword」场景下的胶片灵感'
                                : '共 ${repo.recipes.length} 条 · 找到属于你的色彩',
                            style: const TextStyle(color: _muted, fontSize: 12),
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
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(20, 0, 20, 28 + dockSpace),
                      sliver: SliverGrid.builder(
                        itemCount: results.length,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 14,
                          childAspectRatio: 1.18,
                        ),
                        itemBuilder: (context, index) {
                          final recipe = results[index];
                          return _RecipeCard(
                            recipe: recipe,
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => RecipeDetailPage(
                                  repository: repo,
                                  recipeId: recipe.id,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 沿用用户已确认的「按拍摄场景找配方」口径，外观参考小程序的胶囊。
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
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemCount: scenes.length + 1,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (context, index) {
        final label = index == 0 ? '全部' : scenes[index - 1];
        final value = index == 0 ? '' : label;
        return FilterChip(
          label: Text(label),
          selected: selected == value,
          showCheckmark: false,
          onSelected: (_) => onSelected(selected == value ? '' : value),
          backgroundColor: Colors.white,
          selectedColor: _ink,
          side: BorderSide.none,
          shape: const StadiumBorder(),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          labelStyle: TextStyle(
            color: selected == value ? Colors.white : _ink,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        );
      },
    ),
  );
}

class _RecipeCard extends StatelessWidget {
  const _RecipeCard({required this.recipe, required this.onTap});
  final RecipeLite recipe;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '${recipe.titleZh}，${recipe.modelLabel}，查看配方',
    onTap: onTap,
    explicitChildNodes: true,
    child: Material(
      color: const Color(0xFFE8E4DD),
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        excludeFromSemantics: true,
        child: Stack(
          fit: StackFit.expand,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final url = cloudImageUrl(recipe.coverRel);
                if (url.isEmpty) return const _PhotoFallback();
                return SampleImage(
                  url: url,
                  fit: BoxFit.cover,
                  cacheWidth:
                      (constraints.maxWidth *
                              MediaQuery.devicePixelRatioOf(context))
                          .round(),
                  placeholderBuilder: (_) =>
                      const _PhotoFallback(loading: true),
                  errorBuilder: (_, _, retry) => _PhotoFallback(onRetry: retry),
                );
              },
            ),
            const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment(0, 0.15),
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0xD9101515)],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 13,
              right: 13,
              bottom: 14,
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      recipe.titleZh,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        height: 1.35,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      recipe.modelLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _PhotoFallback extends StatelessWidget {
  const _PhotoFallback({this.loading = false, this.onRetry});
  final bool loading;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const ExcludeSemantics(
          child: Icon(Icons.image_outlined, color: _muted, size: 25),
        ),
        const SizedBox(height: 6),
        ExcludeSemantics(
          child: Text(
            loading ? '样片载入中' : '样片暂不可用',
            style: const TextStyle(color: _muted, fontSize: 10),
          ),
        ),
        if (onRetry != null)
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(
              minimumSize: Size.zero,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('重试图片', style: TextStyle(fontSize: 10)),
          ),
      ],
    ),
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onClear});
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(28),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.filter_alt_off_rounded, size: 42, color: _muted),
        const SizedBox(height: 16),
        const Text('没有匹配的配方', style: TextStyle(color: _ink, fontSize: 17)),
        const SizedBox(height: 8),
        const Text(
          '试试其他场景，或查看全部配方',
          style: TextStyle(color: _muted, fontSize: 12),
        ),
        const SizedBox(height: 20),
        TextButton(onPressed: onClear, child: const Text('查看全部配方')),
      ],
    ),
  );
}
