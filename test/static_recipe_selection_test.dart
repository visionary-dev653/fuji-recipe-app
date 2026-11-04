import 'package:film_recipe_advisor/core/recipe_repository.dart';
import 'package:film_recipe_advisor/core/favorites_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('静态库每篇来源仅展示第一套，360条来源中展示329条', () async {
    final repo = await RecipeRepository.load();
    expect(repo.staticRecipes, hasLength(329));
    expect(repo.meta.count, 329);
    for (final prefix in [
      'a-different-approach-7-new-fujicolor-pro-160ns-film-simulation-recipes-yes-7',
      '7-new-fujicolor-pro-400h-film-simulation-recipes',
    ]) {
      expect(repo.recipes.where((r) => r.id.startsWith(prefix)), hasLength(1));
    }
    expect(repo.curatedRecipes, hasLength(27));
  });

  test('移出列表的历史版本收藏仍能打开原参数，不变成标准版', () async {
    final repo = await RecipeRepository.load();
    const base = '7-new-fujicolor-pro-400h-film-simulation-recipes';
    const oldId = '$base--variant-2';
    expect(repo.recipes.where((r) => r.id == oldId), isEmpty);
    expect(repo.findLiteById(oldId), isNotNull);
    final original = await repo.findFullById(oldId);
    final standard = await repo.findFullById(base);
    expect(original, isNotNull);
    expect(original!.params['Highlight'], '-1');
    expect(standard!.params['Highlight'], '0');
    final store = InMemoryFavoritesStore([
      {'id': oldId, 'type': 'library', 'savedAt': 1},
    ]);
    final favorites = FavoritesRepository(
      store: store,
      recipes: repo.favoritesIndex,
    );
    await favorites.load();
    expect(favorites.resolved().staleIds, isEmpty);
    expect(favorites.isFavorite(oldId), isTrue);
    expect((await store.load()).single['id'], oldId);
    favorites.dispose();
  });
}
