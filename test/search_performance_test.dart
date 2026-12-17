import 'dart:convert';

import 'package:film_recipe_advisor/core/models.dart';
import 'package:film_recipe_advisor/core/recipe_repository.dart';
import 'package:film_recipe_advisor/ui/home/recipe_navigation_dock.dart';
import 'package:film_recipe_advisor/ui/library/library_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 记录查询，同时将每次查询委托给真实仓库，不伪造搜索结果。
class CountingRepository implements RecipeRepository {
  CountingRepository(this.inner);
  final RecipeRepository inner;
  final queries = <String>[];

  @override
  List<RecipeLite> get recipes => inner.recipes;
  @override
  List<String> get sceneChips => inner.sceneChips;

  @override
  List<RecipeLite> query({
    String keyword = '',
    String? category,
    String? tag,
    String? model,
    bool onlyUnspecifiedModel = false,
  }) {
    queries.add(keyword);
    return inner.query(
      keyword: keyword,
      category: category,
      tag: tag,
      model: model,
      onlyUnspecifiedModel: onlyUnspecifiedModel,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 从真实资产中保留一条索引，模拟新仓库的数据确实发生了变化。
class SingleRecipeBundle extends CachingAssetBundle {
  SingleRecipeBundle(this.id);
  final String id;

  @override
  Future<ByteData> load(String key) => rootBundle.load(key);

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    final raw = await rootBundle.loadString(key, cache: cache);
    if (key != RecipeRepository.liteAssetPath &&
        key != RecipeRepository.curatedLiteAssetPath) {
      return raw;
    }
    final json = jsonDecode(raw) as Map<String, dynamic>;
    json['recipes'] = (json['recipes'] as List)
        .where((recipe) => recipe['id'] == id)
        .toList();
    return jsonEncode(json);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RecipeRepository loaded;
  late RecipeRepository reduced;
  late RecipeRepository reducedScene;
  setUpAll(() async {
    loaded = await RecipeRepository.load();
    reduced = await RecipeRepository.load(
      bundle: SingleRecipeBundle(loaded.query(keyword: 'CC').first.id),
    );
    reducedScene = await RecipeRepository.load(
      bundle: SingleRecipeBundle(
        loaded.query(keyword: loaded.sceneChips.first).first.id,
      ),
    );
  });

  final search = find.byKey(const ValueKey('dock-search-field'));
  final panel = find.byKey(const ValueKey('dock-search-results'));

  Future<void> pumpDock(
    WidgetTester tester,
    CountingRepository repo, {
    int selectedIndex = 0,
    ValueChanged<RecipeLite>? onRecipeSelected,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RecipeNavigationDock(
            repository: repo,
            selectedIndex: selectedIndex,
            onDestinationSelected: (_) {},
            onRecipeSelected: onRecipeSelected ?? (_) {},
            onSearchChanged: (_) {},
          ),
        ),
      ),
    );
  }

  testWidgets('Dock 动画、选区和键盘变化复用同词结果，新词立即查询', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = CountingRepository(loaded);
    await pumpDock(tester, repo);
    await tester.tap(find.byTooltip('搜索配方'));
    for (var i = 0; i < 24; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expect(repo.queries, [''], reason: '展开动画不应每帧重新查询推荐配方');

    repo.queries.clear();
    await tester.enterText(search, 'CC');
    await tester.pump();
    expect(repo.queries, ['CC']);
    expect(
      find.text('找到 ${loaded.query(keyword: 'CC').length} 条配方'),
      findsOneWidget,
    );

    repo.queries.clear();
    final controller = tester.widget<TextField>(search).controller!;
    controller.selection = const TextSelection(baseOffset: 0, extentOffset: 1);
    await tester.pump();
    await tester.enterText(search, ' cc ');
    await tester.pump();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    await pumpDock(tester, repo, selectedIndex: 1);
    await tester.pumpAndSettle();
    expect(repo.queries, isEmpty, reason: '规范词未变时选区、键盘和父组件刷新不重查');

    await tester.enterText(search, 'zzz-no-matching-recipe');
    await tester.pump();
    expect(repo.queries, ['zzz-no-matching-recipe']);
    expect(find.text('没有匹配的配方'), findsOneWidget);

    repo.queries.clear();
    await tester.tap(find.byTooltip('关闭搜索'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expect(repo.queries, isEmpty, reason: '收起动画继续复用最后的结果');
    expect(panel, findsNothing);
  });

  testWidgets('Dock 仓库更换后同词重新查询，并点击新仓库的真实结果', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final original = CountingRepository(loaded);
    final replacement = CountingRepository(reduced);
    RecipeLite? selected;
    await pumpDock(tester, original);
    await tester.tap(find.byTooltip('搜索配方'));
    await tester.pumpAndSettle();
    await tester.enterText(search, 'CC');
    await tester.pump();
    expect(loaded.query(keyword: 'CC').length, greaterThan(1));
    final controller = tester.widget<TextField>(search).controller;

    await pumpDock(
      tester,
      replacement,
      onRecipeSelected: (recipe) => selected = recipe,
    );
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller, same(controller));
    expect(replacement.queries, ['CC']);
    expect(find.text('找到 1 条配方'), findsOneWidget);
    final recipe = reduced.query(keyword: 'CC').single;
    await tester.tap(
      find.descendant(of: panel, matching: find.text(recipe.titleZh)),
    );
    await tester.pumpAndSettle();
    expect(selected, same(recipe));
    expect(panel, findsNothing);
  });

  Future<void> pumpLibrary(WidgetTester tester, CountingRepository repo) async {
    await tester.pumpWidget(MaterialApp(home: LibraryPage(repository: repo)));
    await tester.pump();
  }

  testWidgets('配方库场景切换和全部清除立即更新，父组件刷新及滚动不重筛', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = CountingRepository(loaded);
    await pumpLibrary(tester, repo);
    expect(repo.queries, ['']);

    repo.queries.clear();
    await tester.tap(find.widgetWithText(FilterChip, '全部'));
    await tester.pump();
    expect(repo.queries, isEmpty, reason: '重复选中全部不应重新查询');
    final scene = loaded.sceneChips.first;
    await tester.tap(find.widgetWithText(FilterChip, scene));
    await tester.pump();
    expect(repo.queries, [scene]);
    final count = loaded.query(keyword: scene).length;
    expect(find.text('$count / ${loaded.recipes.length}'), findsOneWidget);

    repo.queries.clear();
    await pumpLibrary(tester, repo);
    await tester.pump();
    expect(repo.queries, isEmpty);
    expect(find.text('「$scene」场景下的胶片灵感'), findsOneWidget);
    expect(find.text('$count / ${loaded.recipes.length}'), findsOneWidget);

    final nextScene = loaded.sceneChips[1];
    await tester.tap(find.widgetWithText(FilterChip, nextScene));
    await tester.pump();
    expect(repo.queries, [nextScene]);
    expect(
      find.text(
        '${loaded.query(keyword: nextScene).length} / ${loaded.recipes.length}',
      ),
      findsOneWidget,
    );

    repo.queries.clear();
    await tester.tap(find.widgetWithText(FilterChip, '全部'));
    await tester.pump();
    expect(repo.queries, ['']);
    expect(
      find.text('${loaded.recipes.length} / ${loaded.recipes.length}'),
      findsOneWidget,
    );
    expect(
      tester.widget<FilterChip>(find.widgetWithText(FilterChip, '全部')).selected,
      isTrue,
    );
    repo.queries.clear();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -550));
    await tester.pumpAndSettle();
    expect(repo.queries, isEmpty, reason: '列表按需构建下一屏时不重复筛选');
  });

  testWidgets('配方库更换真实数据仓库后，保留场景并同步更新结果和总数', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final original = CountingRepository(loaded);
    final replacement = CountingRepository(reducedScene);
    await pumpLibrary(tester, original);
    final scene = loaded.sceneChips.first;
    await tester.tap(find.widgetWithText(FilterChip, scene));
    await tester.pump();

    await pumpLibrary(tester, replacement);
    expect(replacement.queries, [scene]);
    expect(find.text('「$scene」场景下的胶片灵感'), findsOneWidget);
    expect(find.text('1 / 1'), findsOneWidget);
    final single = reducedScene.query(keyword: scene).single;
    expect(
      find.bySemanticsLabel(RegExp(RegExp.escape(single.titleZh))),
      findsOneWidget,
    );
  });
}
