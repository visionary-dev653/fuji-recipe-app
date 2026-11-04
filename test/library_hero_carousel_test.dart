import 'package:film_recipe_advisor/ui/library/library_hero_carousel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final pages = find.byKey(const ValueKey('library-hero-pages'));

  Future<void> pumpHero(
    WidgetTester tester, {
    required VoidCallback onExplore,
    required VoidCallback onCreatePhoto,
    double width = 390,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: LibraryHeroCarousel(
                onExplore: onExplore,
                onCreatePhoto: onCreatePhoto,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder pageLabel(int page) =>
      find.bySemanticsLabel(RegExp('首页推荐，第 $page 页，共 2 页'));

  void expectComparisonLayout(WidgetTester tester) {
    final artwork = find.byKey(const ValueKey('hero-comparison-artwork'));
    final action = find.byKey(const ValueKey('hero-photo-action'));
    final originalLabel = find.byKey(
      const ValueKey('hero-comparison-original-label'),
    );
    final resultLabel = find.byKey(
      const ValueKey('hero-comparison-result-label'),
    );
    expect(artwork, findsOneWidget);
    expect(action.hitTestable(), findsOneWidget);
    expect(originalLabel, findsOneWidget);
    expect(resultLabel, findsOneWidget);
    expect(find.text('原图').hitTestable(), findsOneWidget);
    expect(find.text('拍立得效果').hitTestable(), findsOneWidget);

    final pageBounds = tester.getRect(pages);
    final artworkBounds = tester.getRect(artwork);
    final actionBounds = tester.getRect(action);
    expect(artworkBounds.width, greaterThan(0));
    expect(artworkBounds.height, greaterThan(0));
    expect(
      tester.getRect(originalLabel).bottom,
      lessThanOrEqualTo(artworkBounds.top),
      reason: '原图标签应独立位于照片上方，不能覆盖照片内容',
    );
    expect(
      tester.getRect(resultLabel).bottom,
      lessThanOrEqualTo(artworkBounds.top),
      reason: '拍立得效果标签应独立位于照片上方，不能覆盖照片内容',
    );
    expect(
      artworkBounds.bottom,
      lessThan(actionBounds.top),
      reason: '照片底部与制作入口之间应保留空隙，按钮不能压住照片',
    );
    for (final bounds in [artworkBounds, actionBounds]) {
      expect(bounds.left, greaterThanOrEqualTo(pageBounds.left));
      expect(bounds.right, lessThanOrEqualTo(pageBounds.right));
      expect(bounds.top, greaterThanOrEqualTo(pageBounds.top));
      expect(bounds.bottom, lessThanOrEqualTo(pageBounds.bottom));
    }
  }

  Future<void> swipe(WidgetTester tester, double horizontalOffset) async {
    await tester.drag(pages, Offset(horizontalOffset, 0));
    await tester.pumpAndSettle();
  }

  testWidgets('首页推荐可双向手动翻页且边界不循环，图片和滑动均不触发入口', (tester) async {
    var exploreCalls = 0;
    var createPhotoCalls = 0;
    await pumpHero(
      tester,
      onExplore: () => exploreCalls++,
      onCreatePhoto: () => createPhotoCalls++,
    );

    expect(pageLabel(1), findsOneWidget);
    await tester.tapAt(tester.getTopRight(pages) + const Offset(-32, 32));
    await swipe(tester, 300);
    expect(pageLabel(1), findsOneWidget);

    await swipe(tester, -300);
    expect(pageLabel(2), findsOneWidget);
    expect(find.text('去拍立得').hitTestable(), findsOneWidget);
    await tester.tapAt(tester.getTopRight(pages) + const Offset(-32, 32));
    await swipe(tester, -300);
    expect(pageLabel(2), findsOneWidget);

    await swipe(tester, 300);
    expect(pageLabel(1), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    expect(pageLabel(1), findsOneWidget, reason: '保持手动翻页，不应自动切换');
    expect(exploreCalls, 0);
    expect(createPhotoCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('两页按钮只调用各自的配方和照片制作入口', (tester) async {
    var exploreCalls = 0;
    var createPhotoCalls = 0;
    await pumpHero(
      tester,
      onExplore: () => exploreCalls++,
      onCreatePhoto: () => createPhotoCalls++,
    );

    await tester.tap(find.text('探索配方').hitTestable());
    await tester.pumpAndSettle();
    expect(exploreCalls, 1);
    expect(createPhotoCalls, 0);

    await swipe(tester, -300);
    expectComparisonLayout(tester);
    await tester.tap(find.text('去拍立得').hitTestable());
    await tester.pumpAndSettle();
    expect(exploreCalls, 1);
    expect(createPhotoCalls, 1);
    expect(tester.takeException(), isNull);
  });

  for (final textScale in [1.6, 2.0]) {
    testWidgets('320宽屏和$textScale倍字号下两页不溢出，按钮仍可点击', (tester) async {
      var exploreCalls = 0;
      var createPhotoCalls = 0;
      await pumpHero(
        tester,
        width: 320,
        textScale: textScale,
        onExplore: () => exploreCalls++,
        onCreatePhoto: () => createPhotoCalls++,
      );

      expect(tester.takeException(), isNull);
      final explore = find.text('探索配方').hitTestable();
      expect(explore, findsOneWidget);
      expect(tester.getRect(pages).contains(tester.getCenter(explore)), isTrue);
      await tester.tap(explore);
      await tester.pumpAndSettle();
      expect(exploreCalls, 1);

      await swipe(tester, -260);
      expect(pageLabel(2), findsOneWidget);
      expect(tester.takeException(), isNull);
      expectComparisonLayout(tester);
      final createPhoto = find.text('去拍立得').hitTestable();
      expect(createPhoto, findsOneWidget);
      expect(
        tester.getRect(pages).contains(tester.getCenter(createPhoto)),
        isTrue,
      );
      await tester.tap(createPhoto);
      await tester.pumpAndSettle();
      expect(createPhotoCalls, 1);
      expect(tester.takeException(), isNull);
    });
  }
}
