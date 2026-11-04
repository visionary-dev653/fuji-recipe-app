/// 官方矢量字标保留透明背景、黑字、鲜红I和准确斜切缺口。
/// 位图必须对应官方九个原始path，旧原图继续存档。
/// 成片中的实际绘制边界另由 brand_logo_render_test.dart 逐像素验证。
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

const String shippedLogo = 'assets/brand/fujifilm-logo.png';
const String archivedOriginal = 'tool/brand-source/fujifilm-logo-original.png';
const String officialSvg = 'tool/brand-source/fujifilm-corporate-official.svg';
const String wordmarkSvg = 'tool/brand-source/fujifilm-wordmark.svg';

typedef _Bitmap = ({int w, int h, Uint8List rgba});

Future<_Bitmap> _decode(String path) async {
  final bytes = File(path).readAsBytesSync();
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  final img = frame.image;
  final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
  final r = (w: img.width, h: img.height, rgba: data!.buffer.asUint8List());
  img.dispose();
  codec.dispose();
  return r;
}

ui.Rect _visibleBoundsOf(_Bitmap img) {
  var minX = img.w;
  var minY = img.h;
  var maxX = -1;
  var maxY = -1;
  for (var y = 0; y < img.h; y++) {
    for (var x = 0; x < img.w; x++) {
      if (img.rgba[(y * img.w + x) * 4 + 3] <= 8) continue;
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
    }
  }
  expect(maxX, greaterThanOrEqualTo(minX), reason: '字标不能是全透明空图');
  return ui.Rect.fromLTRB(
    minX.toDouble(),
    minY.toDouble(),
    (maxX + 1).toDouble(),
    (maxY + 1).toDouble(),
  );
}

List<({String d, String fill})> _pathsOf(String svg) {
  final paths = RegExp(r'<(?:[A-Za-z0-9_]+:)?path\b[^>]*>', dotAll: true);
  final attributes = RegExp(r'''([\w:-]+)\s*=\s*["']([^"']*)["']''');
  return [
    for (final path in paths.allMatches(svg))
      (() {
        final values = {
          for (final match in attributes.allMatches(path.group(0)!))
            match.group(1)!: match.group(2)!,
        };
        final fill = (values['fill'] ?? '#000000').toUpperCase();
        return (
          d: values['d']!.replaceAll(RegExp(r'\s+'), ' ').trim(),
          fill: fill == 'BLACK' || fill == '#000' ? '#000000' : fill,
        );
      })(),
  ];
}

({int r, int g, int b, int a}) _sampleSvg(_Bitmap img, double x, double y) {
  final px = ((x - 1.7) * img.w / 176.5).round();
  final py = ((y - 1) * img.h / 29.5).round();
  final index = (py * img.w + px) * 4;
  return (
    r: img.rgba[index],
    g: img.rgba[index + 1],
    b: img.rgba[index + 2],
    a: img.rgba[index + 3],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('字标轮廓保留细窄抗锯齿过渡，不能退回二值硬切边缘', () async {
    final img = await _decode(shippedLogo);
    var visible = 0;
    var transition = 0;
    for (var i = 3; i < img.rgba.length; i += 4) {
      final alpha = img.rgba[i];
      // 近不透明字面不是软边；极低alpha背景噪声也不可算抗锯齿。
      if (alpha <= 8) continue;
      visible++;
      if (alpha < 240) transition++;
    }
    expect(visible, greaterThan(1000));
    final fraction = transition / visible;
    expect(
      fraction,
      greaterThan(0.001),
      reason: '字形应保留真实抗锯齿过渡，不能靠增加画布分辨率掩盖硬阈值锯齿',
    );
    expect(fraction, lessThan(0.15), reason: '抗锯齿只应占细窄边缘，不能靠大面积半透明模糊或光晕通过质量守卫');
  });

  test('★ 商标素材必须是"填充纯色"的清晰版，不得带灰晕', () async {
    final img = await _decode(shippedLogo);
    expect(img.w, greaterThan(200), reason: '素材应有足够分辨率');

    var opaque = 0;
    var midGray = 0;
    var black = 0;
    for (var i = 0; i < img.rgba.length; i += 4) {
      final a = img.rgba[i + 3];
      if (a <= 200) continue; // 只看不透明区
      opaque++;
      final r = img.rgba[i];
      final g = img.rgba[i + 1];
      final b = img.rgba[i + 2];
      final maxc = r > g ? (r > b ? r : b) : (g > b ? g : b);
      final minc = r < g ? (r < b ? r : b) : (g < b ? g : b);
      if (maxc < 80) black++;
      // 灰色（三通道接近）且落在"中间灰"区间 → 计为软边像素
      final isGray = (maxc - minc) < 24;
      if (isGray && minc > 80 && maxc < 200) midGray++;
    }

    expect(opaque, greaterThan(1000));
    expect(black / opaque, greaterThan(0.8), reason: 'FUJIFILM主体仍须是深黑字面');
    final ratio = midGray / opaque;
    expect(
      ratio,
      lessThan(0.10),
      reason:
          '不透明区中间灰占比 ${(ratio * 100).toStringAsFixed(1)}% —— '
          '不透明字面不得被柔化成大量中间灰',
    );
  });

  test('官方字标保持横向比例与透明负空间', () async {
    final img = await _decode(shippedLogo);
    final bounds = _visibleBoundsOf(img);
    expect(bounds.width, greaterThanOrEqualTo(3000));
    expect(bounds.height, greaterThanOrEqualTo(500));
    expect(bounds.width / bounds.height, inInclusiveRange(5.8, 6.2));
    var transparent = 0;
    for (var offset = 3; offset < img.rgba.length; offset += 4) {
      if (img.rgba[offset] < 8) transparent++;
    }
    expect(
      transparent / (img.w * img.h),
      greaterThan(0.25),
      reason: '紧裁官方字形可以接触画布边缘，但字间和缺口必须保留透明负空间',
    );
    expect(
      File(archivedOriginal).existsSync(),
      isTrue,
      reason: '更换素材也必须保留旧原图存档',
    );
  });

  test('位图使用官方九个原始path与指定矢量viewBox', () async {
    // 官方来源：https://holdings.fujifilm.com/themes/custom/fujifilm_com_g2/common/img/fujifilm_corporate_logo.svg
    final original = File(officialSvg).readAsStringSync();
    final mark = File(wordmarkSvg).readAsStringSync();
    final originalPaths = _pathsOf(original);
    final markPaths = _pathsOf(mark);
    expect(originalPaths.length, greaterThan(9));
    expect(markPaths, hasLength(9));
    expect(
      markPaths,
      orderedEquals(originalPaths.take(9)),
      reason: '只能取官方前九个path，不能用字体重绘或AI近似第四个I及F的切口',
    );
    expect(markPaths.where((path) => path.fill == '#FB0020'), hasLength(1));
    expect(
      RegExp(r'''viewBox=["']1\.7\s+1\s+176\.5\s+29\.5["']''').hasMatch(mark),
      isTrue,
    );
    expect(RegExp(r'<(?:[A-Za-z0-9_]+:)?text\b').hasMatch(mark), isFalse);
    final img = await _decode(shippedLogo);
    expect(img.w, 3530);
    expect(img.h, 590);
  });

  test('第四个I和相邻F保留官方红黑斜切轮廓', () async {
    final img = await _decode(shippedLogo);
    for (final point in [(79.0, 5.0), (77.5, 14.0)]) {
      final pixel = _sampleSvg(img, point.$1, point.$2);
      expect(pixel.a, greaterThan(240));
      expect(pixel.r, greaterThan(200));
      expect(pixel.g, lessThan(70));
      expect(pixel.b, lessThan(90));
    }
    for (final point in [(82.0, 14.0), (88.0, 14.0)]) {
      expect(
        _sampleSvg(img, point.$1, point.$2).a,
        lessThan(8),
        reason: '官方I与F斜切缺口内部必须透明，不能填圆或填成暗红',
      );
    }
    for (final point in [(80.0, 20.0), (90.0, 15.0)]) {
      final pixel = _sampleSvg(img, point.$1, point.$2);
      expect(pixel.a, greaterThan(240));
      expect(pixel.r, lessThan(40));
      expect(pixel.g, lessThan(40));
      expect(pixel.b, lessThan(40));
    }
  });

  test('★ 红色元素必须保留（不能一并抹成黑）', () async {
    final img = await _decode(shippedLogo);
    final bounds = _visibleBoundsOf(img);
    var red = 0;
    var redX = 0;
    var redY = 0;
    var freshRed = 0;
    for (var i = 0; i < img.rgba.length; i += 4) {
      if (img.rgba[i + 3] <= 200) continue;
      final r = img.rgba[i];
      final g = img.rgba[i + 1];
      final b = img.rgba[i + 2];
      if (r > g + 40 && r > b + 40) {
        red++;
        redX += (i ~/ 4) % img.w;
        redY += (i ~/ 4) ~/ img.w;
        if (r > 200 && g < 70 && b < 90) freshRed++;
      }
    }
    expect(red, greaterThan(500), reason: 'FUJIFILM首个I上方的红色标记必须保留');
    expect(freshRed / red, greaterThan(0.9), reason: '标记必须保留官方鲜红色，不能变成暗红');
    final centerX = (redX / red - bounds.left) / bounds.width;
    final centerY = (redY / red - bounds.top) / bounds.height;
    expect(centerX, inInclusiveRange(0.37, 0.49));
    expect(centerY, inInclusiveRange(0, 0.5), reason: '红色标记应留在首个I的上部位置');
  });

  test('素材可被 plan 引用的路径解析到实际文件', () async {
    // plan 里的 brandLogo 是小程序包内路径，Flutter 侧映射到本工程 assets；
    // 这里只确认实际素材存在且可解码。
    expect(File(shippedLogo).existsSync(), isTrue);
    expect(
      File(archivedOriginal).existsSync(),
      isTrue,
      reason: '存档原图用于审计与形状比对，不能删',
    );
  });
}
