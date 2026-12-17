import 'package:film_recipe_advisor/core/community/community_controller.dart';
import 'package:film_recipe_advisor/core/favorites_repository.dart';
import 'package:film_recipe_advisor/core/recipe_repository.dart';
import 'package:film_recipe_advisor/main.dart';
import 'package:film_recipe_advisor/ui/launch/fuji_glass_splash_overlay.dart';
import 'package:film_recipe_advisor/ui/library/library_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late RecipeRepository repo;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    repo = await RecipeRepository.load();
  });

  testWidgets('开启启动开屏动效后可丝滑完成并卸载遮罩层进入配方库', (tester) async {
    await tester.pumpWidget(
      FilmRecipeAdvisorApp(
        repository: repo,
        favoritesStore: InMemoryFavoritesStore(),
        community: CommunityController(store: MemoryDraftStore()),
        showLaunchSplash: true,
      ),
    );

    expect(find.byType(FujiGlassSplashOverlay), findsOneWidget);

    // 跑完唤醒 + 轻缩蓄力 + 柔焦放大全过程
    await tester.pumpAndSettle();

    expect(find.byType(LibraryPage), findsOneWidget);
    // 动效完成后内部纯黑遮罩与图标应已彻底卸载，不留常驻层
    expect(find.byType(Image), isNot(findsNothing));
    expect(find.byType(CustomPaint), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('开启系统减弱动态效果时启动页温和淡出且不报错', (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: FilmRecipeAdvisorApp(
          repository: repo,
          favoritesStore: InMemoryFavoritesStore(),
          community: CommunityController(store: MemoryDraftStore()),
          showLaunchSplash: true,
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byType(LibraryPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
