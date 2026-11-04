import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:film_recipe_advisor/core/models.dart';
import 'package:film_recipe_advisor/core/recipe_repository.dart';
import 'package:film_recipe_advisor/ui/library/library_page.dart';
import 'package:film_recipe_advisor/ui/sample_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';

class _Files extends BaseCacheManager {
  _Files(this.info);
  final FileInfo info;
  final cachedUrls = <String>{};
  final requestedKeys = <String?>[];
  int downloads = 0;
  int removals = 0;
  bool fail = false;
  Completer<void>? pending;

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) async* {
    requestedKeys.add(key);
    if (!cachedUrls.contains(url)) {
      downloads++;
      final held = pending;
      if (held != null) await held.future;
      if (fail) throw StateError('controlled download failure');
      cachedUrls.add(url);
    }
    yield FileInfo(info.file, FileSource.Cache, info.validTill, url);
  }

  @override
  Future<void> removeFile(String key) async {
    removals++;
    cachedUrls.remove(key);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Library extends Fake implements RecipeRepository {
  @override
  final recipes = const [
    RecipeLite(
      id: 'retry-card',
      title: 'Retry Card',
      titleZh: '样片重试卡片',
      category: '',
      models: ['X100VI'],
      tags: [],
      coverRel: 'https://samples.example.com/card-retry.jpg',
    ),
  ];

  @override
  List<String> get sceneChips => const [];

  @override
  List<RecipeLite> query({
    String keyword = '',
    String? category,
    String? tag,
    String? model,
    bool onlyUnspecifiedModel = false,
  }) => recipes;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const url = 'https://samples.example.com/persistent.png';
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory directory;
  late FileInfo info;

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('sample-image-widget-');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, (_) async => directory.path);
    final file = await IOFileSystem('fixture').createFile('sample.jpg');
    await file.writeAsBytes(
      await File('assets/images/library-hero.jpg').readAsBytes(),
    );
    info = FileInfo(
      file,
      FileSource.Cache,
      DateTime.now().add(const Duration(days: 30)),
      url,
    );
  });

  tearDown(() {
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });

  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, null);
    await directory.delete(recursive: true);
  });

  Future<void> waitFor(WidgetTester tester, bool Function() ready) async {
    for (var i = 0; i < 100 && !ready(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(ready(), isTrue, reason: '真实图片解码需有界等待完成');
  }

  Finder decoded() => find.byWidgetPredicate(
    (widget) => widget is RawImage && widget.image != null,
  );

  Future<void> show(WidgetTester tester, _Files files, {int? width}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 160,
            height: 160,
            child: SampleImage(
              url: url,
              cacheWidth: width,
              cacheManager: files,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('使用持久manager与URL文件key，保留各页解码尺寸且不延迟命中图片', (tester) async {
    final files = _Files(info);
    await show(tester, files, width: 120);
    final image = tester.widget<CachedNetworkImage>(
      find.byType(CachedNetworkImage),
    );
    expect(image.cacheManager, same(files));
    expect(image.cacheKey, url);
    expect(image.memCacheWidth, 120);
    expect(image.maxWidthDiskCache, isNull);
    expect(image.fadeInDuration, Duration.zero);
    expect(image.fadeOutDuration, Duration.zero);
    await waitFor(tester, () => decoded().evaluate().isNotEmpty);
    expect(files.downloads, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('普通重建、离页返回及不同解码尺寸复用同URL原始文件', (tester) async {
    final files = _Files(info);
    await show(tester, files, width: 120);
    await waitFor(tester, () => decoded().evaluate().isNotEmpty);
    await show(tester, files, width: 120);
    expect(files.downloads, 1);
    await tester.pumpWidget(const SizedBox());
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    await show(tester, files, width: 360);
    await waitFor(tester, () => decoded().evaluate().isNotEmpty);
    expect(files.downloads, 1);
    expect(files.requestedKeys, everyElement(url));
    expect(files.requestedKeys.length, greaterThanOrEqualTo(2));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('加载与失败状态区分，失败后可手动重试并显示图片', (tester) async {
    final held = Completer<void>();
    final files = _Files(info)
      ..pending = held
      ..fail = true;
    await show(tester, files);
    await waitFor(tester, () => files.downloads == 1);
    expect(find.text('样片载入中'), findsOneWidget);
    expect(find.text('重试图片'), findsNothing);
    held.complete();
    await waitFor(tester, () => find.text('重试图片').evaluate().isNotEmpty);
    expect(find.text('样片载入中'), findsNothing);
    files.fail = false;
    files.pending = null;
    await tester.tap(find.text('重试图片'));
    await waitFor(tester, () => decoded().evaluate().isNotEmpty);
    expect(files.downloads, 2);
    expect(files.removals, 1);
    expect(find.text('重试图片'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('失败后普通重建不自动重复请求，可自定义加载与错误占位', (tester) async {
    final files = _Files(info)..fail = true;
    Widget tree() => MaterialApp(
      home: SampleImage(
        url: url,
        cacheManager: files,
        placeholderBuilder: (_) => const Text('自定义加载'),
        errorBuilder: (_, error, retry) =>
            TextButton(onPressed: retry, child: const Text('自定义重试')),
      ),
    );
    await tester.pumpWidget(tree());
    await waitFor(tester, () => find.text('自定义重试').evaluate().isNotEmpty);
    await tester.pumpWidget(tree());
    await tester.pump();
    expect(files.downloads, 1);
    expect(find.text('自定义重试'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('收藏尺寸与两倍字号的错误占位仍可重试且不溢出', (tester) async {
    final files = _Files(info)..fail = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: SizedBox(
                width: 64,
                height: 64,
                child: SampleImage(url: url, cacheManager: files),
              ),
            ),
          ),
        ),
      ),
    );
    await waitFor(tester, () => find.text('重试图片').evaluate().isNotEmpty);
    expect(tester.takeException(), isNull);
    expect(find.text('重试图片').hitTestable(), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('库卡片保留独立导航名称且重试按钮可点和无障碍可达', (tester) async {
    final semantics = tester.ensureSemantics();
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    try {
      await tester.pumpWidget(
        MaterialApp(home: LibraryPage(repository: _Library())),
      );
      await waitFor(tester, () => find.text('重试图片').evaluate().isNotEmpty);
      expect(find.text('重试图片').hitTestable(), findsOneWidget);
      final retry = find.bySemanticsLabel('重试图片');
      expect(retry, findsOneWidget);
      expect(
        tester
            .getSemantics(retry)
            .getSemanticsData()
            .hasAction(SemanticsAction.tap),
        isTrue,
      );
      expect(find.bySemanticsLabel('样片重试卡片，X100VI，查看配方'), findsOneWidget);
      await tester.tap(find.text('重试图片'));
      await waitFor(
        tester,
        () =>
            tester
                    .widget<CachedNetworkImage>(find.byType(CachedNetworkImage))
                    .key ==
                const ValueKey((
                  'https://samples.example.com/card-retry.jpg',
                  1,
                )) &&
            find.text('重试图片').evaluate().isNotEmpty,
      );
      expect(find.byType(LibraryPage), findsOneWidget, reason: '重试不能误触整卡导航');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      // 真实共享 manager 的磁盘清理使用 10 秒计时器；推进测试时钟使其完成。
      await tester.pump(const Duration(seconds: 11));
    } finally {
      semantics.dispose();
    }
  });
}
