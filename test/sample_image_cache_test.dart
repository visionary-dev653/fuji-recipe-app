import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:film_recipe_advisor/platform/sample_image_cache.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';

class _Service extends FileService {
  _Service(this.load);
  final Future<FileServiceResponse> Function(String url) load;
  final requested = Completer<void>();
  int calls = 0;

  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    calls++;
    if (!requested.isCompleted) requested.complete();
    return load(url);
  }
}

class _Response implements FileServiceResponse {
  _Response(
    this.bytes, {
    this.statusCode = 200,
    DateTime? validTill,
    this.broken = false,
  }) : validTill = validTill ?? DateTime.now().add(const Duration(days: 7));
  final Uint8List bytes;
  final bool broken;
  @override
  final int statusCode;
  @override
  final DateTime validTill;
  @override
  int get contentLength => bytes.length;
  @override
  String get eTag => 'sample-etag';
  @override
  String get fileExtension => '.png';
  @override
  Stream<List<int>> get content async* {
    if (broken) {
      yield bytes.sublist(0, 5);
      throw const SocketException('下载中断');
    }
    yield bytes;
  }
}

Future<Uint8List> _png() async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const ui.Color(0xff8ca69b), ui.BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(16, 16);
  final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
      .asUint8List();
  image.dispose();
  picture.dispose();
  return bytes;
}

Future<(int, int)> _resolve(ImageProvider provider) {
  final result = Completer<(int, int)>();
  final stream = provider.resolve(ImageConfiguration.empty);
  late ImageStreamListener listener;
  listener = ImageStreamListener(
    (info, _) {
      if (!result.isCompleted) {
        result.complete((info.image.width, info.image.height));
      }
      info.dispose();
      stream.removeListener(listener);
    },
    onError: (Object error, StackTrace? stack) {
      if (!result.isCompleted) result.completeError(error, stack);
      stream.removeListener(listener);
    },
  );
  stream.addListener(listener);
  return result.future;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  const url = 'https://sample.example/recipe/photo.png?token=private-value';
  late Directory directory;
  late Uint8List bytes;
  late List<CacheManager> managers;
  late List<String> logs;
  late DebugPrintCallback previousDebugPrint;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('sample-image-cache-');
    bytes = await _png();
    managers = [];
    logs = [];
    previousDebugPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null) logs.add(message);
    };
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) async => directory.path,
    );
  });

  tearDown(() async {
    binding.imageCache.clear();
    binding.imageCache.clearLiveImages();
    for (final manager in managers) {
      await manager.dispose();
    }
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    debugPrint = previousDebugPrint;
    await directory.delete(recursive: true);
  });

  CacheManager create(_Service service) {
    final manager = SampleImageCache.create(
      config: Config(
        SampleImageCache.namespace,
        stalePeriod: const Duration(days: 30),
        maxNrOfCacheObjects: 400,
        repo: JsonCacheInfoRepository(path: '${directory.path}/samples.json'),
        fileSystem: IOFileSystem(SampleImageCache.namespace),
        fileService: service,
      ),
    );
    managers.add(manager);
    return manager;
  }

  Future<FileInfo> firstFile(CacheManager manager) => manager
      .getFileStream(url)
      .where((event) => event is FileInfo)
      .cast<FileInfo>()
      .first;

  Future<void> close(CacheManager manager) async {
    await manager.dispose();
    managers.remove(manager);
  }

  test('全App实例固定，默认使用JSON元数据和有界保留策略', () async {
    final manager = SampleImageCache.instance;
    managers.add(manager);
    expect(identical(manager, SampleImageCache.instance), isTrue);
    expect(manager.config.cacheKey, 'recipe_samples_v1');
    expect(manager.config.repo, isA<JsonCacheInfoRepository>());
    expect(manager.config.stalePeriod, const Duration(days: 30));
    expect(manager.config.maxNrOfCacheObjects, 400);
    await manager.putFile(url, bytes, fileExtension: 'png');
    expect((await manager.getFileFromCache(url))!.file.existsSync(), isTrue);
    expect(
      await File('${directory.path}/recipe_samples_v1.json').exists(),
      isTrue,
    );
  });

  test('首次下载实际落盘，后续同URL直接读取文件', () async {
    final service = _Service((_) async => _Response(bytes));
    final manager = create(service);
    final first = await firstFile(manager);
    expect(first.source, FileSource.Online);
    expect(await first.file.readAsBytes(), bytes);
    expect(await File('${directory.path}/samples.json').exists(), isTrue);
    final second = await firstFile(manager);
    expect(second.source, FileSource.Cache);
    expect(second.file.path, first.file.path);
    expect(service.calls, 1);
    expect(
      logs.where((line) => line.startsWith('[SAMPLE_CACHE]')),
      containsAll([
        '[SAMPLE_CACHE] source=online host=sample.example',
        '[SAMPLE_CACHE] source=cache host=sample.example',
      ]),
    );
    expect(
      logs.any(
        (line) => line.contains('private-value') || line.contains('/recipe/'),
      ),
      isFalse,
    );
  });

  test('dispose后新建管理器和JSON仓库，断网仍从磁盘读取同URL', () async {
    final online = _Service((_) async => _Response(bytes));
    final original = create(online);
    final downloaded = await firstFile(original);
    await close(original);
    final metadata = await File('${directory.path}/samples.json')
        .readAsString();
    expect(metadata, contains(url));
    final offline = _Service((_) async => throw const SocketException('无网络'));
    final restarted = create(offline);
    final cached = await firstFile(restarted)
        .timeout(const Duration(seconds: 2));
    expect(cached.source, FileSource.Cache);
    expect(cached.file.path, downloaded.file.path);
    expect(await cached.file.readAsBytes(), bytes);
    expect(offline.calls, 0);
  });

  test('缓存已过期时也先返回本地文件，不等待后台网络刷新', () async {
    final original = create(_Service((_) async => _Response(bytes)));
    await original.putFile(
      url,
      bytes,
      maxAge: const Duration(days: -1),
      fileExtension: 'png',
    );
    await close(original);
    final refresh = Completer<FileServiceResponse>();
    final service = _Service((_) => refresh.future);
    final restarted = create(service);
    final first = Completer<FileInfo>();
    final done = Completer<void>();
    final subscription = restarted
        .getFileStream(url)
        .listen(
          (event) {
            if (event is FileInfo && !first.isCompleted) first.complete(event);
          },
          onError: (Object error, StackTrace stack) {
            if (!first.isCompleted) first.completeError(error, stack);
          },
          onDone: done.complete,
        );
    final cached = await first.future.timeout(const Duration(seconds: 2));
    expect(cached.source, FileSource.Cache);
    expect(await cached.file.readAsBytes(), bytes);
    expect(refresh.isCompleted, isFalse);
    await service.requested.future;
    refresh.completeError(const SocketException('后台刷新断网'));
    await done.future;
    await subscription.cancel();
    expect((await restarted.getFileFromCache(url))!.file.existsSync(), isTrue);
  });

  test('不同解码尺寸并发解析，共享原始URL文件且只下载一次', () async {
    final release = Completer<void>();
    final service = _Service((_) async {
      await release.future;
      return _Response(bytes);
    });
    final manager = create(service);
    final original = CachedNetworkImageProvider(
      url,
      cacheManager: manager,
      cacheKey: url,
    );
    final thumbnail = ResizeImage(original, width: 8);
    final detail = ResizeImage(original, width: 16);
    expect(
      await thumbnail.obtainKey(ImageConfiguration.empty),
      isNot(await detail.obtainKey(ImageConfiguration.empty)),
    );
    final results = Future.wait([_resolve(thumbnail), _resolve(detail)]);
    await service.requested.future;
    release.complete();
    expect(await results, [(8, 8), (16, 16)]);
    expect(service.calls, 1);
    final repo = manager.config.repo;
    final records = await repo.getAllObjects();
    expect(records, hasLength(1));
    expect(records.single.key, url);
    expect(records.single.url, url);
  });

  test('HTTP失败不留下有效缓存，后续可重新下载', () async {
    final service = _Service((_) async => _Response(bytes, statusCode: 503));
    final failed = create(service);
    await expectLater(
      firstFile(failed),
      throwsA(isA<HttpExceptionWithStatus>()),
    );
    expect(await failed.getFileFromCache(url), isNull);
    expect(await failed.config.repo.getAllObjects(), isEmpty);
    await close(failed);
    final recovered = create(_Service((_) async => _Response(bytes)));
    expect((await firstFile(recovered)).source, FileSource.Online);
    expect(
      await (await recovered.getFileFromCache(url))!.file.readAsBytes(),
      bytes,
    );
  });

  test('内容流中断不登记有效文件，新实例不会把半张图视为缓存', () async {
    final failed = create(
      _Service((_) async => _Response(bytes, broken: true)),
    );
    await expectLater(firstFile(failed), throwsA(isA<SocketException>()));
    expect(await failed.getFileFromCache(url), isNull);
    expect(await failed.config.repo.getAllObjects(), isEmpty);
    await close(failed);
    final restarted = create(
      _Service((_) async => throw const SocketException('无网络')),
    );
    expect(await restarted.getFileFromCache(url), isNull);
  });
}
