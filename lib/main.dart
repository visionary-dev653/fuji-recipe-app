/// 胶片配方顾问 · APP 入口。
///
/// 迁移自微信小程序「胶片配方顾问」，包含配方库、收藏、取景分析、
/// 照片边框和 Type-C 机身预设导入。各页面共用 AppTheme。
library;

import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;

import 'core/community/community_controller.dart';
import 'core/favorites_repository.dart';
import 'core/recipe_repository.dart';
import 'ui/app_scope.dart';
import 'ui/app_theme.dart';
import 'ui/home/home_shell.dart';
import 'ui/launch/fuji_glass_splash_overlay.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  _installStabilityGuards();
  runApp(const FilmRecipeAdvisorApp());
}

/// 全局稳定性护盾：
/// 1. 限制图片解码内存缓存上限（80MB），避免连续滑图/导入大图触发 OOM；
/// 2. 捕获未处理的 Flutter 框架异常与异步异常，防止局部故障导致整机闪退；
/// 3. Release 模式下将局部组件崩溃降级为温和提示卡，避免整页红/灰屏。
void _installStabilityGuards() {
  PaintingBinding.instance.imageCache
    ..maximumSize = 150
    ..maximumSizeBytes = 80 << 20;

  final previousOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    debugPrint('[APP_GUARD] FlutterError: ${details.exceptionAsString()}');
    if (!kReleaseMode) {
      previousOnError?.call(details);
    }
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('[APP_GUARD] Uncaught async error: $error');
    if (!kReleaseMode) {
      debugPrintStack(stackTrace: stack);
    }
    return true;
  };

  if (kReleaseMode) {
    ErrorWidget.builder = (_) => const ColoredBox(
      color: AppColors.paper,
      child: Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            '该模块暂时不可用，请返回重试',
            style: TextStyle(color: AppColors.muted, fontSize: 13),
          ),
        ),
      ),
    );
  }
}

class FilmRecipeAdvisorApp extends StatefulWidget {
  const FilmRecipeAdvisorApp({
    super.key,
    this.repository,
    this.favoritesStore,
    this.community,
    this.showLaunchSplash,
  });

  /// 已加载的数据仓库。生产环境为 null，由本组件自行加载；
  /// 测试可注入，以避开 `testWidgets` 的 fake-async 时区（真实 assets I/O
  /// 在该时区下不会完成，会让 FutureBuilder 永远停留在加载态）。
  final RecipeRepository? repository;

  /// 收藏存储。生产环境为 null（走 shared_preferences）；
  /// 测试注入内存实现以避开插件通道。
  final FavoritesStore? favoritesStore;
  final CommunityController? community;

  /// 是否播放磨砂虹光玻璃 X 启动开屏动效。
  /// 生产冷启动默认开启；测试注入了预加载仓库时默认关闭，以免阻塞已有页面冒烟测试，
  /// 也可显式传 `true` 测试启动动效本身。
  final bool? showLaunchSplash;

  /// 全应用沿用配方库的暖白与深墨色，并随系统自动适配暗房深色主题。
  static const Color seedColor = AppColors.ink;
  static final ThemeData theme = AppTheme.light;
  static final ThemeData darkTheme = AppTheme.dark;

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
  bool _retried = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_Bootstrapped> _load() async {
    final store = widget.favoritesStore ?? const SharedPrefsFavoritesStore();
    // 配方资产与本地收藏存储并行拉取，缩短冷启动串行等待。
    final repoFuture = widget.repository != null
        ? Future<RecipeRepository>.value(widget.repository)
        : RecipeRepository.load();
    final entriesFuture = store.load().catchError((Object error) {
      debugPrint('[BOOT] 收藏存储读取失败，降级为空列表：$error');
      return const <Map<String, dynamic>>[];
    });

    final (repo, entries) = await (repoFuture, entriesFuture).wait;
    final favorites = FavoritesRepository(
      store: store,
      recipes: repo.favoritesIndex,
    )..hydrate(entries);

    return _Bootstrapped(
      repo,
      favorites,
      widget.community ?? CommunityController(store: FileDraftStore()),
    );
  }

  void _retryBoot() {
    setState(() {
      _retried = true;
      _future = _load();
    });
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
          darkTheme: FilmRecipeAdvisorApp.darkTheme,
          themeMode: ThemeMode.system,
          // ⚠️ AppScope 必须挂在 `builder` 里，不能挂在 `home` 里。
          //    `builder` 包裹的是整个 Navigator，因此 **push 出来的路由**
          //    （如配方详情页）也在作用域内；挂在 `home` 里则只有首页能取到，
          //    详情页会拿不到收藏仓储 —— 真机上的表现是收藏按钮凭空消失。
          builder: (context, child) {
            final isDark = Theme.of(context).brightness == Brightness.dark;
            final overlayStyle =
                (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
                    .copyWith(
                      statusBarColor: Colors.transparent,
                      systemNavigationBarColor: Colors.transparent,
                      systemNavigationBarIconBrightness: isDark
                          ? Brightness.light
                          : Brightness.dark,
                    );
            final wrapped = AnnotatedRegion<SystemUiOverlayStyle>(
              value: overlayStyle,
              child: child ?? const SizedBox.shrink(),
            );
            if (data == null) return wrapped;
            return AppScope(
              repository: data.repository,
              favorites: data.favorites,
              community: data.community,
              child: wrapped,
            );
          },
          home: _buildRoot(snapshot),
        );
      },
    );
  }

  Widget _buildRoot(AsyncSnapshot<_Bootstrapped> snapshot) {
    final enableSplash = widget.showLaunchSplash ?? (widget.repository == null);
    // 仅首次冷启动由开屏遮罩承接；失败后点击“重新加载”时必须展示正常加载态，不能卡在黑屏。
    final content = _home(
      snapshot,
      hideLoadingSpinner: enableSplash && !_retried,
    );
    if (!enableSplash) {
      return content;
    }
    return FujiGlassSplashOverlay(
      isReady: snapshot.hasData || snapshot.hasError,
      child: content,
    );
  }

  Widget _home(
    AsyncSnapshot<_Bootstrapped> snapshot, {
    bool hideLoadingSpinner = false,
  }) {
    if (snapshot.hasError) {
      return Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 48,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(height: 12),
                  const Text('配方数据加载失败'),
                  const SizedBox(height: 8),
                  const Text(
                    '请检查设备存储空间后重试',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: _retryBoot,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('重新加载'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    if (!snapshot.hasData) {
      if (hideLoadingSpinner) {
        return const ColoredBox(color: Colors.black);
      }
      return Builder(
        builder: (context) {
          final p = AppColors.of(context);
          return Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: p.ink,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '胶片配方顾问',
                    style: TextStyle(
                      color: p.muted,
                      fontSize: 13,
                      letterSpacing: 1.2,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    }
    return HomeShell(
      repository: snapshot.data!.repository,
      favorites: snapshot.data!.favorites,
      community: snapshot.data!.community,
    );
  }
}
