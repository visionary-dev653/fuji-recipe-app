import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/favorites_repository.dart';
import 'package:film_recipe_advisor/core/recipe_repository.dart';
import 'package:film_recipe_advisor/ui/app_theme.dart';
import 'package:film_recipe_advisor/ui/favorites/favorites_page.dart';

void main() {
  testWidgets('窄屏大字收藏卡可取消一条，重载后其余收藏仍保留', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = (await tester.runAsync(() => RecipeRepository.load()))!;
    final store = InMemoryFavoritesStore();
    final favorites = FavoritesRepository(store: store, recipes: repo.recipes);
    await favorites.load();
    await favorites.toggle(repo.recipes[0]);
    await favorites.toggle(repo.recipes[1]);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: FavoritesPage(repository: repo, favorites: favorites, embedded: true),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byTooltip('取消收藏'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('取消收藏').first);
    await tester.pumpAndSettle();
    expect(find.byTooltip('取消收藏'), findsOneWidget);
    expect(tester.takeException(), isNull);
    final reloaded = FavoritesRepository(store: store, recipes: repo.recipes);
    await reloaded.load();
    expect(reloaded.count, 1);
  });
}

