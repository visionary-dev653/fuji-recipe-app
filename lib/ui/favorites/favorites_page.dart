/// 「我的配方」收藏页。
///
/// ⚠️ 关键约束（源项目历史事故）：`resolveList` 返回的 `staleIds` **绝不能**
/// 用来自动清理 storage —— 判「失效」的唯一依据只是本地静态索引，
/// 而云收录配方（`cur-`）天然不在索引内，曾被这样静默永久删除。
/// 本页对 stale 条目只做**提示 + 用户手动移除**。
library;

import 'package:flutter/material.dart';

import '../../core/favorites.dart';
import '../../core/cloud_images.dart';
import '../../core/favorites_repository.dart';
import '../../core/recipe_repository.dart';
import '../detail/recipe_detail_page.dart';
import '../app_theme.dart';
import '../app_widgets.dart';
import '../sample_image.dart';
import '../recipe_photo_card.dart';

class FavoritesPage extends StatelessWidget {
  const FavoritesPage({
    super.key,
    required this.repository,
    required this.favorites,
    this.onBrowse,
    this.embedded = false,
  });

  final RecipeRepository repository;
  final FavoritesRepository favorites;

  /// 空状态时「去配方库看看」的回调。
  final VoidCallback? onBrowse;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);

    return AnimatedBuilder(
      animation: favorites,
      builder: (context, _) {
        return Scaffold(
          body: SafeArea(
            bottom: false,
            child: ContentArrival(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!embedded)
                    PageIntro(
                      eyebrow: 'YOUR RECIPES',
                      title: '我的配方',
                      subtitle: '把喜欢的色彩，留在自己的配方集里',
                      trailing: Text(
                        '${favorites.count} 条',
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  Expanded(
                    child: Builder(
                      builder: (context) {
                        if (!favorites.isLoaded) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }

                        final resolved = favorites.resolved();
                        final list = resolved.list;
                        final stale = resolved.staleIds;

                        if (list.isEmpty && stale.isEmpty) {
                          return _empty(context, t);
                        }

                        return ListView(
                          padding: EdgeInsets.fromLTRB(
                            20,
                            0,
                            20,
                            24 +
                                AppTheme.dockClearance +
                                MediaQuery.paddingOf(context).bottom,
                          ),
                          children: [
                            GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount:
                                        (MediaQuery.sizeOf(context).width / 190)
                                            .floor()
                                            .clamp(2, 4),
                                    crossAxisSpacing: 12,
                                    mainAxisSpacing: 14,
                                    childAspectRatio:
                                        MediaQuery.textScalerOf(context)
                                                .scale(14) >
                                            21
                                        ? .9
                                        : 1.18,
                                  ),
                              itemCount: list
                                  .where(
                                    (item) =>
                                        repository.findLiteById(
                                          '${item['id']}',
                                        ) !=
                                        null,
                                  )
                                  .length,
                              itemBuilder: (context, index) => _card(
                                context,
                                t,
                                list
                                    .where(
                                      (item) =>
                                          repository.findLiteById(
                                            '${item['id']}',
                                          ) !=
                                          null,
                                    )
                                    .elementAt(index),
                              ),
                            ),
                            for (final item in list.where(
                              (item) =>
                                  repository.findLiteById('${item['id']}') ==
                                  null,
                            ))
                              _card(context, t, item),
                            if (stale.isNotEmpty) _staleSection(t, stale),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _empty(BuildContext context, ThemeData t) => Center(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        24 + AppTheme.dockClearance + MediaQuery.paddingOf(context).bottom,
      ),
      child: PhotoWorkspace(
        icon: Icons.bookmark_outline_rounded,
        title: '还没有收藏的配方',
        description: '在配方详情页点「收藏」，就会出现在这里。\n收藏只存在本机，不会上传。',
        action: onBrowse == null
            ? null
            : FilledButton.icon(
                onPressed: onBrowse,
                icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                label: const Text('去配方库看看'),
              ),
      ),
    ),
  );

  Widget _card(BuildContext context, ThemeData t, JsonMap item) {
    final id = '${item['id']}';
    final recipe = item['recipe'] as JsonMap?;
    final card = toCardFields(recipe, id);
    // 静态索引里有该配方才允许跳详情；云收录/引擎配方只展示卡片
    final inIndex = repository.findLiteById(id) != null;
    final lite = repository.findLiteById(id);
    if (lite != null) {
      return RecipePhotoCard(
        recipe: lite,
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) =>
                RecipeDetailPage(repository: repository, recipeId: id),
          ),
        ),
        onRemove: () => favorites.removeMany([id]),
      );
    }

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
      child: Card(
        margin: const EdgeInsets.only(bottom: 12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: inIndex
              ? () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        RecipeDetailPage(repository: repository, recipeId: id),
                  ),
                )
              : null,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                _thumb(context, t, recipe),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        card.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        card.meta,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 11,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        inIndex ? '查看配方' : '已保存在本机',
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '取消收藏',
                  icon: const Icon(
                    Icons.bookmark_rounded,
                    size: 20,
                    color: AppColors.ink,
                  ),
                  onPressed: () => favorites.removeMany([id]),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _thumb(BuildContext context, ThemeData t, JsonMap? recipe) {
    final cover = '${recipe?['coverRel'] ?? ''}';
    final url = cloudImageUrl(cover);
    final size = MediaQuery.textScalerOf(context).scale(14) > 19 ? 64.0 : 82.0;
    final fallback = ColoredBox(
      color: AppColors.soft,
      child: Center(
        child: Icon(Icons.photo_outlined, size: 24, color: t.hintColor),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: size,
        height: size,
        child: url.isEmpty
            ? fallback
            : SampleImage(
                url: url,
                fit: BoxFit.cover,
                cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                    .round(),
              ),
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
