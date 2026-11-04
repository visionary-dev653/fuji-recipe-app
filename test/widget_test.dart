/// 配方库冒烟测试：验证场景筛选及 Dock 文本搜索的真实数据链路。
///
/// 资产在 `setUpAll`（真实异步）里预加载后注入 App —— `testWidgets` 的 fake-async
/// 时区下真实 assets I/O 不会完成，直接让 App 自己加载会永久停在加载态。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/favorites_repository.dart';
import 'package:film_recipe_advisor/core/recipe_repository.dart';
import 'package:film_recipe_advisor/main.dart';
import 'package:film_recipe_advisor/ui/app_scope.dart';
import 'package:film_recipe_advisor/ui/library/library_page.dart';
import 'package:film_recipe_advisor/ui/home/recipe_navigation_dock.dart';
import 'package:film_recipe_advisor/ui/import/import_page.dart';

/// 探针：只报告「push 出来的路由能否取到 AppScope」。
class ScopeProbe extends StatelessWidget {
  const ScopeProbe({super.key});

  @override
  Widget build(BuildContext context) {
    final ok = AppScope.maybeOf(context) != null;
    return Scaffold(
      body: Center(child: Text(ok ? 'SCOPE_OK' : 'SCOPE_MISSING')),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RecipeRepository repo;

  setUpAll(() async {
    repo = await RecipeRepository.load();
  });

  Future<void> pumpApp(WidgetTester tester) async {
    // 注入内存收藏存储：测试环境没有 shared_preferences 插件通道，
    // 用真实实现会让启动流程抛错、页面停在错误态。
    await tester.pumpWidget(
      FilmRecipeAdvisorApp(
        repository: repo,
        favoritesStore: InMemoryFavoritesStore(),
      ),
    );
    // 两次 pump：第一次建 FutureBuilder，第二次消费 favorites.load() 的结果
    await tester.pump();
    await tester.pump();
  }

  testWidgets('渲染配方库列表页，并展示真实数据规模', (tester) async {
    await pumpApp(tester);

    // 首页采用品牌标题，图标导航仍保留可访问的入口名称。
    expect(find.text('胶片配方顾问'), findsOneWidget);
    expect(find.text('FUJIFILM\nFILM RECIPE'), findsNothing);
    expect(find.byTooltip('配方库'), findsOneWidget);

    // ⚠️ 期望值**从仓库真实数据推导**，不写死数字。
    // 收录会随用户上传增长，写死 358 会让每次新增收录都把测试打挂。
    final total = repo.recipes.length;
    expect(find.text('$total / $total'), findsOneWidget);

    // ⚠️ 这里**不再**断言「N 条未标注机型」——用户指出那个说法是错的：
    //    models 为空的配方并不是「不适用任何机型」，而是通用性更强。
    //    数据提示条现在只讲来源与规模。
    expect(find.textContaining('未标注机型'), findsNothing);
    expect(find.textContaining('共 ${repo.recipes.length} 条'), findsOneWidget);
  });

  testWidgets('首页轮播第二页进入照片制作页', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpApp(tester);
    await tester.drag(
      find.byKey(const ValueKey('library-hero-pages')),
      const Offset(-300, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('去拍立得').hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(ImportPage), findsOneWidget);
    expect(find.text('导入照片'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('首页没有顶部搜索框，展开 Dock 后只有一个文本搜索入口', (tester) async {
    await pumpApp(tester);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byTooltip('搜索配方'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byKey(const ValueKey('dock-search-field')), findsOneWidget);
  });

  testWidgets('Dock 搜索按真实配方过滤结果', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('搜索配方'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('dock-search-field')),
      '黑白',
    );
    await tester.pump();

    final matched = repo.query(keyword: '黑白').length;
    expect(matched, greaterThan(0));
    expect(matched, lessThan(repo.recipes.length));
    expect(find.text('找到 $matched 条配方'), findsOneWidget);
  });

  testWidgets('Dock 搜索无结果时展示空状态', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('搜索配方'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('dock-search-field')),
      'zzz-不存在的配方-zzz',
    );
    await tester.pump();

    expect(find.text('没有匹配的配方'), findsOneWidget);
    expect(find.text('找到 0 条配方'), findsOneWidget);
  });

  testWidgets('★ 底部导航项数量必须与页面数量一致（回归测试）', (tester) async {
    // 实际发生过的 bug：往 IndexedStack 加了「玩法」页面，却忘了给
    // NavigationBar 加对应目的地 → 点第 2 个 tab 显示的是第 3 个页面，
    // 而底部标签还写着别的名字。两者长度必须相等。
    await pumpApp(tester);

    final stack = tester.widget<IndexedStack>(find.byType(IndexedStack));
    final nav = tester.widget<RecipeNavigationDock>(
      find.byType(RecipeNavigationDock),
    );

    expect(
      nav.destinations.length,
      stack.children.length,
      reason: '导航项与页面数量不一致会导致「点 A 显示 B」',
    );
    expect(stack.children.length, 3, reason: '配方库 / 玩法 / 我的配方');
  });

  testWidgets('★ AppScope 必须覆盖 push 出来的路由（回归测试）', (tester) async {
    // 曾经的 bug：AppScope 挂在 home 里，而 push 出来的详情页挂在 Navigator 下，
    // 不是 AppScope 的后代 → 详情页取不到收藏仓储，收藏按钮直接消失。
    // 真机验证才暴露出来，单元测试完全看不见。此用例把它锁死。
    await pumpApp(tester);

    final ctx = tester.element(find.byType(LibraryPage));
    Navigator.of(ctx)
        .push(MaterialPageRoute<void>(builder: (_) => const ScopeProbe()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      find.text('SCOPE_OK'),
      findsOneWidget,
      reason: 'AppScope 必须挂在 MaterialApp.builder 上，否则二级页面取不到',
    );
    expect(find.text('SCOPE_MISSING'), findsNothing);
  });

  testWidgets('★ 场景标签筛选可切换并清空（标签即搜索词）', (tester) async {
    await pumpApp(tester);

    // 点标签 = 把标签文字当搜索关键词（搜索管道同时匹配标题/标签/机型/分类）。
    // 点 FilterChip 本体而非其内部 Text —— Text 不参与命中测试。
    final total = repo.recipes.length;
    final scene = repo.sceneChips.first;
    final n = repo.query(keyword: scene).length;
    expect(n, greaterThan(0));
    expect(n, lessThan(total));

    await tester.tap(find.widgetWithText(FilterChip, scene));
    await tester.pump();
    expect(find.text('$n / $total'), findsOneWidget);
    // 标签选中态和结果说明让用户看出当前场景，无需再占一个文本输入框。
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, scene))
          .selected,
      isTrue,
    );
    expect(find.text('「$scene」场景下的胶片灵感'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilterChip, '全部'));
    await tester.pump();
    expect(find.text('$total / $total'), findsOneWidget);
  });

  testWidgets('★ 筛选条必须是场景标签，不是机型/分类/风格', (tester) async {
    // 用户明确要求：「应该是按人像场景（比如说海滩、白天、晚上这种标签）
    // 进行分类的，而不是按机型标签分类」。
    //
    // ⚠️ 这里与小程序**不一致**（小程序同一位置放的是风格标签
    //    `['颗粒感','电影感','黑白','高饱和','复古']`），是有意为之 ——
    //    理由与覆盖率取舍写在 lib/ui/library/library_page.dart 的 _SceneBar 注释里。
    await pumpApp(tester);
    expect(repo.sceneChips, isNotEmpty);
    for (final chip in repo.sceneChips) {
      expect(
        find.widgetWithText(FilterChip, chip),
        findsOneWidget,
        reason: '缺场景标签「$chip」',
      );
    }
    // 不应出现机型/分类
    expect(find.widgetWithText(FilterChip, 'X-Trans IV'), findsNothing);
    // 也不应出现风格标签（用户要的是场景）
    expect(find.widgetWithText(FilterChip, '颗粒感'), findsNothing);
  });
}
