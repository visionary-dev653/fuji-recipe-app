/// 全局依赖作用域。
///
/// 配方详情页可能从「配方库」或「我的配方」进入，收藏按钮两处都要能用。
/// 与其把 [FavoritesRepository] 逐层透传，不如放在 InheritedWidget 里 ——
/// 页面再多也不用改构造函数。
library;

import 'package:flutter/widgets.dart';

import '../core/community/community_controller.dart';
import '../core/favorites_repository.dart';
import '../core/recipe_repository.dart';

class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.repository,
    required this.favorites,
    this.community,
    required super.child,
  });

  final RecipeRepository repository;
  final FavoritesRepository favorites;
  final CommunityController? community;

  /// 取当前作用域。挂载在 [AppScope] 之下是使用前提。
  static AppScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope 未挂载：请确认页面位于 HomeShell 之下');
    return scope!;
  }

  /// 可能为 null 的版本（页面临时脱离作用域时不至于崩）。
  static AppScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>();

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      oldWidget.repository != repository ||
      oldWidget.favorites != favorites ||
      oldWidget.community != community;
}
