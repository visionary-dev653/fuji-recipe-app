/// 「我的配方」收藏页。
///
/// ⚠️ 关键约束（源项目历史事故）：`resolveList` 返回的 `staleIds` **绝不能**
/// 用来自动清理 storage —— 判「失效」的唯一依据只是本地静态索引，
/// 而云收录配方（`cur-`）天然不在索引内，曾被这样静默永久删除。
/// 本页对 stale 条目只做**提示 + 用户手动移除**。
library;

import 'package:flutter/material.dart';

import '../../core/favorites.dart';
import '../../core/favorites_repository.dart';
import '../../core/recipe_repository.dart';
import '../detail/recipe_detail_page.dart';

class FavoritesPage extends StatelessWidget {
  const FavoritesPage({
    super.key,
    required this.repository,
    required this.favorites,
    this.onBrowse,
  });

  final RecipeRepository repository;
  final FavoritesRepository favorites;

  /// 空状态时「去配方库看看」的回调。
  final VoidCallback? onBrowse;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);

    return AnimatedBuilder(
      animation: favorites,
      builder: (context, _) {
        // ⚠️ 必须带 AppBar：没有它时列表会顶到状态栏下面（截图实测过）。
        //    配方库页有自己的 AppBar，这里保持一致。
        return Scaffold(
          appBar: AppBar(
            title: const Text('我的配方'),
            actions: [
              if (favorites.count > 0)
                Padding(
                  padding: const EdgeInsets.only(right: 14),
                  child: Center(
                    child: Text(
                      '${favorites.count} 条',
                      style: t.textTheme.bodySmall?.copyWith(
                        color: t.hintColor,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          body: Builder(
            builder: (context) {
              if (!favorites.isLoaded) {
                return const Center(child: CircularProgressIndicator());
              }

              final resolved = favorites.resolved();
              final list = resolved.list;
              final stale = resolved.staleIds;

              if (list.isEmpty && stale.isEmpty) {
                return _empty(t);
              }

              return ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  for (final item in list) _card(context, t, item),
                  if (stale.isNotEmpty) _staleSection(t, stale),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget _empty(ThemeData t) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.bookmark_border, size: 56, color: t.hintColor),
          const SizedBox(height: 14),
          Text('还没有收藏的配方', style: t.textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(
            '在配方详情页点「收藏」，就会出现在这里。\n收藏只存在本机，不会上传。',
            textAlign: TextAlign.center,
            style: t.textTheme.bodySmall?.copyWith(color: t.hintColor),
          ),
          if (onBrowse != null) ...[
            const SizedBox(height: 18),
            FilledButton.tonalIcon(
              onPressed: onBrowse,
              icon: const Icon(Icons.search),
              label: const Text('去配方库看看'),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _card(BuildContext context, ThemeData t, JsonMap item) {
    final id = '${item['id']}';
    final recipe = item['recipe'] as JsonMap?;
    final card = toCardFields(recipe, id);
    // 静态索引里有该配方才允许跳详情；云收录/引擎配方只展示卡片
    final inIndex = repository.findLiteById(id) != null;

    return Dismissible(
      key: ValueKey(id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: t.colorScheme.errorContainer,
        child: Icon(
          Icons.delete_outline,
          color: t.colorScheme.onErrorContainer,
        ),
      ),
      onDismissed: (_) {
        favorites.removeMany([id]);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('已取消收藏「${card.title}」')));
      },
      child: ListTile(
        leading: _thumb(t, recipe),
        title: Text(card.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          card.meta,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: t.textTheme.bodySmall,
        ),
        trailing: inIndex
            ? const Icon(Icons.chevron_right, size: 20)
            : Tooltip(
                message: '该配方不在本机索引内，仅能查看卡片',
                child: Icon(Icons.cloud_outlined, size: 18, color: t.hintColor),
              ),
        onTap: inIndex
            ? () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      RecipeDetailPage(repository: repository, recipeId: id),
                ),
              )
            : null,
      ),
    );
  }

  Widget _thumb(ThemeData t, JsonMap? recipe) {
    final label = toCardFields(recipe, '').title;
    // 源图在微信云存储，APP 取不到（见 docs/环境搭建记录.md §6），用占位块
    return Container(
      width: 54,
      height: 54,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        color: t.colorScheme.surfaceContainerHighest,
      ),
      alignment: Alignment.center,
      child: Text(
        label.isEmpty ? '?' : label.characters.first,
        style: t.textTheme.titleMedium?.copyWith(color: t.hintColor),
      ),
    );
  }

  /// stale 条目：**只提示，不自动删除**。
  Widget _staleSection(ThemeData t, List<String> stale) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.help_outline, size: 16, color: t.hintColor),
            const SizedBox(width: 6),
            Text(
              '无法显示的条目（${stale.length}）',
              style: t.textTheme.labelLarge?.copyWith(color: t.hintColor),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          '这些收藏在本机索引里找不到对应配方，也没有留下渲染快照。'
          '它们**不会被自动删除** —— 云端收录的配方本来就不在本机索引里。'
          '确认不再需要时可手动移除。',
          style: t.textTheme.bodySmall?.copyWith(color: t.hintColor),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final id in stale)
              Chip(
                visualDensity: VisualDensity.compact,
                label: Text(id, style: const TextStyle(fontSize: 11)),
                onDeleted: () => favorites.removeMany([id]),
                deleteIcon: const Icon(Icons.close, size: 14),
              ),
          ],
        ),
      ],
    ),
  );
}
