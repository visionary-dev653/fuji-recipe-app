import 'package:film_recipe_advisor/core/favorites_repository.dart';
import 'package:film_recipe_advisor/core/recipe_repository.dart';
import 'package:film_recipe_advisor/main.dart';
import 'package:film_recipe_advisor/ui/app_theme.dart';
import 'package:film_recipe_advisor/ui/detail/recipe_detail_page.dart';
import 'package:film_recipe_advisor/ui/favorites/favorites_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RecipeRepository repo;

  setUpAll(() async {
    repo = await RecipeRepository.load();
  });

  testWidgets('手机窄屏/标准屏/宽屏 + 深浅色 + 减少动态效果下均无溢出', (tester) async {
    final configs = [
      (size: const Size(320, 640), brightness: Brightness.light, reduce: false),
      (size: const Size(390, 844), brightness: Brightness.dark, reduce: false),
      (size: const Size(900, 700), brightness: Brightness.dark, reduce: true),
    ];

    for (final cfg in configs) {
      tester.view.physicalSize = cfg.size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.platformBrightnessTestValue = cfg.brightness;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: cfg.size,
            disableAnimations: cfg.reduce,
          ),
          child: FilmRecipeAdvisorApp(
            key: ValueKey('${cfg.size}-${cfg.brightness}-${cfg.reduce}'),
            repository: repo,
            favoritesStore: InMemoryFavoritesStore(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pumpAndSettle();

      expect(find.text('胶片配方顾问'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 切换到「玩法」与「我的配方」均无溢出
      await tester.tap(find.byTooltip('玩法'));
      await tester.pumpAndSettle();
      expect(find.text('取景分析'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('我的配方'));
      await tester.pumpAndSettle();
      expect(find.text('还没有收藏的配方'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Dock 搜索支持一键清空输入而不关闭搜索栏', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      FilmRecipeAdvisorApp(
        repository: repo,
        favoritesStore: InMemoryFavoritesStore(),
      ),
    );
    await tester.pump();
    await tester.pump();

    await tester.tap(find.byTooltip('搜索配方'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('清空输入'), findsNothing);
    await tester.enterText(
      find.byKey(const ValueKey('dock-search-field')),
      '人像',
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('清空输入'), findsOneWidget);

    await tester.tap(find.byTooltip('清空输入'));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('dock-search-field')),
    );
    expect(field.controller!.text, isEmpty);
    expect(find.byKey(const ValueKey('dock-search-field')), findsOneWidget);
  });

  testWidgets('详情页复制参数会原地切换为「已复制」状态且无异常', (tester) async {
    String? copied;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    final first = repo.recipes.first;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: RecipeDetailPage(repository: repo, recipeId: first.id),
      ),
    );
    await tester.pumpAndSettle();

    final copyBtn = find.text('复制参数');
    await tester.scrollUntilVisible(
      copyBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(copyBtn);
    await tester.pumpAndSettle();

    expect(copied, contains(first.titleZh));
    expect(find.text('已复制'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('复制参数'), findsOneWidget);
  });

  testWidgets('云端收藏移除后可一键撤销恢复，stale 条目移除需确认且无原始星号', (tester) async {
    final store = InMemoryFavoritesStore([
      {
        'id': 'cur-cloud-only',
        'type': 'library',
        'savedAt': 1700000000000,
        'snap': {
          'titleZh': '云端日落胶片',
          'category': 'X-Trans V',
          'models': ['X100VI'],
        },
      },
      {
        'id': 'stale-missing-id',
        'type': 'library',
        'savedAt': 1700000000001,
      },
    ]);
    final favs = FavoritesRepository(store: store, recipes: repo.recipes);
    await favs.load();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: FavoritesPage(repository: repo, favorites: favs),
      ),
    );
    await tester.pumpAndSettle();

    // 不再渲染原始 Markdown 星号
    expect(find.textContaining('**'), findsNothing);
    expect(find.text('云端日落胶片'), findsOneWidget);

    // 点取消收藏后可一键撤销恢复
    await tester.tap(find.byTooltip('取消收藏'));
    await tester.pumpAndSettle();
    expect(favs.isFavorite('cur-cloud-only'), isFalse);
    expect(find.text('撤销'), findsOneWidget);

    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(favs.isFavorite('cur-cloud-only'), isTrue);

    // 删除 stale 条目前弹出确认对话框，取消则保留
    final staleChip = find.widgetWithText(Chip, 'stale-missing-id');
    await tester.scrollUntilVisible(staleChip, 200);
    final deleteIcon = find.descendant(
      of: staleChip,
      matching: find.byIcon(Icons.close),
    );
    await tester.tap(deleteIcon);
    await tester.pumpAndSettle();
    expect(find.text('移除这条收藏记录？'), findsOneWidget);

    await tester.tap(find.text('保留'));
    await tester.pumpAndSettle();
    expect(favs.isFavorite('stale-missing-id'), isTrue);
  });

  testWidgets('横屏矮窗打开玻璃票根不崩溃，且票根内取消收藏可看到并点击撤销', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final first = repo.recipes.first;
    final store = InMemoryFavoritesStore([
      {
        'id': first.id,
        'type': 'library',
        'savedAt': 1700000000000,
        'snap': FavoritesRepository.snapshotOf(first),
      },
    ]);

    await tester.pumpWidget(
      FilmRecipeAdvisorApp(
        repository: repo,
        favoritesStore: store,
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pumpAndSettle();

    final tile = find.bySemanticsLabel(
      '${first.titleZh}，${first.modelLabel}，查看配方',
    );
    await tester.scrollUntilVisible(
      tile,
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('ticket-favorite-button')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 取消收藏后，撤销 SnackBar 渲染在票根 Scaffold 上层，可见且可点击
    await tester.tap(find.byKey(const ValueKey('ticket-favorite-button')));
    await tester.pumpAndSettle();
    expect(find.text('撤销').hitTestable(), findsOneWidget);

    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
