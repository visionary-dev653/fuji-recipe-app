/// 主界面：保留三个页面的状态，由悬浮 Dock 负责导航和配方快速搜索。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_motion.dart';
import '../app_theme.dart';

import '../../core/favorites_repository.dart';
import '../../core/recipe_repository.dart';
import '../detail/recipe_detail_page.dart';
import '../community/my_recipes_page.dart';
import '../../core/community/community_controller.dart';
import '../library/library_page.dart';
import '../play/play_page.dart';
import 'recipe_navigation_dock.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.repository,
    required this.favorites,
    required this.community,
  });
  final RecipeRepository repository;
  final FavoritesRepository favorites;
  final CommunityController community;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell>
    with SingleTickerProviderStateMixin {
  int _index = 0;
  bool _searchOpen = false;
  final _libraryScrollController = ScrollController();
  // 冷启动首帧仅挂载当前 Tab（配方库），切换后再挂载并保活其余 Tab，
  // 避免启动瞬间就初始化未打开页面的原生通道与子树。
  final Set<int> _mountedTabs = {0};
  late final _tabAnimation = AnimationController(
    vsync: this,
    duration: AppMotion.quick,
    value: 1,
  );

  void _selectTab(int index) {
    HapticFeedback.selectionClick();
    if (_index == index) {
      // 再点一次当前「配方库」Tab，丝滑回到顶部，不必手动往回搓长列表。
      if (index == 0 &&
          _libraryScrollController.hasClients &&
          _libraryScrollController.offset > 0) {
        final reduceMotion = AppMotion.reduceMotion(context);
        if (reduceMotion) {
          _libraryScrollController.jumpTo(0);
        } else {
          _libraryScrollController.animateTo(
            0,
            duration: AppMotion.expand,
            curve: AppMotion.easeOut,
          );
        }
      }
      return;
    }
    setState(() {
      _index = index;
      _mountedTabs.add(index);
    });
    if (!AppMotion.reduceMotion(context)) {
      // interrupt-ui 规范：快速连切 Tab 时不从 0 闪烁重启，而是从温和起点顺滑过渡
      _tabAnimation.forward(from: _tabAnimation.isAnimating ? 0.45 : 0.25);
    } else {
      _tabAnimation.value = 1;
    }
  }

  @override
  void dispose() {
    _libraryScrollController.dispose();
    _tabAnimation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    // 搜索层独立处理键盘避让，底下的页面不跟着键盘跳动。
    resizeToAvoidBottomInset: false,
    backgroundColor: AppColors.of(context).paper,
    body: Stack(
      children: [
        // 页面铺满视口，照片可以从玻璃导航下经过；末端避让在各页滚动内容里。
        Positioned.fill(
          child: MediaQuery(
            // Dock 自己避让键盘，底下各页的 Scaffold 保持原来的视口。
            // 普通页内搜索仍接收真实 insets，保留其键盘避让行为。
            data: _searchOpen
                ? MediaQuery.of(context).copyWith(
                    viewInsets: EdgeInsets.zero,
                    padding: MediaQuery.viewPaddingOf(context),
                  )
                : MediaQuery.of(context),
            child: ExcludeSemantics(
              excluding: _searchOpen,
              child: ExcludeFocus(
                excluding: _searchOpen,
                child: IgnorePointer(
                  ignoring: _searchOpen,
                  child: FadeTransition(
                    opacity: _tabAnimation.drive(
                      CurveTween(curve: AppMotion.easeOut),
                    ),
                    child: SlideTransition(
                      position: _tabAnimation.drive(
                        Tween(
                          begin: const Offset(0, 0.012),
                          end: Offset.zero,
                        ).chain(CurveTween(curve: AppMotion.easeOut)),
                      ),
                      child: IndexedStack(
                        index: _index,
                        children: [
                          LibraryPage(
                            repository: widget.repository,
                            scrollController: _libraryScrollController,
                          ),
                          if (_mountedTabs.contains(1))
                            PlayPage(repository: widget.repository)
                          else
                            const SizedBox.shrink(),
                          if (_mountedTabs.contains(2))
                            MyRecipesPage(
                              repository: widget.repository,
                              favorites: widget.favorites,
                              community: widget.community,
                              onBrowse: () => _selectTab(0),
                            )
                          else
                            const SizedBox.shrink(),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: ListenableBuilder(
            listenable: widget.favorites,
            builder: (context, _) => RecipeNavigationDock(
              repository: widget.repository,
              selectedIndex: _index,
              favoriteCount: widget.favorites.count,
              onDestinationSelected: _selectTab,
              onSearchChanged: (value) => setState(() => _searchOpen = value),
              // 使用既有 Navigator，AppScope 仍覆盖从搜索打开的详情页。
              onRecipeSelected: (recipe) => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => RecipeDetailPage(
                    repository: widget.repository,
                    recipeId: recipe.id,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
