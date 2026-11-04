import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/community/community_controller.dart';
import 'package:film_recipe_advisor/core/community/recipe_definition.dart';
import 'package:film_recipe_advisor/ui/community/recipe_editor_page.dart';
import 'package:film_recipe_advisor/ui/app_theme.dart';

void main() {
  testWidgets('填写标题退出后草稿可恢复，发布服务未接通不会假成功', (tester) async {
    final store = MemoryDraftStore();
    final c = CommunityController(store: store);
    await c.load();
    final d = c.createDraft()..step = 2;
    d.recipe.cameraModel = 'X100VI';
    d.recipe.fields['filmSimulation'] = const ParameterValue.known(
      'classicChrome',
    );
    d.photos.add(
      const DraftPhoto(id: 'p', path: '/not-used.png', width: 20, height: 10),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: RecipeEditorPage(controller: c, draft: d),
      ),
    );
    await tester.enterText(find.byKey(const ValueKey('recipe-title')), '我的夏天');
    await tester.pump(const Duration(seconds: 1));
    final reload = CommunityController(store: store);
    await reload.load();
    expect(reload.drafts.single.title, '我的夏天');
    expect(find.text('发布到精选配方'), findsOneWidget);
    await tester.ensureVisible(find.text('发布到精选配方'));
    await tester.tap(find.text('发布到精选配方'));
    await tester.pumpAndSettle();
    expect(find.textContaining('投稿暂不可用'), findsWidgets);
    expect(c.published, isEmpty);
  });
  testWidgets('旧机型不显示尺寸选择，切到新机型后出现', (tester) async {
    final c = CommunityController(store: MemoryDraftStore());
    await c.load();
    final d = c.createDraft()..step = 1;
    d.recipe.cameraModel = 'X-T3';
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: RecipeEditorPage(controller: c, draft: d),
      ),
    );
    expect(find.byKey(const ValueKey('param-grainSize')), findsNothing);
    expect(find.byKey(const ValueKey('param-grainStrength')), findsOneWidget);
  });
  testWidgets('320宽和大字体参数页没有溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final c = CommunityController(store: MemoryDraftStore());
    await c.load();
    final d = c.createDraft()..step = 1;
    d.recipe.cameraModel = 'X100VI';
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.8)),
          child: RecipeEditorPage(controller: c, draft: d),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
