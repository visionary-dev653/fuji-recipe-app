import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:film_recipe_advisor/core/photo_metadata.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _fixture(String name) =>
    File('test/fixtures/photo_metadata/$name.jpg').readAsBytesSync();

void _expectEmpty(PhotoMetadata value) {
  expect(value.cameraModel, isEmpty);
  expect(value.lensModel, isEmpty);
  expect(value.paramsText, isEmpty);
  expect(value.author, isEmpty);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'real JPEG EXIF reads separate body/lens/exposure/artist fields',
    () async {
      final value = await readPhotoMetadata(_fixture('full-little'));
      expect(value.cameraModel, 'FUJIFILM X-H2');
      expect(value.lensModel, '17-70mm F/2.8 DiIII-A VC RXD B070X');
      expect(value.paramsText, '48mm f/6.3 1/5400s ISO500 +0.33EV');
      expect(value.author, 'Sanxia');
    },
  );

  test(
    'big-endian EXIF deduplicates Make and preserves long shutter/zero EV',
    () async {
      final value = await readPhotoMetadata(_fixture('full-big'));
      expect(value.cameraModel, 'FUJIFILM X-T5');
      expect(value.lensModel, 'XF33mmF1.4 R LM WR');
      expect(value.paramsText, '33mm f/1.4 1.5s ISO125 0EV');
      expect(value.author, isEmpty, reason: 'Copyright 不能冒充照片 Artist 署名');
    },
  );

  test('partial fields omit absent values; Make and LensSpecification do not invent models', () async {
    final value = await readPhotoMetadata(_fixture('partial'));
    expect(value.cameraModel, isEmpty);
    expect(value.lensModel, isEmpty);
    expect(value.paramsText, 'f/4 1/160s -0.67EV');
    expect(value.author, isEmpty);
  });

  test('raw shutter ratio is not rounded to a different exposure', () async {
    final value = await readPhotoMetadata(_fixture('rational'));
    expect(value.cameraModel, 'X-T20');
    expect(value.paramsText, '37.5mm 3/10s');
    expect(value.lensModel, isEmpty);
  });

  test(
    'invalid zero/negative values and zero denominators are omitted',
    () async {
      _expectEmpty(await readPhotoMetadata(_fixture('invalid-values')));
    },
  );

  test('APEX-only values and lens specification are not guessed', () async {
    _expectEmpty(await readPhotoMetadata(_fixture('apex-only')));
  });

  test('metadata-free JPEG stays empty', () async {
    _expectEmpty(await readPhotoMetadata(_fixture('no-exif')));
  });

  test(
    'valid UTF-8 artist bytes are decoded directly without mojibake',
    () async {
      final value = await readPhotoMetadata(_fixture('utf8-artist'));
      expect(value.cameraModel, 'FUJIFILM X-T5');
      expect(value.author, '三峡之巅 | 不到120不名字');
      expect(value.paramsText, isEmpty);
    },
  );

  test(
    'malformed EXIF and unknown bytes cannot prevent photo import',
    () async {
      _expectEmpty(await readPhotoMetadata(_fixture('malformed-exif')));
      _expectEmpty(await readPhotoMetadata(Uint8List(0)));
      _expectEmpty(await readPhotoMetadata(Uint8List.fromList([1, 2, 3, 4])));
    },
  );

  test(
    'cyclic EXIF IFD is killed by the worker deadline and returns empty',
    () async {
      final elapsed = Stopwatch()..start();
      _expectEmpty(await readPhotoMetadata(_fixture('cyclic-ifd')));
      elapsed.stop();
      expect(elapsed.elapsed, lessThan(const Duration(seconds: 3)));
      // 再读正常文件仍能完成，前一次超时不会阻塞后续照片导入。
      final next = await readPhotoMetadata(_fixture('full-little'));
      expect(next.cameraModel, 'FUJIFILM X-H2');
    },
    timeout: const Timeout(Duration(seconds: 6)),
  );

  test('EXIF fixtures are real JPEGs supported by the photo decoder', () async {
    for (final name in [
      'full-little',
      'full-big',
      'partial',
      'rational',
      'invalid-values',
      'apex-only',
      'no-exif',
      'malformed-exif',
      'utf8-artist',
      'cyclic-ifd',
    ]) {
      final codec = await ui.instantiateImageCodec(_fixture(name));
      try {
        final frame = await codec.getNextFrame();
        try {
          expect(frame.image.width, 96);
          expect(frame.image.height, 64);
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    }
  });
}
