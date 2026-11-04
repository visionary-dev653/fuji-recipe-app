/// 导入照片的 EXIF 信息与照片一起提交，不允许手填或沿用前一张信息。
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:film_recipe_advisor/core/output_registry.dart';
import 'package:film_recipe_advisor/core/photo_metadata.dart';
import 'package:film_recipe_advisor/ui/import/frame_painter.dart';
import 'package:film_recipe_advisor/ui/import/import_page.dart';
import 'package:film_recipe_advisor/ui/import/watermark_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

const _firstMetadata = PhotoMetadata(
  cameraModel: 'FUJIFILM X-H2',
  lensModel: 'XF 16-80mm F4 R OIS WR',
  paramsText: '48mm f/6.3 1/5400s ISO500',
  author: '照片原始作者',
);

class _QueuedPicker extends ImagePicker {
  final responses = <XFile?>[];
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
    expect(source, ImageSource.gallery);
    calls++;
    if (responses.isEmpty) throw StateError('测试未安排下一次相册选择');
    return responses.removeAt(0);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final preview = find.byKey(const ValueKey('import-photo-preview'));
  final firstBytes = File('assets/images/library-hero.jpg').readAsBytesSync();
  final secondBytes = File('assets/images/library-hero-comparison.jpg')
      .readAsBytesSync();

  XFile firstPhoto() => XFile.fromData(
    firstBytes,
    path: 'camera-original-first.jpg',
    mimeType: 'image/jpeg',
  );

  XFile secondPhoto({bool ownOutput = false}) => XFile.fromData(
    secondBytes,
    path: ownOutput ? 'film_recipe_second.png' : 'camera-original-second.jpg',
    mimeType: 'image/jpeg',
  );

  Future<void> flush(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }

  Future<void> waitUntil(
    WidgetTester tester,
    bool Function() ready,
    String reason,
  ) async {
    for (var attempt = 0; attempt < 200; attempt++) {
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
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump(const Duration(milliseconds: 16));
  }

  CustomPainter? currentPainter(WidgetTester tester) =>
      preview.evaluate().isEmpty
      ? null
      : tester.widget<CustomPaint>(preview).painter;

  WatermarkPainter? classicPainter(WidgetTester tester) {
    final painter = currentPainter(tester);
    return painter is WatermarkPainter ? painter : null;
  }

  bool importReady(WidgetTester tester) {
    final painter = currentPainter(tester);
    final photoReady = painter is WatermarkPainter
        ? painter.photo != null
        : painter is FramePainter &&
              painter.photo != null &&
              painter.sprite != null;
    final button = find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == '换一张',
    );
    return photoReady &&
        button.evaluate().isNotEmpty &&
        tester.widget<IconButton>(button).onPressed != null;
  }

  Future<void> waitForImport(WidgetTester tester) => waitUntil(
    tester,
    () => importReady(tester),
    '真实照片、默认边框及元数据读取应在有限时间内提交完成',
  );

  Future<void> pumpEditor(
    WidgetTester tester,
    _QueuedPicker picker, [
    Future<PhotoMetadata> Function(Uint8List)? reader,
  ]) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await flush(tester);
    });
    final registry = OutputRegistry(store: InMemoryOutputRegistryStore());
    // null 分支故意不传 metadataReader，覆盖产品默认后台解析路径。
    final page = reader == null
        ? ImportPage(picker: picker, outputRegistry: registry)
        : ImportPage(
            picker: picker,
            metadataReader: reader,
            outputRegistry: registry,
          );
    await tester.pumpWidget(MaterialApp(home: page));
    await tester.pump(const Duration(milliseconds: 400));
    await tap(tester, find.text('从相册选择照片'));
    await waitForImport(tester);
    await tap(tester, find.widgetWithText(ChoiceChip, '经典白边'));
    await waitUntil(
      tester,
      () => classicPainter(tester)?.photo != null && importReady(tester),
      '切入经典白边后应使用真实照片的 WatermarkPainter',
    );
  }

  List<String> footerTexts(WidgetTester tester) =>
      classicPainter(tester)!.footerLayout!.texts
          .map((line) => line.text)
          .toList();

  void expectFirstMetadata(WidgetTester tester) {
    final painter = classicPainter(tester)!;
    expect(painter.plan.cameraModel, _firstMetadata.cameraModel);
    expect(painter.plan.paramsText, _firstMetadata.paramsText);
    expect(painter.plan.author, _firstMetadata.author);
    expect(
      footerTexts(tester),
      containsAll([
        _firstMetadata.cameraModel,
        _firstMetadata.lensModel,
        _firstMetadata.paramsText,
        _firstMetadata.author,
      ]),
      reason: '镜头与摄影信息必须进入实际预览/导出共用页脚，不能只显示在信息弹层',
    );
  }

  void expectNoMetadata(WidgetTester tester) {
    final painter = classicPainter(tester)!;
    expect(painter.photo, isNotNull);
    expect(painter.plan.cameraModel, isEmpty);
    expect(painter.plan.paramsText, isEmpty);
    expect(painter.plan.author, isEmpty);
    expect(footerTexts(tester), isEmpty);
    expect(painter.footerLayout!.dividers, isEmpty);
    expect(find.byTooltip('保存成片').hitTestable(), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (widget) => widget is IconButton && widget.tooltip == '保存成片',
            ),
          )
          .onPressed,
      isNotNull,
      reason: '缺少或读取失败的EXIF不能阻止正常照片导入/保存',
    );
  }

  Future<void> openSettings(WidgetTester tester) async {
    await tap(tester, find.byTooltip('成片设置'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(BottomSheet), findsOneWidget);
  }

  Future<void> closeSettings(WidgetTester tester) async {
    await tap(tester, find.byTooltip('完成设置'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(BottomSheet), findsNothing);
  }

  testWidgets('默认后台EXIF读取器将真实JPEG字段绑定成片，同尺寸无EXIF换图清空信息', (tester) async {
    XFile fixturePhoto(String name) => XFile.fromData(
      File('test/fixtures/photo_metadata/$name.jpg').readAsBytesSync(),
      path: 'original-$name.jpg',
      mimeType: 'image/jpeg',
    );
    final picker = _QueuedPicker()
      ..responses.addAll([
        fixturePhoto('full-little'),
        fixturePhoto('no-exif'),
      ]);

    // 不注入 metadataReader 或 imageDecoder，运行真实 JPEG 解码与后台 isolate。
    await pumpEditor(tester, picker);
    final first = classicPainter(tester)!;
    expect(first.photo, isNotNull);
    expect(first.plan.photoWidth, 96);
    expect(first.plan.photoHeight, 64);
    expect(first.plan.cameraModel, 'FUJIFILM X-H2');
    expect(first.plan.paramsText, '48mm f/6.3 1/5400s ISO500 +0.33EV');
    expect(first.plan.author, 'Sanxia');
    expect(
      footerTexts(tester),
      orderedEquals([
        'FUJIFILM X-H2',
        '17-70mm F/2.8 DiIII-A VC RXD B070X',
        '48mm f/6.3 1/5400s ISO500 +0.33EV',
        'Sanxia',
      ]),
      reason:
          '原始 JPEG 中的 Model、LensModel、曝光字段和 Artist'
          '必须经产品默认读取器进入实际成片画笔',
    );

    await openSettings(tester);
    for (final value in [
      'FUJIFILM X-H2',
      '17-70mm F/2.8 DiIII-A VC RXD B070X',
      '48mm f/6.3 1/5400s ISO500 +0.33EV',
      'Sanxia',
    ]) {
      expect(find.text(value), findsOneWidget);
    }
    expect(find.byType(EditableText), findsNothing);
    await closeSettings(tester);

    await tap(tester, find.byTooltip('换一张'));
    await waitForImport(tester);
    final second = classicPainter(tester)!;
    expect(picker.calls, 2);
    expect(second.photo, isNot(same(first.photo)));
    expect(second.plan.photoWidth, first.plan.photoWidth);
    expect(second.plan.photoHeight, first.plan.photoHeight);
    expect(second.plan.canvasWidth, first.plan.canvasWidth);
    expect(second.plan.canvasHeight, first.plan.canvasHeight);
    expect(find.text('这张已经是成片了'), findsNothing, reason: '未保存的同尺寸原图不能被当作历史成片拦截');
    expectNoMetadata(tester);
    await openSettings(tester);
    expect(find.text('这张照片未包含可读取的拍摄信息'), findsOneWidget);
    for (final absent in ['机型', '镜头型号', '参数', '作者署名']) {
      expect(find.text(absent), findsNothing);
    }
    expect(find.byType(EditableText), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('EXIF读取值绑定实际成片，镜头/曝光/署名只读，参数开关不改变原值', (tester) async {
    final picker = _QueuedPicker()..responses.add(firstPhoto());
    final readBytes = <Uint8List>[];
    await pumpEditor(tester, picker, (bytes) async {
      readBytes.add(bytes);
      return _firstMetadata;
    });
    expect(readBytes, hasLength(1));
    expect(
      readBytes.single,
      orderedEquals(firstBytes),
      reason: '必须读取本次选择的原图字节，不能从演示数据或渲染图推断参数',
    );
    expectFirstMetadata(tester);
    await openSettings(tester);
    for (final label in ['机型', '镜头型号', '参数', '作者署名']) {
      expect(find.text(label), findsOneWidget);
    }
    for (final value in [
      _firstMetadata.cameraModel,
      _firstMetadata.lensModel,
      _firstMetadata.paramsText,
      _firstMetadata.author,
    ]) {
      expect(find.text(value), findsOneWidget);
    }
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(TextFormField), findsNothing);
    expect(
      find.byType(EditableText),
      findsNothing,
      reason: '摄影技术信息和署名只能来自照片，不能提供手工修改入口',
    );
    expect(find.text('这张照片未包含可读取的拍摄信息'), findsNothing);
    await tap(tester, find.widgetWithText(SwitchListTile, '显示参数'));
    await closeSettings(tester);
    final painter = classicPainter(tester)!;
    expect(painter.plan.showParams, isFalse);
    expect(
      painter.plan.paramsText,
      _firstMetadata.paramsText,
      reason: '显示开关不应篡改照片原始参数',
    );
    expect(footerTexts(tester), isNot(contains(_firstMetadata.paramsText)));
    expect(footerTexts(tester), contains(_firstMetadata.lensModel));
    expect(footerTexts(tester), contains(_firstMetadata.author));
    expect(tester.takeException(), isNull);
  });

  testWidgets('换入无EXIF照片清除上张机身、镜头、曝光和作者，不保留演示值', (tester) async {
    final picker = _QueuedPicker()
      ..responses.addAll([firstPhoto(), secondPhoto()]);
    var readCount = 0;
    await pumpEditor(tester, picker, (bytes) async {
      readCount++;
      expect(bytes, orderedEquals(readCount == 1 ? firstBytes : secondBytes));
      return readCount == 1 ? _firstMetadata : PhotoMetadata.empty;
    });
    expectFirstMetadata(tester);
    final oldPhoto = classicPainter(tester)!.photo;
    await tap(tester, find.byTooltip('换一张'));
    await waitForImport(tester);
    expect(readCount, 2);
    expect(classicPainter(tester)!.photo, isNot(same(oldPhoto)));
    expectNoMetadata(tester);
    await openSettings(tester);
    expect(find.text('这张照片未包含可读取的拍摄信息'), findsOneWidget);
    for (final label in ['机型', '镜头型号', '参数', '作者署名']) {
      expect(find.text(label), findsNothing, reason: '缺失字段应隐藏，不呈现空项');
    }
    expect(find.byType(EditableText), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('取消相册选择及拒绝重复成片时，原照片与元数据一起保留', (tester) async {
    final picker = _QueuedPicker()
      ..responses.addAll([firstPhoto(), null, secondPhoto(ownOutput: true)]);
    final readInputs = <Uint8List>[];
    await pumpEditor(tester, picker, (bytes) async {
      readInputs.add(bytes);
      return readInputs.length == 1
          ? _firstMetadata
          : const PhotoMetadata(cameraModel: '不能提交的新机型');
    });
    final oldPhoto = classicPainter(tester)!.photo;
    await tap(tester, find.byTooltip('换一张'));
    await waitForImport(tester);
    expect(readInputs, hasLength(1), reason: '用户取消选择时不能重新读取或清空原信息');
    expect(classicPainter(tester)!.photo, same(oldPhoto));
    expectFirstMetadata(tester);

    await tap(tester, find.byTooltip('换一张'));
    await waitUntil(
      tester,
      () => find.text('这张已经是成片了').evaluate().isNotEmpty,
      '未确认的重复成片应先呈现是否继续的弹窗',
    );
    expect(classicPainter(tester)!.photo, same(oldPhoto));
    expectFirstMetadata(tester);
    await tap(tester, find.widgetWithText(TextButton, '换一张'));
    await waitForImport(tester);
    expect(classicPainter(tester)!.photo, same(oldPhoto));
    expectFirstMetadata(tester);
    expect(footerTexts(tester), isNot(contains('不能提交的新机型')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('新照片元数据读取异常时仍成功导入，并清空旧照片全部信息', (tester) async {
    final picker = _QueuedPicker()
      ..responses.addAll([firstPhoto(), secondPhoto()]);
    var readCount = 0;
    await pumpEditor(tester, picker, (bytes) async {
      readCount++;
      if (readCount == 1) return _firstMetadata;
      throw const FormatException('损坏的EXIF数据');
    });
    expectFirstMetadata(tester);
    final oldPhoto = classicPainter(tester)!.photo;
    await tap(tester, find.byTooltip('换一张'));
    await waitForImport(tester);
    expect(readCount, 2);
    expect(classicPainter(tester)!.photo, isNot(same(oldPhoto)));
    expectNoMetadata(tester);
    await openSettings(tester);
    expect(find.text('这张照片未包含可读取的拍摄信息'), findsOneWidget);
    expect(find.text(_firstMetadata.cameraModel), findsNothing);
    expect(find.text(_firstMetadata.lensModel), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('部分EXIF只显示照片确实拥有的项，缺镜头/署名不造默认内容', (tester) async {
    final picker = _QueuedPicker()..responses.add(firstPhoto());
    const partial = PhotoMetadata(cameraModel: 'FUJIFILM X-T5');
    await pumpEditor(tester, picker, (_) async => partial);
    expect(footerTexts(tester), orderedEquals(['FUJIFILM X-T5']));
    await openSettings(tester);
    expect(find.text('机型'), findsOneWidget);
    expect(find.text('FUJIFILM X-T5'), findsOneWidget);
    for (final absent in ['镜头型号', '参数', '作者署名']) {
      expect(find.text(absent), findsNothing);
    }
    expect(find.text('这张照片未包含可读取的拍摄信息'), findsNothing);
    expect(find.byType(EditableText), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
