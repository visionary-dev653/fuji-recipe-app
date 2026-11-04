/// 控制解码与成片记录的 IO 完成顺序，验证真实导入页的异步状态。
library;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:film_recipe_advisor/core/frame_layouts.g.dart';
import 'package:film_recipe_advisor/core/output_registry.dart';
import 'package:film_recipe_advisor/core/watermark.dart';
import 'package:film_recipe_advisor/ui/import/frame_painter.dart';
import 'package:film_recipe_advisor/ui/import/import_page.dart';
import 'package:film_recipe_advisor/ui/import/watermark_painter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

class _PhotoPicker extends ImagePicker {
  _PhotoPicker(this.bytes);

  final Uint8List bytes;
  final List<Uint8List> nextPhotos = [];
  int calls = 0;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    calls++;
    // 模拟 Android MediaStore 的数字文件名，不能走成片文件名前缀捷径。
    return XFile.fromData(
      nextPhotos.isEmpty ? bytes : nextPhotos.removeAt(0),
      path: '1000079626.png',
    );
  }
}

class _DelayedOutputStore implements OutputRegistryStore {
  final loaded = Completer<List<OutputRecord>>();
  int reads = 0;

  @override
  Future<List<OutputRecord>> load() {
    reads++;
    return loaded.future;
  }

  @override
  Future<void> save(List<OutputRecord> records) async {}
}

/// 全部是小尺寸的真实位图；预先在真实异步区创建，解码边界返回独立句柄。
/// 不替换选款、计划、令牌或画笔业务逻辑。
class _Images {
  static const sourceWidth = 400;
  static const sourceHeight = 300;
  static const largeSourceWidth = 640;
  static const largeSourceHeight = 480;

  late final Uint8List photoBytes;
  late final Uint8List largePhotoBytes;
  late final Uint8List logoBytes;
  late final Uint8List paperBytes;
  final Map<String, ui.Image> _images = {};

  int logoWidthFor(int width, int height) => buildWatermarkPlan({
    'footerStyle': 'editorial',
    'borderWidth': 'medium',
    'sourceWidth': width,
    'sourceHeight': height,
  }).brandLogoWidth.ceil();

  int get photoTargetA {
    final key = defaultFrameKeyOf(defaultStyleGroup);
    final plan = buildSocialFramePlan({
      'frameKey': key,
      'frameLayout': socialFrameLayouts[key],
      'sourceWidth': sourceWidth,
      'sourceHeight': sourceHeight,
    });
    return (plan.toJson()['photoWidth']! as num)
        .ceil()
        .clamp(1, sourceWidth)
        .toInt();
  }

  Future<ui.Image> _solid(int width, int height, Color color) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = color,
    );
    final picture = recorder.endRecording();
    try {
      return await picture
          .toImage(width, height)
          .timeout(const Duration(seconds: 5));
    } finally {
      picture.dispose();
    }
  }

  Future<Uint8List> _png(ui.Image image) async =>
      (await image
              .toByteData(format: ui.ImageByteFormat.png)
              .timeout(const Duration(seconds: 5)))!
          .buffer
          .asUint8List();

  Future<void> load() async {
    final photo = await _solid(
      sourceWidth,
      sourceHeight,
      const Color(0xFF2255CC),
    );
    final logo = await _solid(32, 8, const Color(0xFF222222));
    final paper = await _solid(8, 8, const Color(0xFFF4F2EF));
    _images['photo:null'] = photo;
    _images['photo:$sourceWidth'] = photo;
    final largePhoto = await _solid(
      largeSourceWidth,
      largeSourceHeight,
      const Color(0xFF2255CC),
    );
    _images['largePhoto:null'] = largePhoto;
    _images['largePhoto:$largeSourceWidth'] = largePhoto;
    _images['photo:$photoTargetA'] = await _solid(
      photoTargetA,
      (photoTargetA * sourceHeight / sourceWidth).round(),
      const Color(0xFF2255CC),
    );
    _images['paper:null'] = paper;
    _images['logo:512'] = await _solid(512, 128, const Color(0xFF222222));
    for (final width in [
      logoWidthFor(sourceWidth, sourceHeight),
      logoWidthFor(largeSourceWidth, largeSourceHeight),
    ]) {
      _images['logo:$width'] = await _solid(
        width,
        (width / 4).ceil(),
        const Color(0xFF222222),
      );
    }
    photoBytes = await _png(photo);
    largePhotoBytes = await _png(largePhoto);
    logoBytes = await _png(logo);
    paperBytes = await _png(paper);
    logo.dispose();
  }

  String requestKey(Uint8List bytes, int? width) {
    final kind = listEquals(bytes, photoBytes)
        ? 'photo'
        : listEquals(bytes, largePhotoBytes)
        ? 'largePhoto'
        : listEquals(bytes, logoBytes)
        ? 'logo'
        : 'paper';
    return '$kind:$width';
  }

  ui.Image clone(String key) {
    final image = _images[key];
    if (image == null) {
      throw StateError('Unexpected image decode request: $key');
    }
    return image.clone();
  }

  void dispose() {
    for (final image in _images.values.toSet()) {
      image.dispose();
    }
  }
}

class _PreviewAssets extends CachingAssetBundle {
  _PreviewAssets(this.images);

  final _Images images;

  @override
  Future<ByteData> load(String key) async {
    if (key == 'assets/brand/fujifilm-logo.png') {
      return ByteData.sublistView(images.logoBytes);
    }
    if (key.startsWith('assets/frames/')) {
      return ByteData.sublistView(images.paperBytes);
    }
    return rootBundle.load(key);
  }

  // 款式卡片与 AssetManifest 继续走正常 Flutter 资产链路。
  @override
  Future<ui.ImmutableBuffer> loadBuffer(String key) =>
      rootBundle.loadBuffer(key);

  @override
  Future<String> loadString(String key, {bool cache = true}) =>
      rootBundle.loadString(key, cache: cache);
}

class _ControlledDecoder {
  _ControlledDecoder(this.images);

  final _Images images;
  final List<String> requests = [];
  String? heldKey;
  Completer<ui.Image>? heldResult;

  void holdPhotoAt(int width) {
    heldKey = 'photo:$width';
    heldResult = Completer<ui.Image>();
  }

  void holdLogoAt(int width) {
    heldKey = 'logo:$width';
    heldResult = Completer<ui.Image>();
  }

  Future<ui.Image> decode(Uint8List bytes, int? width) {
    final key = images.requestKey(bytes, width);
    requests.add(key);
    if (key == heldKey) return heldResult!.future;
    return Future.value(images.clone(key));
  }

  void release() {
    final result = heldResult;
    final key = heldKey;
    if (result == null || result.isCompleted || key == null) return;
    if (!requests.contains(key)) return;
    heldKey = null;
    result.complete(images.clone(key));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Images images;

  setUpAll(() async {
    images = _Images();
    await images.load();
  });
  tearDownAll(() => images.dispose());

  final framePreview = find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter is FramePainter,
  );

  FramePainter? frameOf(WidgetTester tester) => framePreview.evaluate().isEmpty
      ? null
      : tester.widget<CustomPaint>(framePreview).painter! as FramePainter;

  final classicPreview = find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter is WatermarkPainter,
  );

  WatermarkPainter? classicOf(WidgetTester tester) =>
      classicPreview.evaluate().isEmpty
      ? null
      : tester.widget<CustomPaint>(classicPreview).painter! as WatermarkPainter;

  Future<void> flush(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }

  Future<void> waitUntil(
    WidgetTester tester,
    bool Function() ready,
    String reason,
  ) async {
    for (var attempt = 0; attempt < 100; attempt++) {
      if (ready()) return;
      await flush(tester);
    }
    expect(ready(), isTrue, reason: reason);
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(target);
      await Future<void>.delayed(const Duration(milliseconds: 10));
    });
    await tester.pump(const Duration(milliseconds: 16));
  }

  Future<void> pumpPage(
    WidgetTester tester,
    _PhotoPicker picker,
    _ControlledDecoder decoder,
    OutputRegistry registry,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: DefaultAssetBundle(
          bundle: _PreviewAssets(images),
          child: ImportPage(
            picker: picker,
            imageDecoder: decoder.decode,
            outputRegistry: registry,
          ),
        ),
      ),
    );
    await flush(tester);
  }

  Future<void> removePage(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await flush(tester);
  }

  testWidgets('复用当前照片尺寸时，也必须取消先前尚未完成的其他尺寸解码', (tester) async {
    final picker = _PhotoPicker(images.photoBytes);
    final decoder = _ControlledDecoder(images);
    await pumpPage(
      tester,
      picker,
      decoder,
      OutputRegistry(store: InMemoryOutputRegistryStore()),
    );
    try {
      await tap(tester, find.text('从相册选择照片'));
      await waitUntil(
        tester,
        () => frameOf(tester)?.photo?.width == images.photoTargetA,
        '默认拍立得应先完成目标 A 的照片解码',
      );
      final targetA = images.photoTargetA;
      const targetB = _Images.sourceWidth;
      expect(
        (targetB - targetA).abs(),
        greaterThan(targetA * 0.15),
        reason: 'A/B 必须真实跨过重解码阈值，不能因测试图片太小而绕过异步分支',
      );

      decoder.holdPhotoAt(targetB);
      await tap(tester, find.widgetWithText(ChoiceChip, '经典白边'));
      await waitUntil(
        tester,
        () => decoder.requests.contains('photo:$targetB'),
        '切到经典白边应启动并挂起目标 B 的照片解码',
      );
      expect(decoder.heldResult!.isCompleted, isFalse);

      await tap(tester, find.widgetWithText(ChoiceChip, '拍立得'));
      await waitUntil(
        tester,
        () => frameOf(tester)?.photo?.width == targetA,
        '切回默认拍立得时，当前 A 尺寸照片仍可复用',
      );
      decoder.release();
      for (var i = 0; i < 4; i++) {
        await flush(tester);
      }
      expect(
        frameOf(tester)?.photo?.width,
        targetA,
        reason: 'B 请求晚到后不能覆盖已重新选中的 A；复用现图也必须更新请求令牌',
      );
      expect(tester.takeException(), isNull);
    } finally {
      await removePage(tester);
      decoder.release();
      await flush(tester);
    }
  });

  testWidgets('首次导入等待历史成片尺寸读取完成，数字文件名也必须弹出重复加框确认', (tester) async {
    final store = _DelayedOutputStore();
    final picker = _PhotoPicker(images.photoBytes);
    final decoder = _ControlledDecoder(images);
    await pumpPage(tester, picker, decoder, OutputRegistry(store: store));
    try {
      expect(store.reads, 1);
      await tap(tester, find.text('从相册选择照片'));
      for (var i = 0; i < 4; i++) {
        await flush(tester);
      }
      expect(framePreview, findsNothing, reason: '历史记录未读完时，不得先提交照片并绕过成片尺寸判据');

      store.loaded.complete(const [
        OutputRecord(_Images.sourceWidth, _Images.sourceHeight),
      ]);
      // 若实现选择在历史记录就绪前禁用选图，记录读完后再执行同一用户操作。
      if (picker.calls == 0) {
        await flush(tester);
        await tap(tester, find.text('从相册选择照片'));
      }
      await waitUntil(
        tester,
        () => find.text('这张已经是成片了').evaluate().isNotEmpty,
        '必须等待尺寸记录后识别数字文件名的已导出成片并询问',
      );
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(picker.calls, 1);
      await tap(tester, find.widgetWithText(TextButton, '换一张'));
      expect(framePreview, findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      if (!store.loaded.isCompleted) store.loaded.complete(const []);
      await removePage(tester);
    }
  });

  testWidgets('经典白边换回原尺寸照片后，较早的慢品牌图解码不得覆盖当前品牌图', (tester) async {
    final picker = _PhotoPicker(images.photoBytes);
    final decoder = _ControlledDecoder(images);
    await pumpPage(
      tester,
      picker,
      decoder,
      OutputRegistry(store: InMemoryOutputRegistryStore()),
    );
    try {
      await tap(tester, find.text('从相册选择照片'));
      await waitUntil(
        tester,
        () => frameOf(tester)?.photo?.width == images.photoTargetA,
        '首张照片必须先完成导入，才能操作经典白边',
      );
      await tap(tester, find.widgetWithText(ChoiceChip, '经典白边'));
      final targetA = images.logoWidthFor(
        _Images.sourceWidth,
        _Images.sourceHeight,
      );
      final targetB = images.logoWidthFor(
        _Images.largeSourceWidth,
        _Images.largeSourceHeight,
      );
      expect((targetB - targetA).abs(), greaterThan(24));
      await waitUntil(
        tester,
        () => classicOf(tester)?.brandLogo?.width == targetA,
        '首张照片的经典白边应完成品牌图 A 的解码',
      );

      decoder.holdLogoAt(targetB);
      picker.nextPhotos.add(images.largePhotoBytes);
      await tap(tester, find.byTooltip('换一张'));
      await waitUntil(
        tester,
        () => decoder.requests.contains('logo:$targetB'),
        '换成不同尺寸照片后应启动并挂起品牌图 B 的解码',
      );
      expect(decoder.heldResult!.isCompleted, isFalse);

      picker.nextPhotos.add(images.photoBytes);
      await tap(tester, find.byTooltip('换一张'));
      await waitUntil(
        tester,
        () =>
            classicOf(tester)?.plan.photoWidth == _Images.sourceWidth &&
            classicOf(tester)?.photo?.width == _Images.sourceWidth,
        '第三次选择应已恢复首张照片的原尺寸与绘制计划',
      );
      expect(classicOf(tester)?.brandLogo?.width, targetA);
      decoder.release();
      for (var i = 0; i < 4; i++) {
        await flush(tester);
      }
      expect(
        classicOf(tester)?.brandLogo?.width,
        targetA,
        reason: '品牌图 B 晚返回时，不能覆盖已复用的当前尺寸 A 品牌图',
      );
      expect(picker.calls, 3);
      expect(tester.takeException(), isNull);
    } finally {
      await removePage(tester);
      decoder.release();
      await flush(tester);
    }
  });
}
