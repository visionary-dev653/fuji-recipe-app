import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/community/draft_media_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('照片生成持久展示副本，重开目录可读且不携带原EXIF', () async {
    final dir = await Directory.systemTemp.createTemp('draft-media-test');
    addTearDown(() => dir.delete(recursive: true));
    final bytes = await File('test/fixtures/photo_metadata/full-little.jpg')
        .readAsBytes();
    final store = DraftMediaStore(directory: () => Future.value(dir));
    final photo = await store.import('draft-a', bytes);
    expect(photo.cameraModel, 'FUJIFILM X-H2');
    expect(photo.path, endsWith('.png'));
    expect(photo.width, greaterThan(0));
    final kept = await File(photo.path).readAsBytes();
    expect(kept.take(8), [137, 80, 78, 71, 13, 10, 26, 10]);
    expect(String.fromCharCodes(kept).contains('Exif'), isFalse);
    final codec = await ui.instantiateImageCodec(kept);
    final f = await codec.getNextFrame();
    expect(f.image.width, photo.width);
    f.image.dispose();
    codec.dispose();
  });
  test('损坏照片导入报错，不能产生空图片或假草稿', () async {
    final dir = await Directory.systemTemp.createTemp('draft-bad-media-test');
    addTearDown(() => dir.delete(recursive: true));
    final store = DraftMediaStore(directory: () => Future.value(dir));
    await expectLater(
      store.import('draft-a', Uint8List.fromList([1, 2, 3])),
      throwsA(anything),
    );
    expect(await dir.list(recursive: true).where((f) => f is File).length, 0);
  });
}
