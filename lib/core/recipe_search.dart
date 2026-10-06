/// 配方库搜索纯函数。
///
/// 移植自微信小程序 `miniprogram/utils/recipeSearch.js`（S6-2，零微信耦合）。
/// 混合匹配：中文标签 / 机型 / 标题 / 分类，一个关键词同时命中四类字段。
///
/// **语义对齐**：本实现刻意逐行对应源 JS，包括大小写处理与空关键词行为，
/// 以便用同一批用例对比两侧结果（源项目有 `scripts/verify_search.js` 单测）。
library;

import 'models.dart';

/// 单条配方是否命中关键词。
///
/// 对应源 `matchRecipe(recipe, keyword)`。
/// [keyword] 应为已 trim 的关键词；命中 [RecipeLite.title] / [RecipeLite.titleZh] /
/// [RecipeLite.category] / [RecipeLite.models] / [RecipeLite.tags] 任一即算命中。
bool matchRecipe(RecipeLite recipe, String keyword) {
  if (keyword.isEmpty) return true;

  final kw = keyword.toLowerCase();
  bool hit(String? s) => (s ?? '').toLowerCase().contains(kw);

  if (hit(recipe.title)) return true;
  if (hit(recipe.titleZh)) return true;
  if (hit(recipe.category)) return true;
  if (recipe.models.any(hit)) return true;
  // 中文标签不做小写化（无意义），但统一走 hit 不影响结果
  if (recipe.tags.any(hit)) return true;
  return false;
}

/// 过滤配方列表，**顺序保持不变**。
///
/// 对应源 `searchRecipes(recipes, keyword)`：
/// 关键词 trim 后为空时原样返回入参（不复制、不重排）。
List<RecipeLite> searchRecipes(List<RecipeLite> recipes, String keyword) {
  final kw = keyword.trim();
  if (kw.isEmpty) return recipes;
  return recipes.where((r) => matchRecipe(r, kw)).toList(growable: false);
}
