/// 仅供经典白边使用的真实照片元数据，不生成缺失信息。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:exif/exif.dart' as exif;

class PhotoMetadata {
  const PhotoMetadata({
    this.cameraModel = '',
    this.lensModel = '',
    this.paramsText = '',
    this.author = '',
  });

  static const empty = PhotoMetadata();

  final String cameraModel;
  final String lensModel;
  final String paramsText;
  final String author;
}

/// 只读取标准 EXIF 字段。损坏的 IFD 可能令底层解析器陷入同步循环，
/// 因此解析始终放在可终止的后台 isolate，超时后直接释放该 worker。
Future<PhotoMetadata> readPhotoMetadata(Uint8List bytes) async {
  if (bytes.length < 12) return PhotoMetadata.empty;
  final received = ReceivePort();
  final result = Completer<PhotoMetadata>();
  Isolate? worker;

  void finish(PhotoMetadata value) {
    if (!result.isCompleted) result.complete(value);
  }

  final subscription = received.listen((message) {
    // onError 和 onExit 也回到此端口，错误内容不进入产品输出或日志。
    finish(message is PhotoMetadata ? message : PhotoMetadata.empty);
  });
  final deadline = Timer(
    const Duration(seconds: 2),
    () => finish(PhotoMetadata.empty),
  );

  Future<void> startWorker() async {
    try {
      final started = await Isolate.spawn<_MetadataRequest>(
        _readMetadataWorker,
        _MetadataRequest(
          received.sendPort,
          TransferableTypedData.fromList([bytes]),
        ),
        onError: received.sendPort,
        onExit: received.sendPort,
        errorsAreFatal: true,
      );
      // 生成 isolate 本身若晚于截止时间，也立即终止，不能留孤儿 worker。
      if (result.isCompleted) {
        started.kill(priority: Isolate.immediate);
      } else {
        worker = started;
      }
    } catch (_) {
      finish(PhotoMetadata.empty);
    }
  }

  unawaited(startWorker());
  try {
    return await result.future;
  } finally {
    deadline.cancel();
    worker?.kill(priority: Isolate.immediate);
    received.close();
    await subscription.cancel();
  }
}

class _MetadataRequest {
  const _MetadataRequest(this.resultPort, this.bytes);

  final SendPort resultPort;
  final TransferableTypedData bytes;
}

Future<void> _readMetadataWorker(_MetadataRequest request) async {
  final bytes = request.bytes.materialize().asUint8List();
  request.resultPort.send(await _readMetadataBytes(bytes));
}

Future<PhotoMetadata> _readMetadataBytes(Uint8List bytes) async {
  try {
    final tags = await exif.readExifFromBytes(bytes, details: false);
    if (tags.isEmpty) return PhotoMetadata.empty;

    final model = _text(tags['Image Model']);
    final make = _text(tags['Image Make']);
    final cameraModel = model.isEmpty ? '' : _withMake(model, make);
    final lensModel = _text(tags['EXIF LensModel']);
    final author = _text(tags['Image Artist']);
    final params = <String>[];

    final focalLength = _positiveRatio(tags['EXIF FocalLength']);
    if (focalLength != null) {
      params.add('${_decimal(focalLength.toDouble())}mm');
    }
    final aperture = _positiveRatio(tags['EXIF FNumber']);
    if (aperture != null) {
      params.add('f/${_decimal(aperture.toDouble())}');
    }
    final exposure = _positiveRatio(tags['EXIF ExposureTime']);
    if (exposure != null) params.add('${_shutter(exposure)}s');

    final sensitivity = _iso(tags);
    if (sensitivity != null) params.add('ISO$sensitivity');

    final bias = _ratio(tags['EXIF ExposureBiasValue']);
    if (bias != null) {
      final value = bias.toDouble();
      final sign = value > 0 ? '+' : '';
      params.add('$sign${_decimal(value, precision: 2)}EV');
    }

    if (cameraModel.isEmpty &&
        lensModel.isEmpty &&
        params.isEmpty &&
        author.isEmpty) {
      return PhotoMetadata.empty;
    }
    return PhotoMetadata(
      cameraModel: cameraModel,
      lensModel: lensModel,
      paramsText: params.join(' '),
      author: author,
    );
  } catch (_) {
    // 未知容器、截断 EXIF、无效偏移等均按没有元数据处理。
    return PhotoMetadata.empty;
  }
}

String _text(exif.IfdTag? tag) {
  // 不把库的调试 printable、数字数组或无效编码当成相机型号。
  if (tag == null || tag.tagType != 'ASCII') return '';
  final values = tag.values;
  if (values is! exif.IfdBytes || values.bytes.isEmpty) return '';
  try {
    final text = utf8
        .decode(values.bytes)
        .split('\u0000')
        .first
        .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (const {
      '',
      'unknown',
      'undefined',
      'null',
      '(null)',
      'n/a',
      'none',
      '--',
    }.contains(text.toLowerCase())) {
      return '';
    }
    return text;
  } on FormatException {
    return '';
  }
}

String _withMake(String model, String make) {
  if (make.isEmpty) return model;
  bool hasPrefix(String prefix) => RegExp(
    '^${RegExp.escape(prefix)}(?:\\b|\\s)',
    caseSensitive: false,
  ).hasMatch(model);
  if (hasPrefix(make)) return model;

  // Nikon 等 Make 会含公司后缀，Model 已带真实品牌时不重复拼接。
  final firstMakeWord = make.split(' ').first;
  if (firstMakeWord.length >= 3 && hasPrefix(firstMakeWord)) return model;
  return '$make $model';
}

exif.Ratio? _ratio(exif.IfdTag? tag) {
  final values = tag?.values;
  if (values is! exif.IfdRatios || values.ratios.length != 1) return null;
  final value = values.ratios.single;
  if (value.denominator <= 0 || !value.toDouble().isFinite) return null;
  return value;
}

exif.Ratio? _positiveRatio(exif.IfdTag? tag) {
  final value = _ratio(tag);
  return value != null && value.numerator > 0 ? value : null;
}

int? _positiveInteger(exif.IfdTag? tag) {
  final values = tag?.values;
  if (values is! exif.IfdInts || values.ints.isEmpty) return null;
  final value = values.ints.first;
  return value > 0 ? value : null;
}

int? _iso(Map<String, exif.IfdTag> tags) {
  final standard = _positiveInteger(tags['EXIF ISOSpeedRatings']);
  final extended = _positiveInteger(tags['EXIF ISOSpeed']);
  // EXIF 用 65535 作溢出标记；有实际扩展值才展示，避免造出 ISO65535。
  if (standard == 65535) return extended;
  return standard ?? extended;
}

String _decimal(double value, {int precision = 4}) {
  final text = value.toStringAsFixed(precision);
  if (!text.contains('.')) return text;
  return text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

String _shutter(exif.Ratio exposure) {
  final numerator = exposure.numerator;
  final denominator = exposure.denominator;
  if (denominator == 1) return '$numerator';
  if (numerator < denominator) return '$numerator/$denominator';

  // 长曝光的有限小数精确展开；循环小数仍保留原有理数，不四舍五入。
  final integer = numerator ~/ denominator;
  var remainder = numerator % denominator;
  final digits = StringBuffer();
  while (remainder != 0 && digits.length < 6) {
    remainder *= 10;
    digits.write(remainder ~/ denominator);
    remainder %= denominator;
  }
  return remainder == 0 ? '$integer.$digits' : '$numerator/$denominator';
}
