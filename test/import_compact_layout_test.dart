/// 编辑主界面保持固定预览与底部选款；小屏只在局部横向选择区滚动。
library;

import 'dart:io';

import 'package:film_recipe_advisor/core/output_registry.dart';
import 'package:film_recipe_advisor/core/photo_metadata.dart';
import 'package:film_recipe_advisor/ui/app_theme.dart';
import 'package:film_recipe_advisor/ui/import/frame_painter.dart';
import 'package:film_recipe_advisor/ui/import/import_page.dart';
import 'package:film_recipe_advisor/ui/import/watermark_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

class _LayoutPhotoPicker extends ImagePicker {
  final Uint8List _bytes = File('assets/images/library-hero.jpg')
      .readAsBytesSync();

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async => XFile.fromData(_bytes, path: 'layout-camera-photo.jpg');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final preview = find.byKey(const ValueKey('import-photo-preview'));
  final verticalScrollables = find.byWidgetPredicate(
    (widget) =>
        widget is Scrollable &&
        axisDirectionToAxis(widget.axisDirection) == Axis.vertical,
  );

  Future<void> flush(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }

  Future<void> waitForPhoto(WidgetTester tester) async {
    for (var attempt = 0; attempt < 200; attempt++) {
      if (preview.evaluate().isNotEmpty) {
        final painter = tester.widget<CustomPaint>(preview).painter;
        if (painter is FramePainter &&
            painter.photo != null &&
            painter.sprite != null) {
          return;
        }
      }
      await flush(tester);
    }
    fail('真实照片与默认相纸应在有限时间内完成解码');
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.runAsync(() async {
      await tester.tap(target);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump(const Duration(milliseconds: 16));
  }

  Future<void> pumpEditor(
    WidgetTester tester, {
    required Size screen,
    required double textScale,
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: ImportPage(
          picker: _LayoutPhotoPicker(),
          outputRegistry: OutputRegistry(store: InMemoryOutputRegistryStore()),
          metadataReader: (_) async => PhotoMetadata.empty,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('导入照片'), findsOneWidget);
    expect(find.text('从相册选择照片').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull, reason: '空态在小屏和放大字号下也不能溢出');
    await tap(tester, find.text('从相册选择照片'));
    await waitForPhoto(tester);
  }

  void expectInsideScreen(
    WidgetTester tester,
    Finder target,
    Size screen, {
    String? reason,
  }) {
    expect(target.hitTestable(), findsOneWidget, reason: reason);
    final bounds = tester.getRect(target);
    expect(bounds.left, greaterThanOrEqualTo(0), reason: reason);
    expect(bounds.top, greaterThanOrEqualTo(0), reason: reason);
    expect(bounds.right, lessThanOrEqualTo(screen.width), reason: reason);
    expect(bounds.bottom, lessThanOrEqualTo(screen.height), reason: reason);
  }

  for (final scenario in const [
    (screen: Size(354, 792), scale: 1.0),
    (screen: Size(390, 844), scale: 1.0),
    (screen: Size(320, 568), scale: 1.6),
    (screen: Size(320, 568), scale: 2.0),
  ]) {
    testWidgets(
      '${scenario.screen.width.toInt()}×${scenario.screen.height.toInt()}、'
      '${scenario.scale}倍字号首屏可预览、切类、选款与保存，不滚整页',
      (tester) async {
        final screen = scenario.screen;
        await pumpEditor(tester, screen: screen, textScale: scenario.scale);

        expect(find.text('艺术边框'), findsNothing);
        expect(
          styleGroups.map((group) => group.key),
          orderedEquals(['classic', 'social', 'polaroid']),
        );
        expectInsideScreen(tester, preview, screen);
        final previewBounds = tester.getRect(preview);
        expect(previewBounds.width, greaterThanOrEqualTo(100));
        expect(previewBounds.height, greaterThanOrEqualTo(100));
        expect(
          find.ancestor(of: preview, matching: verticalScrollables),
          findsNothing,
          reason: '预览不能跟随整页纵向列表滚走',
        );
        for (final tooltip in ['换一张', '保存成片']) {
          final action = find.byTooltip(tooltip);
          expectInsideScreen(tester, action, screen);
          expect(
            tester
                .widget<IconButton>(
                  find.byWidgetPredicate(
                    (widget) =>
                        widget is IconButton && widget.tooltip == tooltip,
                  ),
                )
                .onPressed,
            isNotNull,
          );
        }

        final category = find.widgetWithText(ChoiceChip, '拍立得');
        if (scenario.scale == 1) {
          for (final label in ['经典白边', '社交卡', '拍立得']) {
            expectInsideScreen(
              tester,
              find.widgetWithText(ChoiceChip, label),
              screen,
              reason: '正常字号下三种分类应在首屏同时可见',
            );
          }
        } else {
          // 大字允许分类局部横滚，但不能牵动固定照片预览。
          await tester.ensureVisible(category);
          await tester.pump(const Duration(milliseconds: 200));
          expectInsideScreen(tester, category, screen);
          expect(tester.getRect(preview), previewBounds);
        }
        expect(
          previewBounds.bottom,
          lessThanOrEqualTo(tester.getRect(category).top),
          reason: '照片应完整留在底部编辑区域上方，不能被分类栏覆盖',
        );

        final firstFrame = framesOf('polaroid').first;
        final secondFrame = framesOf('polaroid')[1];
        expectInsideScreen(tester, find.text(firstFrame.label), screen);
        expectInsideScreen(tester, find.text(secondFrame.label), screen);
        await tap(tester, find.text(secondFrame.label));
        await waitForPhoto(tester);
        expect(
          (tester.widget<CustomPaint>(preview).painter! as FramePainter)
              .plan['frameKey'],
          secondFrame.key,
          reason: '首屏可直接选择第二款，不能只呈现不可操作的缩略图',
        );
        final horizontal = find
            .ancestor(
              of: find.text(secondFrame.label),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    axisDirectionToAxis(widget.axisDirection) ==
                        Axis.horizontal,
              ),
            )
            .first;
        final beforeScroll = tester.getRect(preview);
        await tester.drag(horizontal, const Offset(-100, 0));
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.getRect(preview), beforeScroll);
        expect(tester.takeException(), isNull);

        final classic = find.widgetWithText(ChoiceChip, '经典白边');
        await tester.ensureVisible(classic);
        await tester.pump(const Duration(milliseconds: 200));
        await tap(tester, classic);
        expect(
          tester.widget<CustomPaint>(preview).painter,
          isA<WatermarkPainter>(),
        );
        expectInsideScreen(tester, find.byTooltip('成片设置'), screen);
        expectInsideScreen(tester, find.byTooltip('保存成片'), screen);
        expect(tester.takeException(), isNull);
        await tap(tester, find.byTooltip('成片设置'));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(
          find.text('显示拍摄时间'),
          findsNothing,
          reason: '参考三栏页脚无时间，不应再提供无效开关',
        );
        expect(find.text('显示参数'), findsOneWidget);
        final emptyMetadata = find.text('这张照片未包含可读取的拍摄信息');
        await tester.ensureVisible(emptyMetadata);
        await tester.pump();
        expect(emptyMetadata.hitTestable(), findsOneWidget);
        expect(find.byType(TextField), findsNothing);
        expect(find.byType(TextFormField), findsNothing);
        expect(
          find.byType(EditableText),
          findsNothing,
          reason: '照片技术信息来自EXIF，不能在设置中手填演示值',
        );
        expect(tester.takeException(), isNull, reason: '只读设置在小屏和大字下不溢出');
        final done = find.byTooltip('完成设置');
        await tester.ensureVisible(done);
        await tester.pumpAndSettle();
        await tap(tester, done);
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
        expect(
          (tester.widget<CustomPaint>(preview).painter! as WatermarkPainter)
              .plan
              .author,
          isEmpty,
        );
        expect(
          (tester.widget<CustomPaint>(preview).painter! as WatermarkPainter)
              .footerLayout!
              .texts
              .map((line) => line.text),
          isEmpty,
          reason: '无EXIF时成片不显示虚构的相机、镜头、参数或署名',
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  }

  testWidgets('横屏只读设置可触达，缺少EXIF不出现输入框或虚构信息', (tester) async {
    await pumpEditor(tester, screen: const Size(390, 844), textScale: 1);
    await tap(tester, find.widgetWithText(ChoiceChip, '经典白边'));
    await tap(tester, find.byTooltip('成片设置'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(BottomSheet), findsOneWidget);

    tester.view.physicalSize = const Size(640, 360);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull, reason: '只读信息弹层与固定编辑区在横屏不能溢出');

    final emptyMetadata = find.text('这张照片未包含可读取的拍摄信息');
    await tester.ensureVisible(emptyMetadata);
    await tester.pump();
    expect(emptyMetadata.hitTestable(), findsOneWidget);
    expect(tester.getRect(emptyMetadata).bottom, lessThanOrEqualTo(360));
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(TextFormField), findsNothing);
    expect(find.byType(EditableText), findsNothing);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    final done = find.byTooltip('完成设置');
    await tester.ensureVisible(done);
    await tester.pumpAndSettle();
    await tap(tester, done);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(
      (tester.widget<CustomPaint>(preview).painter! as WatermarkPainter)
          .plan
          .author,
      isEmpty,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('真实应用主题下保存按钮图标与深色底至少保持4.5比1对比度', (tester) async {
    await pumpEditor(
      tester,
      screen: const Size(390, 844),
      textScale: 1,
      theme: AppTheme.light,
    );
    final save = find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == '保存成片',
    );
    expect(tester.widget<IconButton>(save).onPressed, isNotNull);
    final icon = find.descendant(
      of: save,
      matching: find.byIcon(Icons.ios_share_rounded),
    );
    expect(icon, findsOneWidget);
    final element = tester.element(icon);
    final foreground = IconTheme.of(element).color;
    final background = Theme.of(element).colorScheme.primary;
    expect(foreground, isNotNull);
    final actualForeground = Color.alphaBlend(foreground!, background);
    final foregroundLuminance = actualForeground.computeLuminance();
    final backgroundLuminance = background.computeLuminance();
    final lighter = foregroundLuminance > backgroundLuminance
        ? foregroundLuminance
        : backgroundLuminance;
    final darker = foregroundLuminance < backgroundLuminance
        ? foregroundLuminance
        : backgroundLuminance;
    final contrast = (lighter + 0.05) / (darker + 0.05);
    expect(
      contrast,
      greaterThanOrEqualTo(4.5),
      reason:
          'AppBar的墨色IconTheme不能使深色保存按钮内的图标消失；'
          '应读取最终继承的图标色，不能只检查按钮声明的style',
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
