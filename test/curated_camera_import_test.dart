import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/models.dart';
import 'package:film_recipe_advisor/core/recipe_repository.dart';
import 'package:film_recipe_advisor/core/ptp/recipe_to_preset.dart';
import 'package:film_recipe_advisor/ui/typec/import_page.dart';

import 'support/usb_without_camera.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(mockUsbWithoutCamera);
  final cloud =
      (jsonDecode(File('docs/evidence/线上收录快照-20261018.json').readAsStringSync())
              as List)
          .cast<Map<String, dynamic>>()
          .where((r) => r['status'] == 'published')
          .toList();
  final full =
      (jsonDecode(
                File('assets/data/curated-recipes.json').readAsStringSync(),
              )['recipes']
              as List)
          .cast<Map<String, dynamic>>();

  test('云端发布配方完整同步，原名和参数不丢失', () {
    expect(full.map((r) => r['id']).toSet(), cloud.map((r) => r['id']).toSet());
    for (final source in cloud) {
      final item = full.singleWhere((r) => r['id'] == source['id']);
      for (final key in [
        'title',
        'titleZh',
        'params',
        'images',
        'models',
        'tags',
      ]) {
        expect(item[key], source[key], reason: '${source['id']} / $key');
      }
    }
  });

  test('每条收录都有唯一、短且仅含相机安全字符的名称', () {
    final names = <String>{};
    for (final item in full) {
      final name = item['cameraName'];
      expect(name, isA<String>(), reason: '${item['titleZh']} 缺相机名');
      expect(name as String, matches(RegExp(r'^[A-Z0-9 ]{1,14}$')));
      expect(names.add(name), isTrue, reason: '相机名重复：$name');
      final mapping = mapRecipeParamsToPreset(
        Map<String, String>.from(item['params'] as Map),
      );
      expect(
        mapping.hasFilmSimulation,
        item['id'] != 'cur-1790176623376-uutjy',
      );
      if (!mapping.hasFilmSimulation) {
        expect(
          mapping.unmapped.any(
            (f) => f.label == 'Film Simulation' && f.rawValue == 'Neo Classic',
          ),
          isTrue,
        );
      }
    }
  });

  test('加载详情时保留相机名称，同时保留中文展示名称', () async {
    final repo = await RecipeRepository.load();
    final recipe = await repo.findFullById('cur-1791104129310-rg19c');
    expect(recipe!.titleZh, 'CC直闪人像');
    expect(recipe.cameraName, 'CC FLASH');
    // 通过序列化入口和正式仓库两条路径验证，避免字段在归一时丢失。
    final raw = full.singleWhere((r) => r['id'] == recipe.id);
    expect(Recipe.fromJson(raw).titleZh, recipe.titleZh);
  });

  testWidgets('大理的秋天白色优先不再列为无法写入并保留两轴漂移', (tester) async {
    tester.view.physicalSize = const Size(430, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final raw = full.singleWhere((r) => r['id'] == 'cur-1790443274842-t43xi');
    final recipe = Recipe.fromJson(raw);
    final mapping = mapRecipeParamsToPreset(recipe.params);
    expect(mapping.unmapped, isEmpty);
    expect(mapping.values.whiteBalance, 0x8020);
    expect(mapping.values.wbShiftR, -2);
    expect(mapping.values.wbShiftB, 1);
    await tester.pumpWidget(MaterialApp(home: ImportPage(recipe: recipe)));
    await tester.pumpAndSettle();
    expect(find.text('大理的秋天'), findsOneWidget);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.textContaining('无法写入的参数'), findsNothing);
    await tester.ensureVisible(find.text('查看参数映射'));
    await tester.tap(find.text('查看参数映射'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('白平衡：白色优先, R-2, B+1 → 模式 0x8020'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('传输页主标题保留中文并说明实际写入的机身名', (tester) async {
    tester.view.physicalSize = const Size(430, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final raw = full.singleWhere((r) => r['id'] == 'cur-1791104129310-rg19c');
    await tester.pumpWidget(
      MaterialApp(home: ImportPage(recipe: Recipe.fromJson(raw))),
    );
    await tester.pumpAndSettle();
    expect(find.text('CC直闪人像'), findsOneWidget);
    expect(find.text('机身名称：CC FLASH'), findsNothing);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('机身名称：CC FLASH'), findsOneWidget);
    await tester.ensureVisible(find.text('查看参数映射'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看参数映射'));
    await tester.pumpAndSettle();
    expect(find.textContaining('胶片模拟：'), findsWidgets);
    expect(find.textContaining('Film Simulation：'), findsNothing);
  });
}
