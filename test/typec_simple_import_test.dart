import 'package:film_recipe_advisor/core/ptp/preset_translate.dart';
import 'package:film_recipe_advisor/core/typec/preset_recovery.dart';
import 'package:film_recipe_advisor/ui/typec/import_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'typec_import_safety_test.dart'
    show TestCameraSession, TestRecoveryStore, pendingTestRecord, testRecipe;

void main() {
  Future<void> open(
    WidgetTester tester,
    TestCameraSession session,
    TestRecoveryStore store, {
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: ImportPage(
          recipe: testRecipe,
          sessionFactory: () async => session,
          attachmentProbe: () async => true,
          recoveryStore: store,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('进入自动连接，默认只显示槽位与导入，选槽不会提前写参数', (tester) async {
    final session = TestCameraSession()..invalidSlot = false;
    session.props[0xD192] = packU16(1);
    final store = TestRecoveryStore();
    await open(tester, session, store);
    expect(session.opens, 1);
    expect(find.text('连接相机并读取槽位'), findsNothing);
    expect(find.text('查看参数映射'), findsNothing);
    expect(find.text('我已了解第三方写入的风险'), findsNothing);
    expect(find.textContaining('将改动'), findsNothing);
    final button = find.widgetWithText(FilledButton, '导入');
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    await tester.tap(find.widgetWithText(ChoiceChip, 'C1 原预设'));
    await tester.pumpAndSettle();
    expect(store.records.values.single.phase, PresetRecoveryPhase.prepared);
    expect(session.writes, isEmpty);
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(session.writes, contains(0xD192));
    expect(find.text('已导入 C1'), findsOneWidget);
    expect(store.records.values.single.phase, PresetRecoveryPhase.written);
    expect(find.text('完成'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('技术详情只在更多操作中展示', (tester) async {
    final session = TestCameraSession()..invalidSlot = false;
    session.props[0xD192] = packU16(1);
    await open(tester, session, TestRecoveryStore());
    await tester.tap(find.widgetWithText(ChoiceChip, 'C1 原预设'));
    await tester.pumpAndSettle();
    expect(find.text('查看参数映射'), findsNothing);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('查看参数映射'), findsOneWidget);
    expect(find.textContaining('将改动'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('再次进入可直接导入，保留上次成功备份且不弹删除确认', (tester) async {
    final session = TestCameraSession()..invalidSlot = false;
    session.props[0xD192] = packU16(1);
    final store = TestRecoveryStore();
    await open(tester, session, store);
    await tester.tap(find.widgetWithText(ChoiceChip, 'C1 原预设'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '导入'));
    await tester.pumpAndSettle();
    final original = store.records.values.single;
    expect(original.phase, PresetRecoveryPhase.written);
    await tester.pumpWidget(const SizedBox());

    await open(tester, session, store);
    expect(session.opens, 2);
    expect(find.widgetWithText(ChoiceChip, 'C1 原预设'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'C1 原预设'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(store.records, hasLength(2));
    expect(store.records[original.id], same(original));
    expect(original.backup.props[0xD192], orderedEquals(packU16(1)));
    final next = store.records.values.singleWhere((r) => r.id != original.id);
    expect(next.backup.props[0xD192], orderedEquals(packU16(11)));
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, '导入'))
          .onPressed,
      isNotNull,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('退出未开始的计划后重新进入会自动重读，且不写入相机参数', (tester) async {
    final session = TestCameraSession()..invalidSlot = false;
    final store = TestRecoveryStore();
    await open(tester, session, store);
    await tester.tap(find.widgetWithText(ChoiceChip, 'C1 原预设'));
    await tester.pumpAndSettle();
    final oldId = store.records.values.single.id;
    expect(store.records.values.single.phase, PresetRecoveryPhase.prepared);
    await tester.pumpWidget(const SizedBox());

    await open(tester, session, store);
    expect(store.records, isEmpty);
    await tester.tap(find.widgetWithText(ChoiceChip, 'C1 原预设'));
    await tester.pumpAndSettle();
    expect(store.records.values.single.id, isNot(oldId));
    expect(session.writes, isEmpty);
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('未完成导入只提示恢复原设置，点击后自动回到选槽', (tester) async {
    final session = TestCameraSession()..invalidSlot = false;
    final store = TestRecoveryStore()..records['pending'] = pendingTestRecord();
    await open(tester, session, store);
    expect(find.text('恢复原设置'), findsOneWidget);
    expect(find.text('查看参数映射'), findsNothing);
    expect(session.writes, isEmpty);
    await tester.tap(find.text('恢复原设置'));
    await tester.pumpAndSettle();
    expect(store.records, isEmpty);
    expect(session.props[0xD192], orderedEquals(packU16(1)));
    expect(find.widgetWithText(ChoiceChip, 'C1 原预设'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('旧失败记录可重新核验，保留备份并回到选槽，不重写参数', (tester) async {
    final session = TestCameraSession()..invalidSlot = false;
    final original = pendingTestRecord();
    final store = TestRecoveryStore()..records[original.id] = original;
    await open(tester, session, store);
    await tester.tap(find.text('重新核验当前状态'));
    await tester.pumpAndSettle();
    expect(store.records[original.id]!.phase, PresetRecoveryPhase.written);
    expect(store.records[original.id]!.backup, same(original.backup));
    expect(session.writes, isEmpty);
    expect(find.text('重新核验当前状态'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, 'C1 原预设'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('小屏大字体可直接选槽并点击底部导入', (tester) async {
    final session = TestCameraSession()..invalidSlot = false;
    session.props[0xD192] = packU16(1);
    await open(
      tester,
      session,
      TestRecoveryStore(),
      size: const Size(320, 568),
      textScale: 1.35,
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.widgetWithText(ChoiceChip, 'C1 原预设'));
    await tester.pumpAndSettle();
    final button = find.widgetWithText(FilledButton, '导入').hitTestable();
    expect(button, findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('已导入 C1'), findsOneWidget);
    expect(find.text('完成').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
