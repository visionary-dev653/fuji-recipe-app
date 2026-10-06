/// 主界面外壳：底部导航（配方库 / 我的配方）。
///
/// 迁移自小程序的 `app.json` tabBar（配方库 · 玩法 · 我的配方）。
/// 玩法（取景分析 / 导入照片）依赖相机与水印渲染，尚未迁移，
/// 暂不放占位页 —— 空白 tab 比没有 tab 更容易让人误以为功能坏了。
library;

import 'package:flutter/material.dart';

import '../../core/favorites_repository.dart';
import '../../core/recipe_repository.dart';
import '../app_scope.dart';
import '../favorites/favorites_page.dart';
import '../library/library_page.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.repository,
    required this.favorites,
  });

  final RecipeRepository repository;
  final FavoritesRepository favorites;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      repository: widget.repository,
      favorites: widget.favorites,
      child: Scaffold(
        body: IndexedStack(
          index: _index,
          children: [
            LibraryPage(repository: widget.repository),
            FavoritesPage(
              repository: widget.repository,
              favorites: widget.favorites,
              onBrowse: () => setState(() => _index = 0),
            ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: (i) => setState(() => _index = i),
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.grid_view_outlined),
              selectedIcon: Icon(Icons.grid_view),
              label: '配方库',
            ),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: widget.favorites.count > 0,
                label: Text('${widget.favorites.count}'),
                child: const Icon(Icons.bookmark_border),
              ),
              selectedIcon: Badge(
                isLabelVisible: widget.favorites.count > 0,
                label: Text('${widget.favorites.count}'),
                child: const Icon(Icons.bookmark),
              ),
              label: '我的配方',
            ),
          ],
        ),
      ),
    );
  }
}
