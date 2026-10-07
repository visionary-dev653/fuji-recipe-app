/// 配方库列表页冒烟测试：验证「仓库 → 渲染 → 搜索 → 空状态」全链路。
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

    // 「配方库」现在同时出现在 AppBar 标题与底部导航，共 2 处
    expect(find.text('配方库'), findsNWidgets(2));

    // ⚠️ 期望值**从仓库真实数据推导**，不写死数字。
    // 收录会随用户上传增长，写死 358 会让每次新增收录都把测试打挂。
    final total = repo.recipes.length;
    expect(find.text('$total / $total'), findsOneWidget);

    // 未标注机型数必须显式展示，而不是被静默吞掉
    expect(
      find.textContaining('${repo.unspecifiedModelCount} 条未标注机型'),
      findsOneWidget,
    );
  });

  testWidgets('搜索能过滤列表', (tester) async {
    await pumpApp(tester);

    await tester.enterText(find.byType(TextField), '黑白');
    await tester.pump();

    final total = repo.recipes.length;
    expect(find.text('$total / $total'), findsNothing);
    final counter = find.textContaining(' / $total');
    expect(counter, findsOneWidget);
    // 结果数应严格小于全量
    final label = tester.widget<Text>(counter).data!;
    final matched = int.parse(label.split(' / ').first);
    expect(matched, greaterThan(0));
    expect(matched, lessThan(total));
  });

  testWidgets('搜索无结果时展示空状态', (tester) async {
    await pumpApp(tester);

    await tester.enterText(find.byType(TextField), 'zzz-不存在的配方-zzz');
    await tester.pump();

    expect(find.text('没有匹配的配方'), findsOneWidget);
    expect(find.text('0 / ${repo.recipes.length}'), findsOneWidget);
  });

  testWidgets('★ 底部导航项数量必须与页面数量一致（回归测试）', (tester) async {
    // 实际发生过的 bug：往 IndexedStack 加了「玩法」页面，却忘了给
    // NavigationBar 加对应目的地 → 点第 2 个 tab 显示的是第 3 个页面，
    // 而底部标签还写着别的名字。两者长度必须相等。
    await pumpApp(tester);

    final stack = tester.widget<IndexedStack>(find.byType(IndexedStack));
    final nav = tester.widget<NavigationBar>(find.byType(NavigationBar));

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

  testWidgets('分类筛选可切换并清空', (tester) async {
    await pumpApp(tester);

    // 点 FilterChip 本体而非其内部 Text：Text 不参与命中测试，
    // 直接 tap(find.text(...)) 会报 "would not hit test on the specified widget"。
    // 期望值同样从仓库推导：分类条数会随收录增长而变化
    final inCategory = repo.query(category: 'X-Trans IV Recipes').length;
    final total = repo.recipes.length;

    await tester.tap(find.widgetWithText(FilterChip, 'X-Trans IV'));
    await tester.pump();
    expect(find.text('$inCategory / $total'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilterChip, '全部'));
    await tester.pump();
    expect(find.text('$total / $total'), findsOneWidget);
  });
}
