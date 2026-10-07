/// 配方详情页（库模式）。
///
/// 展示中文参数名与中文化后的参数值（走 `library_view.dart`，与小程序一致），
/// 并提供「导入到机身预设槽」入口。
///
/// ⚠️ 图片区域目前是占位块：源数据的图片在微信云存储里，APP 拿不到
/// （见 docs/环境搭建记录.md §6）。占位块宽高比取自 `image-sizes.json`。
library;

import 'package:flutter/material.dart';

import '../../core/cloud_images.dart';
import '../../core/library_view.dart';
import '../../core/models.dart';
import '../../core/recipe_repository.dart';
import '../app_scope.dart';
import '../typec/import_page.dart';

class RecipeDetailPage extends StatefulWidget {
  const RecipeDetailPage({
    super.key,
    required this.repository,
    required this.recipeId,
  });

  final RecipeRepository repository;
  final String recipeId;

  @override
  State<RecipeDetailPage> createState() => _RecipeDetailPageState();
}

class _RecipeDetailPageState extends State<RecipeDetailPage> {
  Recipe? _recipe;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.repository.findFullById(widget.recipeId);
      if (!mounted) return;
      setState(() {
        _recipe = r;
        _loading = false;
        _error = r == null ? '未找到该配方（id=${widget.recipeId}）' : null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final r = _recipe;
    if (r == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('配方详情')),
        body: Center(child: Text(_error ?? '未找到')),
      );
    }

    final view = toLibraryView(
      id: r.id,
      title: r.title,
      titleZh: r.titleZh,
      category: r.category,
      date: r.date,
      url: r.url,
      models: r.models,
      tags: r.tags,
      images: r.images,
      rawParams: r.params,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('配方详情'),
        actions: [_favoriteAction(context, r)],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            view.titleZh,
            style: t.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              Chip(
                visualDensity: VisualDensity.compact,
                label: Text(
                  view.category,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              Chip(
                visualDensity: VisualDensity.compact,
                label: Text(
                  r.isModelUnspecified ? '未标注机型' : view.models,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // ── 效果图 ──
          // 这是配方页最该先看到的东西：**这条配方拍出来是什么样**。
          // 图片在微信云存储（匿名 HTTPS 可直取，见 cloud_images.dart），
          // 与小程序一样是「先看效果、再看参数」。
          if (r.images.isNotEmpty) ...[
            _ImageGallery(images: r.images),
            const SizedBox(height: 16),
          ],

          // ── 参数（中文名 + 中文化后的值）──
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (final p in view.paramList)
                    ListTile(
                      dense: true,
                      title: Text(p.label),
                      trailing: Text(
                        p.value.isEmpty ? '—' : p.value,
                        style: t.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          if (view.tags.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: view.tags
                  .map(
                    (tag) => Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(tag, style: const TextStyle(fontSize: 11)),
                    ),
                  )
                  .toList(),
            ),
          ],

          const SizedBox(height: 16),
          // ── 来源标注（版权要求）──
          if (view.url.isNotEmpty)
            Text(
              '来源：Fuji X Weekly · ${view.date}',
              style: t.textTheme.bodySmall?.copyWith(color: t.hintColor),
            ),

          const SizedBox(height: 20),

          // ── Type-C 导入入口 ──
          FilledButton.icon(
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => ImportPage(recipe: r))),
            icon: const Icon(Icons.usb),
            label: const Text('导入到机身预设槽'),
          ),
          const SizedBox(height: 6),
          Text(
            '需用双 C 口线连接相机（CONNECTION MODE = USB RAW CONV./BACKUP RESTORE）。'
            '写入前会自动备份目标槽，可随时回滚。',
            style: t.textTheme.bodySmall?.copyWith(color: t.hintColor),
          ),
        ],
      ),
    );
  }

  /// 收藏按钮。
  ///
  /// 收藏必须带**最小渲染快照**（[FavoritesRepository.snapshotOf]）——
  /// 云收录配方不在本机索引里，只存 id 的引用式收藏在读取端判不出实体，
  /// 源项目曾因此把它们当失效条目静默删除。
  Widget _favoriteAction(BuildContext context, Recipe r) {
    final scope = AppScope.maybeOf(context);
    if (scope == null) return const SizedBox.shrink();
    final fav = scope.favorites;

    return AnimatedBuilder(
      animation: fav,
      builder: (context, _) {
        final on = fav.isFavorite(r.id);
        return IconButton(
          tooltip: on ? '取消收藏' : '收藏',
          icon: Icon(on ? Icons.bookmark : Icons.bookmark_border),
          onPressed: () async {
            final lite = scope.repository.findLiteById(r.id);
            final messenger = ScaffoldMessenger.of(context);
            if (lite == null) {
              messenger.showSnackBar(
                const SnackBar(content: Text('该配方不在本机索引内，暂不能收藏')),
              );
              return;
            }
            final added = await fav.toggle(lite);
            messenger.showSnackBar(
              SnackBar(content: Text(added ? '已加入「我的配方」' : '已从「我的配方」移除')),
            );
          },
        );
      },
    );
  }
}

/// 效果图画廊：横向滚动，点开可全屏放大。
///
/// 用**真实宽高比**占位（尺寸表），图未到时不会跳版 —— 与列表封面同一策略。
class _ImageGallery extends StatelessWidget {
  const _ImageGallery({required this.images});

  final List<String> images;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.photo_camera_outlined, size: 18, color: t.hintColor),
            const SizedBox(width: 6),
            Text('拍摄效果', style: t.textTheme.titleSmall),
            const SizedBox(width: 6),
            Text(
              '共 ${images.length} 张',
              style: t.textTheme.bodySmall?.copyWith(color: t.hintColor),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 240,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: images.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (ctx, i) => _GalleryTile(
              url: cloudImageUrl(images[i]),
              allUrls: [for (final r in images) cloudImageUrl(r)],
              index: i,
            ),
          ),
        ),
      ],
    );
  }
}

class _GalleryTile extends StatelessWidget {
  const _GalleryTile({
    required this.url,
    required this.allUrls,
    required this.index,
  });

  final String url;

  /// 全部图片地址 —— 点开全屏时用于左右切换。
  final List<String> allUrls;
  final int index;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    Widget fallback() => Container(
      width: 180,
      color: t.colorScheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(Icons.image_outlined, color: t.hintColor),
    );

    return GestureDetector(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _ImageViewerPage(
            images: [
              for (final r
                  in context
                      .findAncestorWidgetOfExactType<_ImageGallery>()!
                      .images)
                cloudImageUrl(r),
            ],
            initialIndex: index,
          ),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: url.isEmpty
            ? fallback()
            : Image.network(
                url,
                width: 180,
                height: 240,
                fit: BoxFit.cover,
                cacheWidth: (180 * MediaQuery.devicePixelRatioOf(context))
                    .round(),
                loadingBuilder: (c, child, p) => p == null ? child : fallback(),
                errorBuilder: (c, _, _) => fallback(),
              ),
      ),
    );
  }
}

/// 全屏看图（左右滑动切换、双指缩放）。
class _ImageViewerPage extends StatefulWidget {
  const _ImageViewerPage({required this.images, required this.initialIndex});

  final List<String> images;
  final int initialIndex;

  @override
  State<_ImageViewerPage> createState() => _ImageViewerPageState();
}

class _ImageViewerPageState extends State<_ImageViewerPage> {
  late final PageController _controller = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${_index + 1} / ${widget.images.length}'),
      ),
      body: PageView.builder(
        controller: _controller,
        itemCount: widget.images.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (ctx, i) => InteractiveViewer(
          maxScale: 5,
          child: Center(
            child: Image.network(
              widget.images[i],
              fit: BoxFit.contain,
              errorBuilder: (c, _, _) => const Icon(
                Icons.broken_image_outlined,
                color: Colors.white54,
                size: 48,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
