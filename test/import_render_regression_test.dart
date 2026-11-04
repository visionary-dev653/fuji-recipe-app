/// 导入照片的裁切、拖动与经典白边输出回归。
/// 合成照片的颜色直接读回像素，避免把错位或露底误当作正常渲染。
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:film_recipe_advisor/core/frame_layouts.g.dart';
import 'package:film_recipe_advisor/core/watermark.dart';
import 'package:film_recipe_advisor/ui/import/frame_painter.dart';
import 'package:film_recipe_advisor/ui/import/import_page.dart';
import 'package:film_recipe_advisor/ui/import/photo_geometry.dart';
import 'package:film_recipe_advisor/ui/import/watermark_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _photoBlue = Color(0xFF2255CC);
const _photoYellow = Color(0xFFF0CC22);
const _paperRed = Color(0xFFBB3344);

Future<ui.Image> _image(int width, int height, {bool split = false}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = _photoBlue,
  );
  if (split) {
    canvas.drawRect(
      Rect.fromLTWH(width / 2, 0, width / 2, height.toDouble()),
      Paint()..color = _photoYellow,
    );
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  picture.dispose();
  return image;
}

Future<ui.Image> _paper() async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
      .drawRect(const Rect.fromLTWH(0, 0, 10, 10), Paint()..color = _paperRed);
  final picture = recorder.endRecording();
  final image = await picture.toImage(10, 10);
  picture.dispose();
  return image;
}

typedef _Pixels = ({int width, int height, Uint8List rgba});

Future<_Pixels> _render(
  CustomPainter painter,
  double canvasWidth,
  double canvasHeight,
) async {
  const width = 400;
  final height = (width * canvasHeight / canvasWidth).round();
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), Size(width.toDouble(), height.toDouble()));
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  image.dispose();
  picture.dispose();
  return (width: width, height: height, rgba: data!.buffer.asUint8List());
}

Color _pixel(_Pixels pixels, double x, double y) {
  final ix = x.round().clamp(0, pixels.width - 1);
  final iy = y.round().clamp(0, pixels.height - 1);
  final index = (iy * pixels.width + ix) * 4;
  return Color.fromARGB(
    pixels.rgba[index + 3],
    pixels.rgba[index],
    pixels.rgba[index + 1],
    pixels.rgba[index + 2],
  );
}

Map<String, Object?> _plan({
  String frame = 'pol28-square-white',
  int width = 4000,
  int height = 3000,
  Offset pan = Offset.zero,
}) => buildSocialFramePlan({
  'frameKey': frame,
  'frameLayout': socialFrameLayouts[frame],
  'sourceWidth': width,
  'sourceHeight': height,
  'panX': pan.dx,
  'panY': pan.dy,
}).toJson();

class _PhotoPicker extends ImagePicker {
  _PhotoPicker(this.bytes);

  final Uint8List bytes;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async => XFile.fromData(bytes, path: 'camera-original.png');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('拖动裁切坐标', () {
    Map<String, Object?> geometry({bool landscape = true}) => {
      'canvasWidth': 1000.0,
      'canvasHeight': 1000.0,
      'visibleWidth': landscape ? 2000.0 : 1000.0,
      'visibleHeight': landscape ? 1000.0 : 2000.0,
      'photoWidth': 200.0,
      'photoHeight': 200.0,
      'panEnabled': true,
    };

    test('横图按实际预览溢出量移动，无裁切的竖轴归零', () {
      final pan = framePanAfterDrag(
        plan: geometry(),
        previewSize: const Size(500, 500),
        currentPan: const Offset(0, 0.3),
        delta: const Offset(10, 40),
      );
      // 照片按cover绘制为400×200，横向溢出200个画布像素，
      // 在半尺寸预览中是100px，因此向右10px对应pan +0.1。
      expect(pan.dx, closeTo(0.1, 0.000001));
      expect(pan.dy, 0);
    });

    test('竖图的纵向移动与手指同向', () {
      final pan = framePanAfterDrag(
        plan: geometry(landscape: false),
        previewSize: const Size(500, 500),
        currentPan: const Offset(0.2, 0.1),
        delta: const Offset(80, -20),
      );
      expect(pan.dx, 0);
      expect(pan.dy, closeTo(-0.1, 0.000001));
    });

    test('缩小预览时，相同相对手指位移保留相同裁切位置', () {
      final large = framePanAfterDrag(
        plan: geometry(),
        previewSize: const Size(500, 500),
        currentPan: Offset.zero,
        delta: const Offset(10, 0),
      );
      final small = framePanAfterDrag(
        plan: geometry(),
        previewSize: const Size(250, 250),
        currentPan: Offset.zero,
        delta: const Offset(5, 0),
      );
      expect(small, large);
    });

    test('拖至两端只到可用裁切边界', () {
      for (final direction in [-1.0, 1.0]) {
        final pan = framePanAfterDrag(
          plan: geometry(),
          previewSize: const Size(500, 500),
          currentPan: Offset.zero,
          delta: Offset(direction * 1000, 0),
        );
        expect(pan.dx, direction * 0.5);
        expect(pan.dy, 0);
      }
    });

    test('零尺寸预览和不可拖动款不生成无效偏移', () {
      for (final disabled in [false, true]) {
        final plan = geometry();
        if (disabled) plan['panEnabled'] = false;
        expect(
          framePanAfterDrag(
            plan: plan,
            previewSize: disabled ? const Size(500, 500) : Size.zero,
            currentPan: const Offset(0.3, -0.2),
            delta: const Offset(10, 10),
          ),
          Offset.zero,
        );
      }
    });
  });

  for (final frame in ['pol28-square-white', 'pol4-white-write']) {
    for (final landscape in [true, false]) {
      test('$frame ${landscape ? '横图' : '竖图'}拖至两端时窗口四边仍被照片覆盖', () async {
        final photo = await _image(
          landscape ? 400 : 300,
          landscape ? 300 : 400,
        );
        final paper = await _paper();
        addTearDown(photo.dispose);
        addTearDown(paper.dispose);
        for (final pan in [-0.5, 0.0, 0.5]) {
          final plan = _plan(
            frame: frame,
            width: landscape ? 4000 : 3000,
            height: landscape ? 3000 : 4000,
            pan: Offset(pan, pan),
          );
          final cw = (plan['canvasWidth'] as num).toDouble();
          final ch = (plan['canvasHeight'] as num).toDouble();
          final pixels = await _render(
            FramePainter(plan: plan, photo: photo, sprite: paper),
            cw,
            ch,
          );
          final px = (plan['photoX'] as num).toDouble();
          final py = (plan['photoY'] as num).toDouble();
          final pw = (plan['photoWidth'] as num).toDouble();
          final ph = (plan['photoHeight'] as num).toDouble();
          for (final position in const [
            Offset(0.02, 0.5),
            Offset(0.98, 0.5),
            Offset(0.5, 0.02),
            Offset(0.5, 0.98),
          ]) {
            expect(
              _pixel(
                pixels,
                (px + pw * position.dx) * pixels.width / cw,
                (py + ph * position.dy) * pixels.height / ch,
              ),
              _photoBlue,
              reason: 'pan=$pan、窗口内$position必须仍是照片，不能露出相纸或底色',
            );
          }
        }
      });
    }
  }

  test('照片居中时原图中线落在悬浮相纸窗口正中', () async {
    final photo = await _image(400, 300, split: true);
    final paper = await _paper();
    addTearDown(photo.dispose);
    addTearDown(paper.dispose);
    final plan = _plan();
    final cw = (plan['canvasWidth'] as num).toDouble();
    final ch = (plan['canvasHeight'] as num).toDouble();
    final pixels = await _render(
      FramePainter(plan: plan, photo: photo, sprite: paper),
      cw,
      ch,
    );
    final px = (plan['photoX'] as num).toDouble();
    final py = (plan['photoY'] as num).toDouble();
    final pw = (plan['photoWidth'] as num).toDouble();
    final ph = (plan['photoHeight'] as num).toDouble();
    expect(
      _pixel(
        pixels,
        (px + pw * 0.45) * pixels.width / cw,
        (py + ph / 2) * pixels.height / ch,
      ),
      _photoBlue,
      reason: '原图中线左侧应保留左半张照片',
    );
    expect(
      _pixel(
        pixels,
        (px + pw * 0.55) * pixels.width / cw,
        (py + ph / 2) * pixels.height / ch,
      ),
      _photoYellow,
      reason: '原图中线右侧应保留右半张照片',
    );
  });

  test('悬浮背景拖至两端时仍完整覆盖画布', () async {
    final photo = await _image(400, 300);
    final paper = await _paper();
    addTearDown(photo.dispose);
    addTearDown(paper.dispose);
    for (final pan in [-0.5, 0.0, 0.5]) {
      final plan = _plan(pan: Offset(pan, pan));
      final cw = (plan['canvasWidth'] as num).toDouble();
      final ch = (plan['canvasHeight'] as num).toDouble();
      final pixels = await _render(
        FramePainter(plan: plan, photo: photo, sprite: paper),
        cw,
        ch,
      );
      for (final point in const [Offset(0.05, 0.05), Offset(0.95, 0.05)]) {
        expect(
          _pixel(pixels, pixels.width * point.dx, pixels.height * point.dy),
          _photoBlue,
          reason: 'pan=$pan的相纸外背景也必须由照片铺满',
        );
      }
    }
  });

  test('经典白边默认不在成片中输出二维码调试占位框', () async {
    final plan = buildWatermarkPlan({
      'borderWidth': 'medium',
      'sourceWidth': 1200,
      'sourceHeight': 900,
      'showTime': false,
      'showParams': false,
    });
    final painter = WatermarkPainter(plan: plan, photo: null);
    final pixels = await _render(painter, plan.canvasWidth, plan.canvasHeight);
    final layout = buildFooterLayout(plan);
    var nonWhitePixels = 0;
    final y0 = (layout.footerTop * pixels.height / plan.canvasHeight).ceil();
    for (var y = y0; y < pixels.height; y++) {
      for (var x = 0; x < pixels.width; x++) {
        if (_pixel(pixels, x.toDouble(), y.toDouble()) != Colors.white) {
          nonWhitePixels++;
        }
      }
    }
    expect(nonWhitePixels, 0, reason: '无文字、无logo的页脚应保持纯白');
    expect(painter.drawQrPlaceholder, isFalse);
  });

  test('二维码调试占位开关变化会触发重绘', () {
    final plan = buildWatermarkPlan({
      'borderWidth': 'medium',
      'sourceWidth': 1200,
      'sourceHeight': 900,
    });
    final hidden = WatermarkPainter(
      plan: plan,
      photo: null,
      drawQrPlaceholder: false,
    );
    final visible = WatermarkPainter(
      plan: plan,
      photo: null,
      drawQrPlaceholder: true,
    );
    expect(visible.shouldRepaint(hidden), isTrue);
    expect(hidden.shouldRepaint(visible), isTrue);
  });

  testWidgets('窗口裁切随手指同向移动，位移使用实际预览的裁切余量', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final bytes = await tester.runAsync(() async {
      final photo = await _image(400, 300);
      final data = await photo.toByteData(format: ui.ImageByteFormat.png);
      photo.dispose();
      return data!.buffer.asUint8List();
    });
    await tester.pumpWidget(
      MaterialApp(home: ImportPage(picker: _PhotoPicker(bytes!))),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('从相册选择照片'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    final preview = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is FramePainter,
    );
    for (var attempt = 0; attempt < 200; attempt++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (preview.evaluate().isNotEmpty) {
        final painter =
            tester.widget<CustomPaint>(preview).painter! as FramePainter;
        if (painter.sprite != null) break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    expect(preview, findsOneWidget);
    final plan =
        (tester.widget<CustomPaint>(preview).painter! as FramePainter).plan;
    final size = tester.getSize(preview);
    final sw = (plan['visibleWidth'] as num).toDouble();
    final sh = (plan['visibleHeight'] as num).toDouble();
    final pw = (plan['photoWidth'] as num).toDouble();
    final ph = (plan['photoHeight'] as num).toDouble();
    final fit = math.max(pw / sw, ph / sh);
    final overflowInPreview =
        (sw * fit - pw) * size.width / (plan['canvasWidth'] as num);
    final drag = tester.widget<GestureDetector>(
      find.ancestor(of: preview, matching: find.byType(GestureDetector)).first,
    );
    drag.onPanUpdate!(
      DragUpdateDetails(
        delta: const Offset(12, 12),
        globalPosition: Offset.zero,
      ),
    );
    await tester.pump();
    final after =
        (tester.widget<CustomPaint>(preview).painter! as FramePainter).plan;
    expect(
      after['panX'],
      closeTo(12 / overflowInPreview, 0.0001),
      reason: '向右拖12个预览像素，裁切必须向右移动同样距离',
    );
    expect(after['panY'], 0, reason: '照片竖向没有裁切余量，不应积累无效pan');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
