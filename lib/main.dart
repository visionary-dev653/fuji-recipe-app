/// 胶片配方顾问 · APP 入口。
///
/// 迁移自微信小程序「胶片配方顾问」，包含配方库、收藏、取景分析、
/// 照片边框和 Type-C 机身预设导入。各页面共用 AppTheme。
library;

import 'package:flutter/material.dart';

import 'core/community/community_controller.dart';
import 'core/favorites_repository.dart';
import 'core/recipe_repository.dart';
import 'ui/app_scope.dart';
import 'ui/app_theme.dart';
import 'ui/home/home_shell.dart';

void main() {
  runApp(const FilmRecipeAdvisorApp());
}

class FilmRecipeAdvisorApp extends StatefulWidget {
  const FilmRecipeAdvisorApp({
    super.key,
    this.repository,
    this.favoritesStore,
    this.community,
  });

  /// 已加载的数据仓库。生产环境为 null，由本组件自行加载；
  /// 测试可注入，以避开 `testWidgets` 的 fake-async 时区（真实 assets I/O
  /// 在该时区下不会完成，会让 FutureBuilder 永远停留在加载态）。
  final RecipeRepository? repository;

  /// 收藏存储。生产环境为 null（走 shared_preferences）；
  /// 测试注入内存实现以避开插件通道。
  final FavoritesStore? favoritesStore;
  final CommunityController? community;

  /// 全应用沿用配方库的暖白与深墨色。
  static const Color seedColor = AppColors.ink;
  static final ThemeData theme = AppTheme.light;

  @override
  State<FilmRecipeAdvisorApp> createState() => _FilmRecipeAdvisorAppState();
}

/// 启动时一次性装配好的依赖。
class _Bootstrapped {
  const _Bootstrapped(this.repository, this.favorites, this.community);

  final RecipeRepository repository;
  final FavoritesRepository favorites;
  final CommunityController community;
}

class _FilmRecipeAdvisorAppState extends State<FilmRecipeAdvisorApp> {
  late Future<_Bootstrapped> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_Bootstrapped> _load() async {
    final repo = widget.repository ?? await RecipeRepository.load();
    final favorites = FavoritesRepository(
      store: widget.favoritesStore ?? const SharedPrefsFavoritesStore(),
      recipes: repo.favoritesIndex,
    );
    await favorites.load();
    return _Bootstrapped(
      repo,
      favorites,
      widget.community ?? CommunityController(store: FileDraftStore()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Bootstrapped>(
      future: _future,
      builder: (context, snapshot) {
        final data = snapshot.data;
        return MaterialApp(
          title: '胶片配方顾问',
          debugShowCheckedModeBanner: false,
          theme: FilmRecipeAdvisorApp.theme,
          // ⚠️ AppScope 必须挂在 `builder` 里，不能挂在 `home` 里。
          //    `builder` 包裹的是整个 Navigator，因此 **push 出来的路由**
          //    （如配方详情页）也在作用域内；挂在 `home` 里则只有首页能取到，
          //    详情页会拿不到收藏仓储 —— 真机上的表现是收藏按钮凭空消失。
          builder: data == null
              ? null
              : (context, child) => AppScope(
                  repository: data.repository,
                  favorites: data.favorites,
                  community: data.community,
                  child: child ?? const SizedBox.shrink(),
                ),
          home: _home(snapshot),
        );
      },
    );
  }

  Widget _home(AsyncSnapshot<_Bootstrapped> snapshot) {
    if (snapshot.hasError) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.error_outline, size: 48, color: Colors.red),
                const SizedBox(height: 12),
                const Text('配方数据加载失败'),
                const SizedBox(height: 8),
                Text(
                  '${snapshot.error}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (!snapshot.hasData) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return HomeShell(
      repository: snapshot.data!.repository,
      favorites: snapshot.data!.favorites,
      community: snapshot.data!.community,
    );
  }
}
