import 'package:film_recipe_advisor/core/community/community_controller.dart';
import 'package:film_recipe_advisor/core/favorites_repository.dart';
import 'package:film_recipe_advisor/core/recipe_repository.dart';
import 'package:film_recipe_advisor/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late RecipeRepository repo;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    repo = await RecipeRepository.load();
  });

  testWidgets('三列纯样片照片墙点击缩略图原位展开玻璃胶片票根，且左爱心/中导入/右收藏可用', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = InMemoryFavoritesStore();
    await tester.pumpWidget(
      FilmRecipeAdvisorApp(
        repository: repo,
        favoritesStore: store,
        community: CommunityController(store: MemoryDraftStore()),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.byKey(const ValueKey('library-photo-wall')), findsOneWidget);

    final firstRecipe = repo.recipes.first;
    final firstTile = find.bySemanticsLabel(
      '${firstRecipe.titleZh}，${firstRecipe.modelLabel}，查看配方',
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -180));
    await tester.pumpAndSettle();
    await tester.tap(firstTile.first);
    await tester.pumpAndSettle();

    // 验证票根标题及三颗底部按钮（左：爱心、中：导入、右：收藏）
    expect(find.text(firstRecipe.titleZh), findsOneWidget);
    expect(find.byKey(const ValueKey('ticket-like-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('ticket-import-button')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ticket-favorite-button')),
      findsOneWidget,
    );

    // 验证左右顺序：爱心 < 导入 < 收藏
    final likeX = tester.getCenter(
      find.byKey(const ValueKey('ticket-like-button')),
    ).dx;
    final importX = tester.getCenter(
      find.byKey(const ValueKey('ticket-import-button')),
    ).dx;
    final favX = tester.getCenter(
      find.byKey(const ValueKey('ticket-favorite-button')),
    ).dx;
    expect(likeX, lessThan(importX));
    expect(importX, lessThan(favX));

    // 点爱心 + 点收藏
    await tester.tap(find.byKey(const ValueKey('ticket-like-button')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ticket-favorite-button')));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.bookmark_rounded), findsOneWidget);

    // 点收起返回照片墙
    await tester.tap(find.text('收起'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ticket-import-button')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
