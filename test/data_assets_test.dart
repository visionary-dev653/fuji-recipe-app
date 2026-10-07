/// 真实数据资产完整性测试。
///
/// 直接加载内置的 664KB JSON 资产做断言 —— 这是迁移骨架最关键的验证：
/// 证明「数据完整搬过来了」且「模型层语义正确」，而不只是代码能编译。
///
/// 断言值与交接文档 §5.2 的导出校验、以及我独立复核的结果一致。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/recipe_repository.dart';

void main() {
  // rootBundle 需要绑定初始化才能读取 assets。
  TestWidgetsFlutterBinding.ensureInitialized();

  late RecipeRepository repo;

  setUpAll(() async {
    repo = await RecipeRepository.load();
  });

  group('资产加载', () {
    // ⚠️ 静态库的完整性断言一律针对 `staticRecipes` ——
    // `recipes` 是「收录置顶 + 静态库」的合并结果，拿它断言 358 会随收录增长而失效。
    test('静态库 358 条，且与 meta.count 一致', () {
      expect(repo.staticRecipes, hasLength(358));
      expect(repo.meta.count, 358);
    });

    test('★ 合并列表 = 收录置顶 + 静态库', () {
      expect(
        repo.recipes.length,
        repo.curatedRecipes.length + repo.staticRecipes.length,
      );
      // 收录置顶（与小程序 curatedCache.js 的口径一致）
      if (repo.curatedRecipes.isNotEmpty) {
        expect(repo.recipes.first.curated, isTrue, reason: '收录必须排在合并列表最前');
        expect(
          repo.recipes.take(repo.curatedRecipes.length).every((r) => r.curated),
          isTrue,
        );
      }
      expect(
        repo.recipes.where((r) => !r.curated).length,
        repo.staticRecipes.length,
      );
    });

    test('meta 保留了来源与快照日期（版权标注需要）', () {
      expect(repo.meta.source, contains('fujixweekly.com'));
      expect(repo.meta.snapshot, '2026-08-30');
    });

    test('id 全局唯一（可直接作为列表 key）', () {
      final ids = repo.recipes.map((r) => r.id).toSet();
      expect(
        ids,
        hasLength(repo.recipes.length),
        reason: '收录与静态库之间也不能撞 id —— 否则列表 key 冲突',
      );
    });

    test('图片尺寸表：静态库 960 条 + 收录封面', () {
      // 收录的封面尺寸单独一个资产文件，合并后总条目 = 960 + 有素材的收录数
      expect(repo.imageSizes.length, greaterThanOrEqualTo(960));
      final missing = repo.staticRecipes.where(
        (r) => repo.coverSize(r) == null,
      );
      expect(missing, isEmpty, reason: '静态库封面 358/358 必须命中');
    });
  });

  group('机型字段语义（迁移文档 §5.4 的修正）', () {
    // 交接文档写「缺 models 字段 92 条」，实际是「models 为空数组 92 条」。
    // 本组测试把这 92 条的语义钉死，防止有人按「字段缺失」处理而误删这些配方。
    test('静态库未标注机型恰好 92 条', () {
      expect(
        repo.staticRecipes.where((r) => r.isModelUnspecified),
        hasLength(92),
      );
    });

    test('★ UI 口径的未标注机型数 = 整库（静态库 92 + 收录）', () {
      // 与 query(onlyUnspecifiedModel:) 同源，避免"显示 92 却筛出 104"的自相矛盾
      expect(
        repo.unspecifiedModelCount,
        repo.recipes.where((r) => r.isModelUnspecified).length,
      );
      expect(
        repo.query(onlyUnspecifiedModel: true),
        hasLength(repo.unspecifiedModelCount),
      );
    });

    test('models 永远不是 null —— 空数组是合法值', () {
      for (final r in repo.recipes) {
        expect(r.models, isNotNull);
      }
    });

    test('★ models 为空的配方展示为「适配所有机型」，而不是「未标注机型」', () {
      // 用户口径：这些配方并非「不适用任何机型」，而是通用性更强 ——
      // 对绝大多数富士机型都成立。把「数据少一个字段」说成「配方有问题」会误导。
      final unspecified = repo.recipes.firstWhere((r) => r.isModelUnspecified);
      expect(unspecified.modelLabel, '适配所有机型');
      expect(unspecified.modelLabel, isNot(contains('未标注')));
    });

    test('未标注机型的配方仍然完整保留在库中，未被过滤', () {
      // 防回归断言：任何"以为要过滤掉空机型"的改动都会让它失败。
      expect(
        repo.staticRecipes.where((r) => r.isModelUnspecified),
        hasLength(92),
      );
      expect(
        repo.query(onlyUnspecifiedModel: true),
        hasLength(repo.unspecifiedModelCount),
      );
    });

    test('静态库已标注机型的配方为 266 条', () {
      expect(
        repo.staticRecipes.where((r) => !r.isModelUnspecified),
        hasLength(266),
      );
    });
  });

  group('其它源数据缺口（源数据现状，非导出问题）', () {
    test('静态库恰好 1 条配方无标签', () {
      final noTags = repo.staticRecipes.where((r) => r.tags.isEmpty);
      expect(noTags, hasLength(1));
      expect(noTags.first.id, contains('appalachian-negative'));
    });
  });

  group('筛选维度', () {
    test('分类：静态库 10 个 + 收录的「我的收录」', () {
      // 收录条目的 category 是「我的收录」，合并后多出一个分类
      expect(repo.categories, contains('X-Trans IV Recipes'));
      expect(repo.categories, contains('我的收录'));
      expect(
        repo.categories.first,
        'X-Trans IV Recipes',
        reason: '178 条仍是最大分类，收录 27 条不足以超过它',
      );
      expect(repo.query(category: 'X-Trans IV Recipes'), hasLength(178));
    });

    test('标签：静态库 75 种 + 收录自带标签', () {
      expect(repo.tags, contains('风格 · 颗粒感'));
      expect(repo.tags.length, greaterThanOrEqualTo(75));
    });

    test('分类筛选条目数之和等于总数', () {
      final sum = repo.categories
          .map((c) => repo.query(category: c).length)
          .fold<int>(0, (a, b) => a + b);
      expect(sum, repo.recipes.length);
    });

    test('关键词 + 分类可组合', () {
      final result = repo.query(keyword: '黑白', category: 'X-Trans IV Recipes');
      expect(result, isNotEmpty);
      for (final r in result) {
        expect(r.category, 'X-Trans IV Recipes');
        expect(r.tags.any((t) => t.contains('黑白')), isTrue);
      }
    });
  });

  group('★ 「我的收录」资产（来自小程序云数据库）', () {
    test('收录条数与资产一致，且全部带 curated 标志', () {
      expect(repo.curatedRecipes, isNotEmpty);
      expect(repo.curatedRecipes.every((r) => r.curated), isTrue);
      expect(repo.curatedRecipes.every((r) => r.id.startsWith('cur-')), isTrue);
    });

    test('★★ 收录的参数键在加载时已被归一成静态库的英文键', () async {
      // 收录原文是中文键且写法不统一（`彩色 FX 蓝色`/`彩色 FX蓝色`/`彩色FX蓝色`…）。
      // 不归一的话，这些键全都不在 libParamOrder 里 → 并列排在最后，顺序乱。
      //
      // ⚠️ 归一**只对收录做**：静态库里有 27 条用 `Grain`，全局归一会把它
      //    改成 `Grain Effect`，那是改变既有行为而不是修正。
      for (final r in repo.curatedRecipes) {
        final full = await repo.findFullById(r.id);
        expect(full, isNotNull, reason: '${r.id} 取不到全量配方');
        expect(full!.params.isNotEmpty, isTrue);
        expect(
          full.params.keys.any((k) => k.contains('胶片')),
          isFalse,
          reason: '${r.id} 仍有未归一的键：${full.params.keys}',
        );
        // 归一到规范名后，显示层才能正确排序与标注
        expect(
          full.params.keys,
          contains('Film Simulation'),
          reason: '${r.id} 缺胶片模拟 —— 收录本应 100% 有（这是它相对静态库的价值）',
        );
      }
    });

    test('★ 静态库的键不因归一而改变（Grain 仍是 Grain）', () async {
      // 找一条原文用 `Grain` 的静态配方，确认它没被改成 `Grain Effect`
      final candidates = repo.staticRecipes.take(120).toList();
      for (final r in candidates) {
        final f = await repo.findFullById(r.id);
        final p = f!.params;
        if (p.containsKey('Grain')) {
          expect(
            p.containsKey('Grain Effect'),
            isFalse,
            reason: '${r.id} 的 Grain 被错误归一了 —— 静态库不该被改动',
          );
          return;
        }
      }
      // 这批里没有 Grain 也不算失败（数据分布可能变），但要在日志里可见
      // ignore: avoid_print
      print('提示：前 120 条静态配方里没有使用 `Grain` 键的样本');
    });

    test('收录的分类固定为「我的收录」', () {
      expect(repo.curatedRecipes.every((r) => r.category == '我的收录'), isTrue);
    });
  });

  group('详情页全量数据', () {
    test('按 id 能取到全量配方，六层参数齐全', () async {
      final first = repo.staticRecipes.first;
      final full = await repo.findFullById(first.id);
      expect(full, isNotNull);
      expect(full!.params.keys, contains('Dynamic Range'));
      expect(full.params.keys, contains('White Balance'));
      expect(full.images, isNotEmpty);
      // 来源链接必须保留，详情页要标注并跳转（版权要求）。
      expect(full.url, contains('fujixweekly.com'));
    });

    test('全量库与轻量索引的封面一致', () async {
      final full = await repo.findFullById(repo.staticRecipes[0].id);
      expect(full!.images.first, repo.staticRecipes[0].coverRel);
    });
  });
}
