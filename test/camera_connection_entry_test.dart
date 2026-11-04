import 'package:film_recipe_advisor/core/recipe_repository.dart';
import 'package:film_recipe_advisor/ui/app_theme.dart';
import 'package:film_recipe_advisor/ui/library/library_page.dart';
import 'package:film_recipe_advisor/ui/play/play_page.dart';
import 'package:film_recipe_advisor/ui/typec/usb_probe_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RecipeRepository repository;

  setUpAll(() async => repository = await RecipeRepository.load());

  testWidgets('配方库仅保留 USB 连接入口，点击进入既有诊断页', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: LibraryPage(repository: repository),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('蓝牙连接相机'), findsNothing);
    expect(find.byIcon(Icons.bluetooth_rounded), findsNothing);
    await tester.tap(find.byTooltip('USB 通路诊断'));
    await tester.pumpAndSettle();
    expect(find.byType(UsbProbePage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('玩法仅保留取景分析和照片制作，不显示蓝牙连接卡片', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: PlayPage(repository: repository),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.bluetooth_connected_rounded), findsNothing);
    expect(find.text('连接富士相机'), findsNothing);
    expect(find.text('取景分析'), findsOneWidget);
    expect(find.text('导入照片'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
