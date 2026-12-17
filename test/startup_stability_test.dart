import 'package:film_recipe_advisor/core/community/community_controller.dart';
import 'package:film_recipe_advisor/core/favorites.dart' show JsonMap;
import 'package:film_recipe_advisor/core/favorites_repository.dart';
import 'package:film_recipe_advisor/core/recipe_repository.dart';
import 'package:film_recipe_advisor/main.dart';
import 'package:film_recipe_advisor/ui/community/my_recipes_page.dart';
import 'package:film_recipe_advisor/ui/library/library_page.dart';
import 'package:film_recipe_advisor/ui/play/play_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FailingLoadStore implements FavoritesStore {
  @override
  Future<List<JsonMap>> load() async => throw StateError('storage corrupted');

  @override
  Future<void> save(List<JsonMap> list) async {}
}

class _FailingSaveStore implements FavoritesStore {
  _FailingSaveStore([this.entries = const []]);
  final List<JsonMap> entries;

  @override
  Future<List<JsonMap>> load() async => entries;

  @override
  Future<void> save(List<JsonMap> list) async =>
      throw StateError('disk full');
}

void main() {
  late RecipeRepository repo;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    repo = await RecipeRepository.load();
  });

  test('FavoritesRepository.toggle 与 removeMany 在写入失败时回滚内存态', () async {
    final first = repo.recipes.first;
    final store = _FailingSaveStore();
    final favorites = FavoritesRepository(
      store: store,
      recipes: repo.favoritesIndex,
    )..hydrate(const []);

    await expectLater(favorites.toggle(first), throwsA(isA<StateError>()));
    expect(favorites.isFavorite(first.id), isFalse);
    expect(favorites.count, 0);

    final seeded = FavoritesRepository(
      store: _FailingSaveStore([
        {'id': first.id, 'source': 'library', 'savedAt': 1000},
      ]),
      recipes: repo.favoritesIndex,
    );
    await seeded.load();
    expect(seeded.count, 1);

    await expectLater(
      seeded.removeMany([first.id]),
      throwsA(isA<StateError>()),
    );
    expect(seeded.count, 1);
    expect(seeded.isFavorite(first.id), isTrue);
  });

  testWidgets('收藏存储读取异常时启动仍能降级进入首页', (tester) async {
    await tester.pumpWidget(
      FilmRecipeAdvisorApp(
        repository: repo,
        favoritesStore: _FailingLoadStore(),
        community: CommunityController(store: MemoryDraftStore()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(LibraryPage), findsOneWidget);
    expect(find.text('配方数据加载失败'), findsNothing);
  });

  testWidgets('HomeShell 冷启动仅挂载配方库，切换后再懒挂载玩法与我的配方', (tester) async {
    await tester.pumpWidget(
      FilmRecipeAdvisorApp(
        repository: repo,
        favoritesStore: InMemoryFavoritesStore(),
        community: CommunityController(store: MemoryDraftStore()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(LibraryPage), findsOneWidget);
    expect(find.byType(PlayPage), findsNothing);
    expect(find.byType(MyRecipesPage), findsNothing);

    await tester.tap(find.byIcon(Icons.auto_awesome_outlined));
    await tester.pumpAndSettle();
    expect(find.byType(PlayPage), findsOneWidget);
    expect(find.byType(MyRecipesPage), findsNothing);

    await tester.tap(find.byIcon(Icons.bookmark_outline_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(MyRecipesPage), findsOneWidget);
  });

  test('RecipeRepository 并行加载后详情 O(1) 查询正常命中静态与收录配方', () async {
    final loaded = await RecipeRepository.load();
    final staticFirst = loaded.staticRecipes.first;
    final fullStatic = await loaded.findFullById(staticFirst.id);
    expect(fullStatic, isNotNull);
    expect(fullStatic!.id, staticFirst.id);

    if (loaded.curatedRecipes.isNotEmpty) {
      final curatedFirst = loaded.curatedRecipes.first;
      final fullCurated = await loaded.findFullById(curatedFirst.id);
      expect(fullCurated, isNotNull);
      expect(fullCurated!.id, curatedFirst.id);
    }

    expect(await loaded.findFullById('non-existent-id'), isNull);
  });

  test('真实后台 Isolate 路径加载不捕获不可发送对象，完整返回静态与收录配方', () async {
    final loaded = await RecipeRepository.loadInIsolateForTest();
    expect(loaded.staticRecipes, isNotEmpty);
    expect(loaded.recipes.length, greaterThanOrEqualTo(loaded.staticRecipes.length));
  });
}
