/// 只验证本地参数决策，不触发USB授权、会话或相机写入。
library;

import 'package:film_recipe_advisor/core/models.dart';
import 'package:film_recipe_advisor/ui/typec/import_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/usb_without_camera.dart';

const originalFilm = 'Acros (including +Ye, +R, or +G)';
const recipe = Recipe(
  id: 'decision-only',
  title: 'Decision Test',
  titleZh: '手动确定胶片模拟',
  category: '测试',
  date: '',
  url: '',
  models: [],
  tags: [],
  images: [],
  params: {'Film Simulation': originalFilm},
);

void main() {
  setUp(mockUsbWithoutCamera);

  testWidgets('多选原文显示为需明确选择，不能称原文未标注', (tester) async {
    tester.view.physicalSize = const Size(430, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(home: ImportPage(recipe: recipe)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.textContaining(originalFilm), findsWidgets);
    expect(find.text('这条配方未标注胶片模拟'), findsNothing);
  });

  testWidgets('显式选择解除该项待定并在映射说明保留原文', (tester) async {
    tester.view.physicalSize = const Size(430, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(home: ImportPage(recipe: recipe)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    final choice = find.widgetWithText(ChoiceChip, 'Classic Chrome');
    await tester.ensureVisible(choice);
    await tester.tap(choice);
    await tester.pumpAndSettle();
    final expand = find.text('查看参数映射');
    await tester.ensureVisible(expand);
    await tester.tap(expand);
    await tester.pumpAndSettle();
    expect(find.textContaining('用户选定「Classic Chrome」'), findsOneWidget);
    expect(find.textContaining('原文「$originalFilm」'), findsOneWidget);
    expect(find.textContaining('无法写入的参数'), findsNothing);
    expect(find.textContaining('配方未标注胶片模拟 + 用户选定'), findsNothing);
  });
}
