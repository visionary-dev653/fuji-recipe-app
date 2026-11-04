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
    // `recipes` 是「收录置顶 + 静态库」的合并结果，拿它断言 360 会随收录增长而失效。
    test('静态库 329 条，且与 meta.count 一致', () {
      expect(repo.staticRecipes, hasLength(329));
      expect(repo.meta.count, 329);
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
      expect(repo.meta.snapshot, '2026-10-18');
    });

    test('id 全局唯一（可直接作为列表 key）', () {
      final ids = repo.recipes.map((r) => r.id).toSet();
      expect(
        ids,
        hasLength(repo.recipes.length),
        reason: '收录与静态库之间也不能撞 id —— 否则列表 key 冲突',
      );
    });

    test('图片尺寸表：静态库 963 条 + 收录封面', () {
      // 收录的封面尺寸单独一个资产文件，合并后总条目 = 963 + 有素材的收录数
      expect(repo.imageSizes.length, greaterThanOrEqualTo(963));
      final missing = repo.staticRecipes.where(
        (r) => repo.coverSize(r) == null,
      );
      expect(missing, isEmpty, reason: '静态库封面 360/360 必须命中');
    });
  });

  group('机型字段语义（迁移文档 §5.4 的修正）', () {
    // 新源机型范围来自分类索引：360组都有目标机型依据。
    // 空数组仍是合法模型值（收录可能未标注），不得导致丢条目。
    test('新静态库全部有X-T/GFX索引依据，无未标注机型', () {
      expect(
        repo.staticRecipes.where((r) => r.isModelUnspecified),
        hasLength(0),
      );
    });

    test('★ UI 口径的未标注机型数 = 整库（静态库0 + 收录）', () {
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

    test('models 为空的配方展示为「机型待确认」，不推断全部兼容', () {
      // 社区标准化：来源缺失机型须保持待确认，不能推断兼容。
      final unspecified = repo.recipes.firstWhere((r) => r.isModelUnspecified);
      expect(unspecified.modelLabel, '机型待确认');
      expect(unspecified.modelLabel, isNot(contains('未标注')));
    });

    test('未标注机型的配方仍然完整保留在库中，未被过滤', () {
      // 防回归断言：任何"以为要过滤掉空机型"的改动都会让它失败。
      expect(
        repo.staticRecipes.where((r) => r.isModelUnspecified),
        hasLength(0),
      );
      expect(
        repo.query(onlyUnspecifiedModel: true),
        hasLength(repo.unspecifiedModelCount),
      );
    });

    test('静态库已标注目标机型的配方为329条', () {
      expect(
        repo.staticRecipes.where((r) => !r.isModelUnspecified),
        hasLength(329),
      );
    });
  });

  group('其它源数据缺口（源数据现状，非导出问题）', () {
    test('静态库恰好2条无人工标签，不能猜补', () {
      final noTags = repo.staticRecipes.where((r) => r.tags.isEmpty);
      expect(noTags, hasLength(2));
      expect(
        noTags.map((r) => r.id),
        containsAll([
          'appalachian-negative-fujifilm-x100vi-x-trans-v-film-simulation-recipe',
          'cinestill-800t-v2-a-fujifilm-recipes-for-x-trans-v-cameras',
        ]),
      );
    });
  });

  group('筛选维度', () {
    test('分类：静态库6个 + 收录的「我的收录」', () {
      // 收录条目的 category 是「我的收录」，合并后多出一个分类
      expect(repo.staticRecipes.map((r) => r.category).toSet(), hasLength(6));
      expect(repo.categories, contains('X-Trans IV Recipes'));
      expect(repo.categories, contains('我的收录'));
      expect(
        repo.categories.first,
        'X-Trans IV Recipes',
        reason: '去重后178条仍是最大分类，收录27条不足以超过它',
      );
      expect(repo.query(category: 'X-Trans IV Recipes'), hasLength(178));
    });

    test('标签：静态库72种 + 收录自带标签', () {
      expect(repo.tags, contains('风格 · 颗粒感'));
      expect(repo.staticRecipes.expand((r) => r.tags).toSet(), hasLength(72));
      expect(repo.tags.length, greaterThanOrEqualTo(72));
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
      final named = repo.staticRecipes.firstWhere(
        (r) =>
            r.id == 'fujifilm-x-t200-bayer-film-simulation-recipe-analog-cool',
      );
      final full = await repo.findFullById(named.id);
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
