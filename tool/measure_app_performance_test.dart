// 手动基准：使用同一份真实资产测量仓库并发模型实例数和 UI 查询次数。
// source dev-env.sh
// flutter test --no-pub \
//   tool/measure_app_performance_test.dart --reporter expanded \
//   --dart-define=APP_PERF_OUTPUT=/tmp/app-performance.json

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/models.dart';
import 'package:film_recipe_advisor/core/recipe_repository.dart';
import 'package:film_recipe_advisor/ui/home/recipe_navigation_dock.dart';
import 'package:film_recipe_advisor/ui/library/library_page.dart';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RecipeRepository loaded;
  final evidence = <String, Object?>{};
  setUpAll(() async {
    loaded = await RecipeRepository.load();
  });

  test('measure real repository first-load concurrency', () async {
    for (final curated in [false, true]) {
      final repo = await RecipeRepository.load();
      final id = (curated ? repo.curatedRecipes : repo.staticRecipes).first.id;
      rootBundle.evict(
        curated
            ? RecipeRepository.curatedFullAssetPath
            : RecipeRepository.fullAssetPath,
      );
      final results = await Future.wait(
        List.generate(8, (_) => repo.findFullById(id)),
      );
      final unique = <Recipe>{};
      unique.addAll(results.whereType<Recipe>());
      final subsequent = await repo.findFullById(id);
      expect(results.every((r) => r?.id == id), isTrue);
      final label = curated ? 'curated' : 'static';
      evidence['${label}Concurrent'] = {
        'requests': results.length,
        'distinctRecipeObjects': unique.length,
        'sequentialReturnsCachedObject': identical(subsequent, results.last),
      };
    }
    evidence['recipeCount'] = loaded.recipes.length;
    evidence['staticRecipeCount'] = loaded.staticRecipes.length;
    evidence['curatedRecipeCount'] = loaded.curatedRecipes.length;
  });

  testWidgets(
    'measure real Dock query calls during shape animation and selection-only changes',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = CountingRepository(loaded);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RecipeNavigationDock(
              repository: repo,
              selectedIndex: 0,
              onDestinationSelected: (_) {},
              onRecipeSelected: (_) {},
              onSearchChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      repo.queries.clear();
      await tester.tap(find.byTooltip('搜索配方'));
      for (var i = 0; i < 24; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      final openingCalls = repo.queries.length;
      final field = find.byKey(const ValueKey('dock-search-field'));
      await tester.enterText(field, 'CC');
      await tester.pumpAndSettle();
      repo.queries.clear();
      final controller = tester.widget<TextField>(field).controller!;
      controller.selection = const TextSelection(
        baseOffset: 0,
        extentOffset: 1,
      );
      await tester.pump();
      final selectionCalls = repo.queries.length;
      repo.queries.clear();
      await tester.tap(find.byTooltip('关闭搜索'));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      final closingCcCalls = repo.queries
          .where((query) => query == 'CC')
          .length;
      evidence['dock'] = {
        'openingQueriesWithoutTextChange': openingCalls,
        'selectionOnlyQueries': selectionCalls,
        'closingQueriesForUnchangedCC': closingCcCalls,
      };
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );
  testWidgets(
    'measure real Library query calls on scene selection and parent rebuilds',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = CountingRepository(loaded);
      Future<void> pumpLibrary() async {
        await tester.pumpWidget(
          MaterialApp(home: LibraryPage(repository: repo)),
        );
        await tester.pump();
      }

      await pumpLibrary();
      repo.queries.clear();
      await tester.tap(find.widgetWithText(FilterChip, '全部'));
      await tester.pump();
      final repeatedAllSelectionQueries = repo.queries.length;
      repo.queries.clear();
      final scene = loaded.sceneChips.first;
      await tester.tap(find.widgetWithText(FilterChip, scene));
      await tester.pump();
      expect(
        find.text(
          '${loaded.query(keyword: scene).length} / ${loaded.recipes.length}',
        ),
        findsOneWidget,
      );
      final sceneSelectionQueries = repo.queries.length;
      repo.queries.clear();
      for (var i = 0; i < 5; i++) {
        await pumpLibrary();
      }
      evidence['library'] = {
        'repeatedAllSelectionQueries': repeatedAllSelectionQueries,
        'sceneSelectionQueries': sceneSelectionQueries,
        'sameRepositoryParentRebuildQueries': repo.queries.length,
      };
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    },
  );
  tearDownAll(() async {
    final json = jsonEncode(evidence);
    // ignore: avoid_print
    print('APP_PERF_EVIDENCE $json');
    const output = String.fromEnvironment('APP_PERF_OUTPUT');
    if (output.isNotEmpty) {
      final file = File(output);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(evidence),
      );
    }
  });
}
