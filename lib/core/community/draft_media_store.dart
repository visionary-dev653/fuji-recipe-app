/// 用户主动选择的照片转为持久展示副本；不保留原始 EXIF/GPS。
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:path_provider/path_provider.dart';

import '../photo_metadata.dart';
import 'community_controller.dart';

class DraftMediaStore {
  DraftMediaStore({Future<Directory> Function()? directory})
    : directory = directory ?? getApplicationSupportDirectory;
  final Future<Directory> Function() directory;
  Future<DraftPhoto> import(String draftId, Uint8List bytes) async {
    if (!RegExp(r'^[a-zA-Z0-9-]+$').hasMatch(draftId)) {
      throw StateError('草稿标识无效');
    }
    if (bytes.length > 30 * 1024 * 1024) throw StateError('单张照片请控制在 30 MB 以内');
    final meta = await readPhotoMetadata(bytes);
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? frame;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      if (descriptor.width * descriptor.height > 100000000) {
        throw StateError('照片尺寸过大，请先缩小后导入');
      }
      final longest = descriptor.width > descriptor.height
          ? descriptor.width
          : descriptor.height;
      final scale = longest > 2048 ? 2048 / longest : 1.0;
      codec = await descriptor.instantiateCodec(
        targetWidth: (descriptor.width * scale).round(),
        targetHeight: (descriptor.height * scale).round(),
      );
      frame = (await codec.getNextFrame()).image;
      final png = await frame.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw StateError('无法处理照片');
      final dir = Directory(
        '${(await directory()).path}/community/photos/$draftId',
      );
      await dir.create(recursive: true);
      final id = communityId();
      final file = File('${dir.path}/$id.png');
      await file.writeAsBytes(png.buffer.asUint8List(), flush: true);
      return DraftPhoto(
        id: id,
        path: file.path,
        width: frame.width,
        height: frame.height,
        cameraModel: meta.cameraModel,
        exposure: meta.paramsText,
      );
    } finally {
      frame?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }
}
