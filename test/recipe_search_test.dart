/// [searchRecipes] / [matchRecipe] 单元测试。
///
/// 移植自小程序 `utils/recipeSearch.js`，源项目对应单测为 `scripts/verify_search.js`。
/// 这里覆盖同样的语义边界，保证两侧搜索结果一致。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/models.dart';
import 'package:film_recipe_advisor/core/recipe_search.dart';

RecipeLite _recipe({
  String id = 'r1',
  String title = 'Fujifilm X-T200 Film Simulation Recipe: Analog Cool',
  String titleZh = 'Bayer · X-T200 · 仿胶片·冷调',
  String category = 'Bayer Recipes',
  List<String> models = const ['X-T200'],
  List<String> tags = const ['场景 · 夜景'],
}) {
  return RecipeLite(
    id: id,
    title: title,
    titleZh: titleZh,
    category: category,
    models: models,
    tags: tags,
    coverRel: 'recipes/$id/cover.jpg',
  );
}

void main() {
  group('matchRecipe', () {
    test('空关键词视为命中', () {
      expect(matchRecipe(_recipe(), ''), isTrue);
    });

    test('命中英文标题，且大小写不敏感', () {
      expect(matchRecipe(_recipe(), 'analog cool'), isTrue);
      expect(matchRecipe(_recipe(), 'ANALOG COOL'), isTrue);
    });

    test('命中中文标题', () {
      expect(matchRecipe(_recipe(), '仿胶片'), isTrue);
    });

    test('命中分类', () {
      expect(matchRecipe(_recipe(), 'bayer'), isTrue);
    });

    test('命中机型', () {
      expect(matchRecipe(_recipe(), 'x-t200'), isTrue);
    });

    test('命中标签（中文标签不依赖大小写）', () {
      expect(matchRecipe(_recipe(), '夜景'), isTrue);
    });

    test('未命中任何字段时返回 false', () {
      expect(matchRecipe(_recipe(), '不存在的关键词'), isFalse);
    });

    test('机型为空数组时不会抛异常，也不误判命中机型', () {
      // 注意：标题/中文标题里也可能含机型串（源库大量如此），
      // 所以这里刻意构造一条标题里不含机型的配方，才能单独验证 models 字段。
      final recipe = _recipe(
        title: 'Some Anonymous Recipe',
        titleZh: '某条未标注机型的配方',
        models: const [],
      );
      expect(matchRecipe(recipe, 'x-t200'), isFalse);
      expect(matchRecipe(recipe, 'bayer'), isTrue);
    });
  });

  group('searchRecipes', () {
    final list = [
      _recipe(id: 'a', titleZh: 'Alpha · 冷调', models: const ['X-T200']),
      _recipe(
        id: 'b',
        titleZh: 'Beta · 暖调',
        models: const [],
        tags: const ['风格 · 复古'],
      ),
      _recipe(
        id: 'c',
        titleZh: 'Gamma · 黑白',
        category: 'X-Trans IV Recipes',
        models: const ['X100V'],
      ),
    ];

    test('空关键词原样返回入参（顺序不变、不复制）', () {
      expect(identical(searchRecipes(list, ''), list), isTrue);
      expect(identical(searchRecipes(list, '   '), list), isTrue);
    });

    test('过滤后保持源顺序', () {
      final result = searchRecipes(list, '·');
      expect(result.map((r) => r.id).toList(), ['a', 'b', 'c']);
    });

    test('能命中小程序里被单列的三类字段', () {
      expect(searchRecipes(list, 'x100v').map((r) => r.id), ['c']);
      expect(searchRecipes(list, '复古').map((r) => r.id), ['b']);
      expect(searchRecipes(list, 'X-Trans').map((r) => r.id), ['c']);
    });

    test('关键词两侧空白被 trim', () {
      expect(searchRecipes(list, '  x100v  ').map((r) => r.id), ['c']);
    });

    test('无匹配时返回空列表', () {
      expect(searchRecipes(list, 'zzzz'), isEmpty);
    });
  });
}
