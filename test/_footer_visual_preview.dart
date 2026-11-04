/// 本机临时视觉 QA；不属于产品字体配置或自动回归测试。
///
/// 由主代理串行运行：flutter test test/_footer_visual_preview.dart。
/// 所有成片均调用产品的计划与 Painter，不复制版面计算。
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:film_recipe_advisor/core/editorial_footer.dart';
import 'package:film_recipe_advisor/core/watermark.dart';
import 'package:film_recipe_advisor/ui/import/watermark_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _outputDirectory = 'docs/evidence/footer-reference-20261019';
const _lensModel = '17-70mm F/2.8 DiIII-A VC RXD B070X';

Future<void> _loadPreviewFonts() async {
  // 测试引擎默认 Ahem 是方框字。只在该临时测试内给它注册本机字体，
  // 同时提供常见默认别名，不将 macOS 字体复制进项目或产品资源。
  const regularPath = '/System/Library/Fonts/Supplemental/Arial Unicode.ttf';
  const boldPath = '/System/Library/Fonts/Supplemental/Arial Bold.ttf';
  final regular = File(regularPath);
  final bold = File(boldPath);
  if (!regular.existsSync() || !bold.existsSync()) {
    throw StateError('视觉 QA 需要本机 Arial Unicode 与 Arial Bold 字体；'
        '不能用 Ahem 方框字生成审阅图。');
  }
  final regularData = ByteData.sublistView(regular.readAsBytesSync());
  final boldData = ByteData.sublistView(bold.readAsBytesSync());
  for (final family in ['Ahem', 'sans-serif', 'Roboto', 'Arial']) {
    final loader = FontLoader(family)
      ..addFont(Future.value(regularData))
      ..addFont(Future.value(boldData));
    await loader.load();
  }
  File('$_outputDirectory/preview-font-environment.txt').writeAsStringSync(
    '仅本机视觉 QA：以 FontLoader 注册 Arial Unicode 与 Arial Bold。\n'
    '生产 APP 仍使用 Android 系统无衬线字体。\n'
    '参考排版使用产品 WatermarkPainter.fujifilm，不复制几何计算。\n',
  );
}

Future<ui.Image> _decodeFile(String path) async {
  final codec = await ui.instantiateImageCodec(File(path).readAsBytesSync());
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

WatermarkPlan _referencePlan(int width, int height) => buildWatermarkPlan({
  'footerStyle': 'editorial',
  'borderWidth': 'medium',
  'sourceWidth': width,
  'sourceHeight': height,
  'sourceType': 'jpg',
  'showTime': false,
  'showParams': true,
  'cameraModel': 'FUJIFILM X-H2',
  'paramsText': '48mm f/6.3 1/5400s ISO500',
  'authorName': '三峡之巅 | 不到120不名字',
}, now: DateTime(2026, 10, 19, 12));

Future<void> _writePicturePng(
  ui.Picture picture,
  String name,
  int width,
  int height,
) async {
  ui.Image? image;
  try {
    image = await picture.toImage(width, height);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) throw StateError('PNG 编码未返回数据：$name');
    File('$_outputDirectory/$name').writeAsBytesSync(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
  } finally {
    image?.dispose();
    picture.dispose();
  }
}

Future<void> _renderPhoto(String path, String filename, ui.Image logo) async {
  final photo = await _decodeFile(path);
  try {
    // 取真正解码尺寸，不把 1200 × 800 的固定测试比例套到素材上。
    final plan = _referencePlan(photo.width, photo.height);
    final painter = WatermarkPainter.fujifilm(
      plan: plan,
      photo: photo,
      brandLogo: logo,
      lensModel: _lensModel,
    );
    final recorder = ui.PictureRecorder();
    painter.paint(
      Canvas(recorder),
      Size(plan.canvasWidth, plan.canvasHeight),
    );
    await _writePicturePng(
      recorder.endRecording(),
      filename,
      plan.canvasWidth.round(),
      plan.canvasHeight.round(),
    );
  } finally {
    photo.dispose();
  }
}

Future<void> _renderFooter(ui.Image logo) async {
  final plan = _referencePlan(1200, 800);
  final layout = buildEditorialFooterLayout(plan, lensModel: _lensModel);
  expect(plan.canvasWidth, 1280);
  expect(plan.bottom, 155);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..clipRect(const Rect.fromLTWH(0, 0, 1280, 155))
    ..translate(0, -layout.footerTop);
  WatermarkPainter.fujifilm(
    plan: plan,
    photo: null,
    brandLogo: logo,
    lensModel: _lensModel,
  ).paint(canvas, Size(plan.canvasWidth, plan.canvasHeight));
  await _writePicturePng(
    recorder.endRecording(),
    'reference-footer.png',
    1280,
    155,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('生成横图、竖图以及1280×155参考页脚视觉证据', () async {
    Directory(_outputDirectory).createSync(recursive: true);
    await _loadPreviewFonts();
    final logo = await _decodeFile('assets/brand/fujifilm-logo.png');
    try {
      await _renderPhoto(
        'assets/images/library-hero.jpg',
        'reference-landscape.png',
        logo,
      );
      await _renderPhoto(
        '/Users/xingchen/Documents/微信小程序大赛。/'
        'preview/ui-mockup/assets/portrait.jpg',
        'reference-portrait.png',
        logo,
      );
      await _renderFooter(logo);
    } finally {
      logo.dispose();
    }
  });
}
