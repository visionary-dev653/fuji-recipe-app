/// 运行产品页面，生成本机 Flutter 渲染证据；不模拟云端发布。
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/ui/community/my_recipes_page.dart';
import 'package:film_recipe_advisor/core/recipe_repository.dart';
import 'package:film_recipe_advisor/core/favorites_repository.dart';
import 'package:film_recipe_advisor/core/community/community_controller.dart';
import 'package:film_recipe_advisor/ui/community/recipe_editor_page.dart';
import 'package:film_recipe_advisor/ui/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final data = ByteData.sublistView(
      File('/System/Library/Fonts/Supplemental/Arial Unicode.ttf')
          .readAsBytesSync(),
    );
    for (final family in ['PreviewChinese', 'Ahem', 'Roboto', 'sans-serif']) {
      await (FontLoader(family)..addFont(Future.value(data))).load();
    }
    await (FontLoader('MaterialIcons')..addFont(
          Future.value(
            ByteData.sublistView(
              File(
                '/Volumes/mac外置尿袋/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
              ).readAsBytesSync(),
            ),
          ),
        ))
        .load();
  });
  testWidgets('渲染我的配方、照片与参数编辑页', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final key = GlobalKey();
    final c = CommunityController(store: MemoryDraftStore());
    await c.load();
    final repo = await tester.runAsync(() => RecipeRepository.load());
    Future<void> save(String name) async {
      await tester.pumpAndSettle();
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        File('docs/evidence/community-20261024/$name.png')
            .writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    final favorites = FavoritesRepository(
      store: InMemoryFavoritesStore(),
      recipes: repo!.recipes,
    );
    await favorites.load();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light.copyWith(
            appBarTheme: AppTheme.light.appBarTheme.copyWith(
              titleTextStyle: AppTheme.light.appBarTheme.titleTextStyle!
                  .copyWith(fontFamily: 'PreviewChinese'),
            ),
          ),
          home: MyRecipesPage(
            repository: repo,
            favorites: favorites,
            community: c,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await save('my-recipes');
    final d = c.createDraft();
    d.recipe.cameraModel = 'X100VI';
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light.copyWith(
            appBarTheme: AppTheme.light.appBarTheme.copyWith(
              titleTextStyle: AppTheme.light.appBarTheme.titleTextStyle!
                  .copyWith(fontFamily: 'PreviewChinese'),
            ),
          ),
          home: RecipeEditorPage(controller: c, draft: d),
        ),
      ),
    );
    await save('editor-photos');
    await tester.pumpWidget(const SizedBox.shrink());
    d.step = 1;
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light.copyWith(
            appBarTheme: AppTheme.light.appBarTheme.copyWith(
              titleTextStyle: AppTheme.light.appBarTheme.titleTextStyle!
                  .copyWith(fontFamily: 'PreviewChinese'),
            ),
          ),
          home: RecipeEditorPage(controller: c, draft: d),
        ),
      ),
    );
    await save('editor-parameters');
    await tester.pumpWidget(const SizedBox.shrink());
    d.step = 2;
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light.copyWith(
            appBarTheme: AppTheme.light.appBarTheme.copyWith(
              titleTextStyle: AppTheme.light.appBarTheme.titleTextStyle!
                  .copyWith(fontFamily: 'PreviewChinese'),
            ),
          ),
          home: RecipeEditorPage(controller: c, draft: d),
        ),
      ),
    );
    await save('editor-preview');
  });
}
