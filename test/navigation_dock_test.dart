import 'package:film_recipe_advisor/core/favorites_repository.dart';
import 'package:film_recipe_advisor/core/recipe_repository.dart';
import 'package:film_recipe_advisor/main.dart';
import 'package:film_recipe_advisor/ui/detail/recipe_detail_page.dart';
import 'package:film_recipe_advisor/ui/library/library_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RecipeRepository repo;
  setUpAll(() async {
    repo = await RecipeRepository.load();
    await repo.findFullById(repo.query(keyword: 'CC直闪人像').first.id);
  });

  Future<void> pumpApp(
    WidgetTester tester, {
    InMemoryFavoritesStore? store,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      FilmRecipeAdvisorApp(
        repository: repo,
        favoritesStore: store ?? InMemoryFavoritesStore(),
      ),
    );
    await tester.pumpAndSettle();
  }

  final search = find.byKey(const ValueKey('dock-search-field'));
  final panel = find.byKey(const ValueKey('dock-search-results'));

  testWidgets('三个导航入口切换到对应页面，搜索不新增导航页', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('玩法'));
    await tester.pumpAndSettle();
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 1);
    await tester.tap(find.byTooltip('我的配方'));
    await tester.pumpAndSettle();
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 2);
    await tester.tap(find.byTooltip('配方库'));
    await tester.pumpAndSettle();
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 0);
  });

  testWidgets('Dock 展开后获得焦点，按真实配方过滤，关闭后恢复导航', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('搜索配方'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).focusNode!.hasFocus, isTrue);
    expect(panel, findsOneWidget);
    await tester.enterText(search, 'CC直闪人像');
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: panel, matching: find.text('CC直闪人像')),
      findsOneWidget,
    );
    await tester.enterText(search, 'zzz-不存在的配方');
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: panel, matching: find.text('没有匹配的配方')),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('关闭搜索'));
    await tester.pumpAndSettle();
    expect(search, findsNothing);
    expect(panel, findsNothing);
    expect(find.byTooltip('配方库'), findsOneWidget);
  });

  testWidgets('关闭动画结束前重新打开搜索会清空旧关键词，并且仍能关闭', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('搜索配方'));
    await tester.pumpAndSettle();
    await tester.enterText(search, 'CC直闪人像');
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('关闭搜索'));
    await tester.pump();
    // 导航图标已开始恢复，但 280 毫秒的关闭动画尚未结束。
    await tester.pump(const Duration(milliseconds: 240));
    await tester.tap(find.byTooltip('搜索配方'));
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(tester.widget<TextField>(search).focusNode!.hasFocus, isTrue);
    expect(
      find.descendant(of: panel, matching: find.text('推荐配方')),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('关闭搜索'));
    await tester.pumpAndSettle();
    expect(search, findsNothing);
    expect(panel, findsNothing);
    expect(find.byTooltip('配方库'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('带动效切换页面仍保留配方库的筛选状态', (tester) async {
    await pumpApp(tester);
    final scene = repo.sceneChips.first;
    await tester.tap(find.widgetWithText(FilterChip, scene));
    await tester.pumpAndSettle();
    final matched = repo.query(keyword: scene).length;
    await tester.tap(find.byTooltip('玩法'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('配方库'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, scene))
          .selected,
      isTrue,
    );
    expect(find.text('$matched / ${repo.recipes.length}'), findsOneWidget);
  });

  testWidgets('收藏卡片取消收藏同步更新存储和空状态', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final recipe = repo.curatedRecipes.first;
      final store = InMemoryFavoritesStore([
        {
          'id': recipe.id,
          'type': 'library',
          'savedAt': 1,
          'snap': FavoritesRepository.snapshotOf(recipe),
        },
      ]);
      await pumpApp(tester, store: store);
      expect(
        tester.getSemantics(find.byTooltip('我的配方')).getSemanticsData().label,
        contains('我的配方'),
        reason: '收藏数量徽标不能覆盖第三个导航入口的无障碍名称',
      );
      final myRecipes = find.bySemanticsLabel(RegExp('我的配方'));
      expect(myRecipes, findsOneWidget);
      expect(
        tester
            .getSemantics(myRecipes)
            .getSemanticsData()
            .hasAction(SemanticsAction.tap),
        isTrue,
      );
      await tester.tap(myRecipes);
      await tester.pumpAndSettle();
      expect(find.text(recipe.titleZh), findsOneWidget);
      await tester.tap(find.byTooltip('取消收藏'));
      await tester.pumpAndSettle();
      expect(find.text('还没有收藏的配方'), findsOneWidget);
      expect(await store.load(), isEmpty);
      await tester.tap(find.text('去配方库看看'));
      await tester.pumpAndSettle();
      expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 0);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('搜索和返回关闭保留原来的标签页', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('玩法'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('搜索配方'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(search, findsNothing);
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 1);
    await tester.tap(find.byTooltip('搜索配方'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(search, findsNothing);
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 1);
  });

  testWidgets('点击搜索结果打开正确详情并保留收藏能力', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('搜索配方'));
    await tester.pumpAndSettle();
    await tester.enterText(search, 'CC直闪人像');
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: panel, matching: find.text('CC直闪人像')));
    await tester.pumpAndSettle();
    final detail = tester.widget<RecipeDetailPage>(
      find.byType(RecipeDetailPage),
    );
    expect(detail.recipeId, repo.query(keyword: 'CC直闪人像').first.id);
    expect(find.byTooltip('收藏'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(search, findsNothing);
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 0);
  });

  testWidgets('键盘展开时搜索栏和结果保持在可用区域，背景页面保持原高度', (tester) async {
    await pumpApp(tester);
    final libraryScroll = find.descendant(
      of: find.byType(LibraryPage),
      matching: find.byType(CustomScrollView),
    );
    final backgroundHeight = tester.getSize(libraryScroll).height;
    await tester.tap(find.byTooltip('搜索配方'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.getRect(search).bottom, lessThanOrEqualTo(544));
    expect(tester.getRect(panel).bottom, lessThan(tester.getRect(search).top));
    expect(
      tester.getSize(libraryScroll).height,
      backgroundHeight,
      reason: 'Dock 的键盘应只抬高搜索层，保持底层配方库布局不动',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('减弱动态效果时直接切换形态，快速开关不残留输入', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpApp(tester);
    await tester.tap(find.byTooltip('搜索配方'));
    await tester.pump();
    await tester.pump();
    final width = tester
        .getSize(find.byKey(const ValueKey('navigation-dock-surface')))
        .width;
    expect(width, closeTo(350, 0.1));
    await tester.enterText(search, '黑白');
    await tester.tap(find.byTooltip('关闭搜索'));
    await tester.pump();
    await tester.tap(find.byTooltip('搜索配方'));
    await tester.pump();
    await tester.pump();
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
