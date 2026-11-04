import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/main.dart';
import 'package:film_recipe_advisor/core/community/community_controller.dart';
import 'package:film_recipe_advisor/core/favorites_repository.dart';
import 'package:film_recipe_advisor/core/recipe_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RecipeRepository repo;
  setUpAll(() async {
    repo = await RecipeRepository.load();
  });
  testWidgets('我的配方加号打开编辑页，保存后出现在草稿；旧收藏仍在', (tester) async {
    final c = CommunityController(store: MemoryDraftStore());
    await c.load();
    await tester.pumpWidget(
      FilmRecipeAdvisorApp(
        repository: repo,
        favoritesStore: InMemoryFavoritesStore(),
        community: c,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('我的配方'));
    await tester.pumpAndSettle();
    expect(find.text('收藏'), findsOneWidget);
    expect(find.text('草稿'), findsOneWidget);
    await tester.tap(find.byTooltip('发布我的配方'));
    await tester.pumpAndSettle();
    expect(find.text('从相册选择照片'), findsOneWidget);
    await tester.tap(find.byTooltip('保存并返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('草稿'));
    await tester.pumpAndSettle();
    expect(find.text('未命名配方'), findsOneWidget);
  });
  testWidgets('首页统一精选配方，保留搜索与三导航，没有独立社区入口', (tester) async {
    final c = CommunityController(store: MemoryDraftStore());
    await c.load();
    await tester.pumpWidget(
      FilmRecipeAdvisorApp(
        repository: repo,
        favoritesStore: InMemoryFavoritesStore(),
        community: c,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('社区'), findsNothing);
    expect(find.text('精选配方'), findsOneWidget);
    expect(find.byTooltip('搜索配方'), findsOneWidget);
    expect(find.byTooltip('我的配方'), findsOneWidget);
  });
  test('空机型的配方显示待确认，展示与历史条目分开保留', () {
    expect(
      repo.recipes.firstWhere((r) => r.models.isEmpty).modelLabel,
      '机型待确认',
    );
    expect(repo.recipes.length, 356);
  });
  testWidgets('从真实配方复制时保留原参数与来源，不复制原作者样片', (tester) async {
    final c = CommunityController(store: MemoryDraftStore());
    await c.load();
    await repo.findFullById(repo.recipes.first.id);
    await tester.pumpWidget(
      FilmRecipeAdvisorApp(
        repository: repo,
        favoritesStore: InMemoryFavoritesStore(),
        community: c,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('搜索配方'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('dock-search-field')),
      'CC直闪人像',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('CC直闪人像').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('以此创建我的配方'));
    await tester.pumpAndSettle();
    expect(find.text('发布我的配方'), findsOneWidget);
    expect(c.drafts.single.sourceId, isNotEmpty);
    expect(c.drafts.single.photos, isEmpty);
    expect(c.drafts.single.recipe.rawParams, isNotEmpty);
  });
}
