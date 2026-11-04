import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/cloud_images.dart';
import 'package:film_recipe_advisor/core/favorites_repository.dart';
import 'package:film_recipe_advisor/core/recipe_repository.dart';

class _RecordingFavoritesStore extends InMemoryFavoritesStore {
  _RecordingFavoritesStore(super.initial);

  int writes = 0;

  @override
  Future<void> save(List<Map<String, Object?>> list) async {
    writes++;
    await super.save(list);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RecipeRepository repository;

  setUpAll(() async {
    repository = await RecipeRepository.load();
  });

  test('APP运行时合并329条新静态配方与原27条个人收录', () {
    expect(repository.meta.snapshot, '2026-10-18');
    expect(repository.staticRecipes, hasLength(329));
    expect(repository.curatedRecipes, hasLength(27));
    expect(repository.recipes, hasLength(356));
    expect(repository.recipes.take(27).every((r) => r.curated), isTrue);
  });

  test('稳定ID收藏读取新索引机型，不将旧快照写回存储', () async {
    const id = 'my-fujifilm-x100f-acros-film-simulation-recipe';
    final store = _RecordingFavoritesStore([
      {
        'id': id,
        'type': 'library',
        'savedAt': 1,
        'snap': {
          'titleZh': '旧收藏标题',
          'models': ['X100F'],
        },
      },
    ]);
    final before = await store.load();
    final favorites = FavoritesRepository(
      store: store,
      recipes: repository.recipes,
    );
    await favorites.load();
    final resolved = favorites.resolved();
    expect(resolved.staleIds, isEmpty);
    expect((resolved.list.single['recipe'] as Map)['models'], [
      'X-T2',
      'X-T20',
    ]);
    expect(favorites.isFavorite(id), isTrue);
    expect(store.writes, 0);
    expect(await store.load(), before);
    favorites.dispose();
  });

  test('移出范围的旧红外收藏保留原快照，读取不删除用户记录', () async {
    const id =
        'aerochrome-v1-fujifilm-x-t4-es-full-spectrum-infrared-film-simulation-recipe';
    expect(repository.findLiteById(id), isNull);
    final store = _RecordingFavoritesStore([
      {
        'id': id,
        'type': 'library',
        'savedAt': 2,
        'snap': {
          'titleZh': 'X-T4 ES · Aerochrome v1',
          'models': ['X-T4'],
        },
      },
    ]);
    final before = await store.load();
    final favorites = FavoritesRepository(
      store: store,
      recipes: repository.recipes,
    );
    await favorites.load();
    final resolved = favorites.resolved();
    expect(resolved.list, hasLength(1));
    expect(resolved.staleIds, isEmpty);
    expect(
      (resolved.list.single['recipe'] as Map)['titleZh'],
      'X-T4 ES · Aerochrome v1',
    );
    expect(favorites.count, 1);
    expect(favorites.isFavorite(id), isTrue);
    expect(store.writes, 0);
    expect(await store.load(), before);
    favorites.dispose();
  });

  test('新CineStill详情保留明确胶片模拟、GFX机型及原站HTTPS图片', () async {
    const id = 'cinestill-800t-v2-a-fujifilm-recipes-for-x-trans-v-cameras';
    final recipe = await repository.findFullById(id);
    expect(recipe, isNotNull);
    expect(recipe!.params['Film Simulation'], 'Reala Ace');
    expect(recipe.models, contains('GFX100RF'));
    expect(recipe.images, hasLength(3));
    for (final image in recipe.images) {
      expect(Uri.parse(image).scheme, 'https');
      expect(cloudImageUrl(image), image);
    }
  });
}
