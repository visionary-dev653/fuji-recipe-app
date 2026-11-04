/// 首次导入照片必须直接拥有默认拍立得的相纸素材。
/// 只替换系统相册的 IO 边界，照片、相纸与图像解码均使用真实资源。
library;

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:film_recipe_advisor/ui/import/frame_painter.dart';
import 'package:film_recipe_advisor/ui/import/import_page.dart';
import 'package:film_recipe_advisor/ui/import/watermark_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PhotoPicker extends ImagePicker {
  _PhotoPicker(this.bytes);

  final Uint8List bytes;
  int calls = 0;
  Completer<XFile?>? nextResponse;

  XFile get photo =>
      XFile.fromData(bytes, path: 'camera-photo.jpg', mimeType: 'image/jpeg');

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    expect(source, ImageSource.gallery);
    calls++;
    final response = nextResponse;
    nextResponse = null;
    if (response != null) return response.future;
    return photo;
  }
}

/// 只控制预览直接读取的 ByteData；缩略图与清单仍读取真实 rootBundle。
class _ControlledAssetBundle extends CachingAssetBundle {
  final Map<String, Completer<ByteData>> _pending = {};
  final Map<String, int> reads = {};

  void hold(String path) => _pending[path] = Completer<ByteData>();

  void succeed(String path) {
    final request = _pending.remove(path)!;
    request.complete(ByteData.sublistView(File(path).readAsBytesSync()));
  }

  void fail(String path) => _pending
      .remove(path)!
      .completeError(StateError('delayed asset read failed: $path'));

  @override
  Future<ByteData> load(String key) {
    reads.update(key, (count) => count + 1, ifAbsent: () => 1);
    return _pending[key]?.future ?? rootBundle.load(key);
  }

  @override
  Future<ui.ImmutableBuffer> loadBuffer(String key) =>
      rootBundle.loadBuffer(key);

  @override
  Future<String> loadString(String key, {bool cache = true}) =>
      rootBundle.loadString(key, cache: cache);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  final preview = find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter is FramePainter,
  );

  FramePainter? painterOf(WidgetTester tester) {
    if (preview.evaluate().isEmpty) return null;
    return tester.widget<CustomPaint>(preview).painter! as FramePainter;
  }

  Future<void> waitUntil(WidgetTester tester, bool Function() ready) async {
    // 原生解码和 rootBundle 有真实异步工作，单纯推进 fakeAsync 时钟不会完成它们。
    // 有界等待让断言保持可复现，缺失的加载调用不会变成十分钟的测试挂起。
    for (var attempt = 0; attempt < 200; attempt++) {
      if (ready()) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> waitForFramedPreview(WidgetTester tester, {String? frameKey}) =>
      waitUntil(tester, () {
        final painter = painterOf(tester);
        return painter?.sprite != null &&
            (frameKey == null || painter!.plan['frameKey'] == frameKey);
      });

  Future<void> tapUser(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(finder);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump(const Duration(milliseconds: 16));
  }

  Future<void> flushRealWork(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> pumpImport(
    WidgetTester tester,
    _PhotoPicker picker, {
    AssetBundle? bundle,
  }) async {
    // 留出足够高度同时观察预览、款式和保存状态，避免滚动回收影响状态断言。
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: DefaultAssetBundle(
          bundle: bundle ?? rootBundle,
          child: ImportPage(picker: picker),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tapUser(tester, find.text('从相册选择照片'));
  }

  _PhotoPicker photoPicker() =>
      _PhotoPicker(File('assets/images/library-hero.jpg').readAsBytesSync());

  Future<void> chooseFrame(WidgetTester tester, String frameKey) async {
    final frame = framesOf('polaroid').firstWhere((f) => f.key == frameKey);
    final strip = find.byKey(const ValueKey('import-frames-polaroid'));
    final scrollable = find
        .descendant(of: strip, matching: find.byType(Scrollable))
        .first;
    final position = tester.state<ScrollableState>(scrollable).position;
    position.jumpTo(position.minScrollExtent);
    await tester.pump();
    final label = find.text(frame.label);
    await tester.scrollUntilVisible(
      label,
      90,
      scrollable: scrollable,
      maxScrolls: 40,
    );
    await tapUser(tester, label);
  }

  IconButton buttonOf(WidgetTester tester, String tooltip) =>
      tester.widget<IconButton>(
        find.byWidgetPredicate(
          (widget) => widget is IconButton && widget.tooltip == tooltip,
        ),
      );

  void expectStyleGroupsDisabled(WidgetTester tester) {
    for (final group in styleGroups) {
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, group.label))
            .onSelected,
        isNull,
        reason: '照片选择或保存进行中不能切换${group.label}，避免异步状态交错',
      );
    }
  }

  Future<void> disposePage(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  testWidgets('首次选择照片即呈现默认拍立得相纸，不必切换风格触发加载', (tester) async {
    final picker = photoPicker();
    await pumpImport(tester, picker);
    await waitForFramedPreview(tester);

    expect(picker.calls, 1);
    expect(preview, findsOneWidget, reason: '首次导入必须成功进入真实照片预览');
    final painter = painterOf(tester)!;
    expect(painter.plan['frameKey'], defaultFrameKeyOf(defaultStyleGroup));
    expect(painter.photo, isNotNull);
    expect(painter.sprite, isNotNull, reason: '默认拍立得的外层相纸必须随首次导入加载，不能依靠切组后才补上');
    expect(painter.sprite!.width, greaterThan(0));
    expect(painter.sprite!.height, greaterThan(0));
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '拍立得'))
          .selected,
      isTrue,
    );
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);

    expect(find.byTooltip('成片设置'), findsNothing, reason: '拍立得不展示仅经典白边生效的成片设置');
    await disposePage(tester);
  });

  testWidgets('新款相纸未完成时禁用保存，不把旧相纸和新款计划混画', (tester) async {
    final bundle = _ControlledAssetBundle();
    await pumpImport(tester, photoPicker(), bundle: bundle);
    await waitForFramedPreview(tester);
    final oldSprite = painterOf(tester)!.sprite;
    final nextKey = framesOf('polaroid')[1].key;
    final path = spriteAssetOf('polaroid', nextKey)!;
    bundle.hold(path);

    await chooseFrame(tester, nextKey);
    expect(bundle.reads[path], greaterThan(0));
    expect(find.text('正在加载边框'), findsOneWidget);
    expect(buttonOf(tester, '保存成片').onPressed, isNull);
    final pending = painterOf(tester);
    expect(
      pending?.plan['frameKey'] == nextKey &&
          identical(pending?.sprite, oldSprite),
      isFalse,
      reason: '新款加载期间不能继续使用上一款的相纸素材',
    );

    bundle.succeed(path);
    await waitForFramedPreview(tester, frameKey: nextKey);
    expect(painterOf(tester)!.plan['frameKey'], nextKey);
    expect(painterOf(tester)!.sprite, isNotNull);
    expect(buttonOf(tester, '保存成片').onPressed, isNotNull);
    expect(find.text('正在加载边框'), findsNothing);
    expect(tester.takeException(), isNull);
    await disposePage(tester);
  });

  testWidgets('过期相纸请求晚失败不能覆盖当前成功款式', (tester) async {
    final bundle = _ControlledAssetBundle();
    final defaultKey = defaultFrameKeyOf(defaultStyleGroup);
    final delayedKey = framesOf('polaroid')[1].key;
    final delayedPath = spriteAssetOf('polaroid', delayedKey)!;
    await pumpImport(tester, photoPicker(), bundle: bundle);
    await waitForFramedPreview(tester);
    bundle.hold(delayedPath);
    await chooseFrame(tester, delayedKey);
    await chooseFrame(tester, defaultKey);
    await waitForFramedPreview(tester, frameKey: defaultKey);

    bundle.fail(delayedPath);
    await flushRealWork(tester);
    expect(painterOf(tester)!.plan['frameKey'], defaultKey);
    expect(painterOf(tester)!.sprite, isNotNull);
    expect(find.textContaining('边框素材加载失败'), findsNothing);
    expect(find.text('重试边框'), findsNothing);
    expect(buttonOf(tester, '保存成片').onPressed, isNotNull);
    expect(tester.takeException(), isNull);
    await disposePage(tester);
  });

  testWidgets('切回经典白边后忽略过期相纸失败，经典设置仍可用', (tester) async {
    final bundle = _ControlledAssetBundle();
    final delayedKey = framesOf('polaroid')[1].key;
    final delayedPath = spriteAssetOf('polaroid', delayedKey)!;
    await pumpImport(tester, photoPicker(), bundle: bundle);
    await waitForFramedPreview(tester);
    bundle.hold(delayedPath);
    await chooseFrame(tester, delayedKey);
    await tapUser(tester, find.widgetWithText(ChoiceChip, '经典白边'));
    bundle.fail(delayedPath);
    await flushRealWork(tester);

    expect(
      find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter is WatermarkPainter,
      ),
      findsOneWidget,
    );
    expect(preview, findsNothing);
    expect(find.byTooltip('成片设置'), findsOneWidget);
    expect(find.text('正在加载边框'), findsNothing);
    expect(find.textContaining('边框素材加载失败'), findsNothing);
    expect(find.text('重试边框'), findsNothing);
    expect(buttonOf(tester, '保存成片').onPressed, isNotNull);
    expect(tester.takeException(), isNull);
    await disposePage(tester);
  });

  testWidgets('当前相纸加载失败后可重试，成功前不允许导出缺纸成片', (tester) async {
    final bundle = _ControlledAssetBundle();
    final path = spriteAssetOf(
      defaultStyleGroup,
      defaultFrameKeyOf(defaultStyleGroup),
    )!;
    bundle.hold(path);
    await pumpImport(tester, photoPicker(), bundle: bundle);
    await waitUntil(tester, () => find.text('正在加载边框').evaluate().isNotEmpty);
    expect(bundle.reads[path], greaterThan(0));
    bundle.fail(path);
    await flushRealWork(tester);

    expect(find.text('重试边框'), findsOneWidget);
    expect(buttonOf(tester, '保存成片').onPressed, isNull);
    await tapUser(tester, find.text('重试边框'));
    await waitForFramedPreview(tester);
    expect(painterOf(tester)!.sprite, isNotNull);
    expect(find.text('重试边框'), findsNothing);
    expect(buttonOf(tester, '保存成片').onPressed, isNotNull);
    expect(tester.takeException(), isNull);
    await disposePage(tester);
  });

  testWidgets('换照片与往返切款都重置上一张的拖动选位', (tester) async {
    final picker = photoPicker();
    await pumpImport(tester, picker);
    await waitForFramedPreview(tester);
    final defaultKey = defaultFrameKeyOf(defaultStyleGroup);
    final artwork = find.byKey(const ValueKey('import-photo-preview'));

    await tester.drag(artwork, const Offset(60, -40));
    await tester.pump();
    expect(
      (painterOf(tester)!.plan['panX'] as num).abs() +
          (painterOf(tester)!.plan['panY'] as num).abs(),
      greaterThan(0),
      reason: '先形成真实的非居中选位，才验证后续是否重置',
    );
    final previousPhoto = painterOf(tester)!.photo;
    await tapUser(tester, find.byTooltip('换一张'));
    await waitUntil(tester, () {
      final painter = painterOf(tester);
      return painter?.photo != null &&
          !identical(painter!.photo, previousPhoto) &&
          buttonOf(tester, '保存成片').onPressed != null;
    });
    expect(picker.calls, 2);
    expect(painterOf(tester)!.plan['panX'], 0);
    expect(painterOf(tester)!.plan['panY'], 0);

    await tester.drag(artwork, const Offset(-50, 30));
    await tester.pump();
    expect(
      (painterOf(tester)!.plan['panX'] as num).abs() +
          (painterOf(tester)!.plan['panY'] as num).abs(),
      greaterThan(0),
    );
    final nextKey = framesOf('polaroid')[1].key;
    await chooseFrame(tester, nextKey);
    await waitForFramedPreview(tester, frameKey: nextKey);
    await chooseFrame(tester, defaultKey);
    await waitForFramedPreview(tester, frameKey: defaultKey);
    expect(painterOf(tester)!.plan['panX'], 0);
    expect(painterOf(tester)!.plan['panY'], 0);
    expect(tester.takeException(), isNull);
    await disposePage(tester);
  });

  testWidgets('系统相册选择尚未结束时禁用风格切换', (tester) async {
    final picker = photoPicker();
    await pumpImport(tester, picker);
    await waitForFramedPreview(tester);
    final selection = Completer<XFile?>();
    picker.nextResponse = selection;

    await tapUser(tester, find.byTooltip('换一张'));
    expect(picker.calls, 2);
    expectStyleGroupsDisabled(tester);
    expect(buttonOf(tester, '保存成片').onPressed, isNull);
    await tapUser(tester, find.widgetWithText(ChoiceChip, '经典白边'));
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '拍立得'))
          .selected,
      isTrue,
    );

    selection.complete(picker.photo);
    await waitUntil(tester, () => buttonOf(tester, '保存成片').onPressed != null);
    expect(buttonOf(tester, '保存成片').onPressed, isNotNull);
    expect(tester.takeException(), isNull);
    await disposePage(tester);
  });

  testWidgets('真实成片编码后的保存IO未结束时禁用风格切换', (tester) async {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final saveBoundary = Completer<String>();
    var reachedSaveBoundary = false;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      expect(call.method, 'getApplicationDocumentsDirectory');
      reachedSaveBoundary = true;
      return saveBoundary.future;
    });
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      );
    });
    await pumpImport(tester, photoPicker());
    await waitForFramedPreview(tester);

    await tapUser(tester, find.byTooltip('保存成片'));
    await waitUntil(tester, () => reachedSaveBoundary);
    expect(reachedSaveBoundary, isTrue, reason: '使用真实预览画笔完成编码后才到达受控IO边界');
    expectStyleGroupsDisabled(tester);
    expect(buttonOf(tester, '保存成片').onPressed, isNull);

    // 不向真实磁盘或相册写入；页面应捕获 IO 失败并退出 busy 状态。
    saveBoundary.completeError(
      PlatformException(code: 'test_save_io_boundary'),
    );
    await waitUntil(tester, () => buttonOf(tester, '保存成片').onPressed != null);
    expect(buttonOf(tester, '保存成片').onPressed, isNotNull);
    expect(tester.takeException(), isNull);
    await disposePage(tester);
  });
}
