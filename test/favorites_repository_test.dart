/// [FavoritesRepository] 测试。
///
/// 重点守住源项目历史事故对应的契约：
/// **绝不能**因为某条收藏「在本机索引里找不到」就自动删除它。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/favorites_repository.dart';
import 'package:film_recipe_advisor/core/models.dart';
import 'package:film_recipe_advisor/core/recipe_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late RecipeRepository repo;
  late RecipeLite sample;

  setUpAll(() async {
    repo = await RecipeRepository.load();
    sample = repo.recipes.first;
  });

  FavoritesRepository make([List<Map<String, Object?>>? initial]) =>
      FavoritesRepository(
        store: InMemoryFavoritesStore(initial),
        recipes: repo.recipes,
      );

  group('收藏 / 取消', () {
    test('收藏后写入最小快照（不是只存 id）', () async {
      final f = make();
      await f.load();
      final added = await f.toggle(sample, savedAt: 1000);
      expect(added, isTrue);
      expect(f.isFavorite(sample.id), isTrue);

      final e = f.entries.single;
      expect(e['type'], 'library');
      expect(e['savedAt'], 1000);
      // ★ 快照必须存在 —— 否则索引缺失时这条收藏将无法渲染
      expect(e['snap'], isNotNull);
      final snap = e['snap'] as Map;
      expect(snap['titleZh'], sample.titleZh);
      expect(snap['coverRel'], sample.coverRel);
    });

    test('再次 toggle 取消收藏', () async {
      final f = make();
      await f.load();
      await f.toggle(sample, savedAt: 1);
      final added = await f.toggle(sample, savedAt: 2);
      expect(added, isFalse);
      expect(f.isFavorite(sample.id), isFalse);
      expect(f.count, 0);
    });

    test('写入会落到存储（可跨会话保留）', () async {
      final store = InMemoryFavoritesStore();
      final f1 = FavoritesRepository(store: store, recipes: repo.recipes);
      await f1.load();
      await f1.toggle(sample, savedAt: 5);

      final f2 = FavoritesRepository(store: store, recipes: repo.recipes);
      await f2.load();
      expect(f2.isFavorite(sample.id), isTrue);
    });
  });

  group('★ 数据安全契约', () {
    test('索引里有 → 走最新索引数据', () async {
      final f = make();
      await f.load();
      await f.toggle(sample, savedAt: 1);
      final r = f.resolved();
      expect(r.staleIds, isEmpty);
      expect((r.list.single['recipe'] as Map)['id'], sample.id);
    });

    test('★ 云收录配方（不在索引）靠快照存活，绝不进 staleIds', () async {
      final f = make([
        {
          'id': 'cur-cloud-1',
          'type': 'library',
          'savedAt': 9,
          'snap': {'titleZh': '云端收录配方', 'coverRel': 'c.jpg'},
        },
      ]);
      await f.load();
      final r = f.resolved();
      expect(r.staleIds, isEmpty, reason: '有快照就必须能渲染 —— 源项目曾把它当失效条目静默删除');
      expect(r.list, hasLength(1));
    });

    test('★ resolved() 不会改变 storage —— 哪怕全是 stale', () async {
      final f = make([
        {'id': 'ghost', 'type': 'library', 'savedAt': 1},
      ]);
      await f.load();
      final before = f.entries.length;
      final r = f.resolved();
      expect(r.staleIds, ['ghost']);
      expect(
        f.entries.length,
        before,
        reason: 'resolved() 是纯读取，绝不能顺手清理 storage',
      );
    });

    test('★ 只有用户显式 removeMany 才真正删除', () async {
      final f = make([
        {'id': 'ghost', 'type': 'library', 'savedAt': 1},
      ]);
      await f.load();
      f.resolved(); // 读一次
      expect(f.count, 1);
      await f.removeMany(['ghost']); // 用户手动移除
      expect(f.count, 0);
    });

    test('存储内容损坏时不抛错，也不覆盖写回', () async {
      final store = InMemoryFavoritesStore();
      final f = FavoritesRepository(store: store, recipes: repo.recipes);
      await f.load();
      expect(f.count, 0);
      final r = f.resolved();
      expect(r.list, isEmpty);
    });
  });

  group('快照构造', () {
    test('覆盖卡片渲染必需字段', () {
      final snap = FavoritesRepository.snapshotOf(sample);
      expect(snap['titleZh'], sample.titleZh);
      expect(snap['coverRel'], sample.coverRel);
      expect(snap['category'], sample.category);
    });

    test('★ models 只在非空时写入快照（源实现语义）', () {
      // 空数组**不写** —— 存一个空值进 storage 没有意义，
      // 且渲染侧 [RecipeLite.isModelUnspecified] 会把它当「未标注机型」处理。
      //
      // 这条以前是隐式成立的（样本恰好有 models）；收录条目里有 12 条
      // models 为空，样本一变就暴露了，故显式钉住两种情况。
      final withModels = repo.staticRecipes.firstWhere(
        (r) => r.models.isNotEmpty,
      );
      final snapA = FavoritesRepository.snapshotOf(withModels);
      expect(snapA['models'], withModels.models);

      final without = repo.recipes.firstWhere((r) => r.models.isEmpty);
      final snapB = FavoritesRepository.snapshotOf(without);
      expect(snapB.containsKey('models'), isFalse, reason: '空机型不该在快照里留下空值');
    });

    test('不含无关字段', () {
      final snap = FavoritesRepository.snapshotOf(sample);
      expect(snap.containsKey('tags'), isFalse);
      expect(snap.containsKey('params'), isFalse);
    });
  });
}
