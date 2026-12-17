/// 「我的配方」收藏页。
///
/// ⚠️ 关键约束（源项目历史事故）：`resolveList` 返回的 `staleIds` **绝不能**
/// 用来自动清理 storage —— 判「失效」的唯一依据只是本地静态索引，
/// 而云收录配方（`cur-`）天然不在索引内，曾被这样静默永久删除。
/// 本页对 stale 条目只做**提示 + 用户手动移除**。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/favorites.dart';
import '../../core/cloud_images.dart';
import '../../core/favorites_repository.dart';
import '../../core/recipe_repository.dart';
import '../detail/recipe_detail_page.dart';
import '../app_motion.dart';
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
    final p = AppColors.of(context);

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
                      trailing: AnimatedCountText(
                        '${favorites.count} 条',
                        alignment: Alignment.centerRight,
                        style: TextStyle(color: p.muted, fontSize: 12),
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

                        return SmoothStateSwitcher(
                          child: list.isEmpty && stale.isEmpty
                              ? KeyedSubtree(
                                  key: const ValueKey('favorites-empty'),
                                  child: _empty(context, t),
                                )
                              : ListView(
                                  key: const ValueKey('favorites-list'),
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
                                      physics:
                                          const NeverScrollableScrollPhysics(),
                                      gridDelegate:
                                          SliverGridDelegateWithFixedCrossAxisCount(
                                            crossAxisCount:
                                                (MediaQuery.sizeOf(
                                                          context,
                                                        ).width /
                                                        190)
                                                    .floor()
                                                    .clamp(2, 4),
                                            crossAxisSpacing: 12,
                                            mainAxisSpacing: 14,
                                            childAspectRatio:
                                                MediaQuery.textScalerOf(
                                                          context,
                                                        ).scale(14) >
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
                                          repository.findLiteById(
                                            '${item['id']}',
                                          ) ==
                                          null,
                                    ))
                                      _card(context, t, item),
                                    if (stale.isNotEmpty)
                                      _staleSection(context, t, stale),
                                  ],
                                ),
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
        description: '在喜欢的配方上点「收藏」，就会出现在这里。',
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
    final rawEntry = favorites.entries
        .where((e) => e['id'] == id)
        .firstOrNull;
    if (lite != null) {
      return RecipePhotoCard(
        recipe: lite,
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) =>
                RecipeDetailPage(repository: repository, recipeId: id),
          ),
        ),
        onRemove: () async {
          HapticFeedback.lightImpact();
          final messenger = ScaffoldMessenger.of(context);
          try {
            await favorites.removeMany([id]);
            messenger
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text('已取消收藏「${lite.titleZh}」'),
                  duration: const Duration(seconds: 3),
                  action: SnackBarAction(
                    label: '撤销',
                    onPressed: () {
                      if (rawEntry != null) {
                        favorites.restoreEntry(rawEntry);
                      } else {
                        favorites.toggle(lite);
                      }
                    },
                  ),
                ),
              );
          } catch (_) {
            messenger
              ..hideCurrentSnackBar()
              ..showSnackBar(const SnackBar(content: Text('取消收藏失败，请重试')));
          }
        },
      );
    }

    final p = AppColors.of(context);
    Future<bool> removeCloudEntry() async {
      HapticFeedback.lightImpact();
      final messenger = ScaffoldMessenger.of(context);
      try {
        await favorites.removeMany([id]);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('已取消收藏「${card.title}」'),
              duration: const Duration(seconds: 3),
              action: rawEntry == null
                  ? null
                  : SnackBarAction(
                      label: '撤销',
                      onPressed: () => favorites.restoreEntry(rawEntry),
                    ),
            ),
          );
        return true;
      } catch (_) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('取消收藏失败，请重试')));
        return false;
      }
    }

    return Dismissible(
      key: ValueKey(id),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => removeCloudEntry(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: t.colorScheme.errorContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Icon(
          Icons.delete_outline,
          color: t.colorScheme.onErrorContainer,
        ),
      ),
      child: TactilePress(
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
                          style: TextStyle(
                            color: p.ink,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          card.meta,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: p.muted,
                            fontSize: 11,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          inIndex ? '查看配方' : '已收藏',
                          style: TextStyle(
                            color: p.muted,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '取消收藏',
                    icon: Icon(
                      Icons.bookmark_rounded,
                      size: 20,
                      color: p.ink,
                    ),
                    onPressed: removeCloudEntry,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _thumb(BuildContext context, ThemeData t, JsonMap? recipe) {
    final p = AppColors.of(context);
    final cover = '${recipe?['coverRel'] ?? ''}';
    final url = cloudImageUrl(cover);
    final size = MediaQuery.textScalerOf(context).scale(14) > 19 ? 64.0 : 82.0;
    final fallback = ColoredBox(
      color: p.soft,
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

  /// stale 条目：**只提示，不自动删除**；用户手动移除前二次确认，避免误删无法找回的云端收藏。
  Widget _staleSection(
    BuildContext context,
    ThemeData t,
    List<String> stale,
  ) => Padding(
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
          '这些收藏暂时无法读取详情，我们已为你保留记录，不会自动删除。确认不再需要时可手动移除。',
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
                onDeleted: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: const Text('移除这条收藏记录？'),
                      content: Text('移除「$id」后将无法自动恢复。'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(c, false),
                          child: const Text('保留'),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: Theme.of(c).colorScheme.error,
                          ),
                          onPressed: () => Navigator.pop(c, true),
                          child: const Text('移除'),
                        ),
                      ],
                    ),
                  );
                  if (ok == true) {
                    HapticFeedback.lightImpact();
                    await favorites.removeMany([id]);
                  }
                },
                deleteIcon: const Icon(Icons.close, size: 14),
              ),
          ],
        ),
      ],
    ),
  );
}
