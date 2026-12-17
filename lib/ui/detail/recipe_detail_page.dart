/// 配方详情页（库模式）。
///
/// 展示中文参数名与中文化后的参数值（走 `library_view.dart`，与小程序一致），
/// 并提供「导入到机身预设槽」入口。
///
/// 样片通过现有 HTTPS 图片地址加载；横向浏览后可点开全屏查看。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/community/community_controller.dart';
import '../../core/community/recipe_definition.dart';
import '../community/recipe_editor_page.dart';
import '../../core/cloud_images.dart';
import '../../core/library_view.dart';
import '../../core/models.dart';
import '../../core/recipe_repository.dart';
import '../app_motion.dart';
import '../app_scope.dart';
import '../app_theme.dart';
import '../app_widgets.dart';
import '../sample_image.dart';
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
  bool _copiedAll = false;
  Timer? _copiedTimer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await widget.repository.findFullById(widget.recipeId);
      if (!mounted) return;
      setState(() {
        _recipe = r;
        _loading = false;
        _error = r == null ? '未能找到这条配方' : null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '配方加载失败，请重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final r = _recipe;
    if (r == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('配方详情')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 44,
                  color: p.muted,
                ),
                const SizedBox(height: 12),
                Text(
                  _error ?? '未能找到这条配方',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.ink, fontSize: 15),
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 12,
                  children: [
                    FilledButton.icon(
                      onPressed: () {
                        setState(() {
                          _loading = true;
                          _error = null;
                        });
                        _load();
                      },
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('重新加载'),
                    ),
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: const Text('返回'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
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
        actions: [
          if (AppScope.maybeOf(context)?.community != null)
            IconButton(
              tooltip: '以此创建我的配方',
              icon: const Icon(Icons.add_circle_outline),
              onPressed: () => _copyRecipe(r),
            ),
          _favoriteAction(context, r),
          const SizedBox(width: 8),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: FilledButton.icon(
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => ImportPage(recipe: r))),
            icon: const Icon(Icons.usb_rounded, size: 20),
            label: const Text('导入到机身预设槽'),
          ),
        ),
      ),
      body: ContentArrival(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
          children: [
            Text(view.titleZh, style: AppTheme.pageTitleOf(context)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                Chip(label: Text(view.category)),
                Chip(label: Text(r.modelLabel)),
              ],
            ),
            const SizedBox(height: 24),
            if (r.images.isNotEmpty) ...[
              _ImageGallery(images: r.images),
              const SizedBox(height: 28),
            ],
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Expanded(
                  child: SectionHeading('配方参数', caption: '按相机菜单设置 · 点单行可复制'),
                ),
                TactilePress(
                  scale: AppMotion.compactPressScale,
                  child: TextButton.icon(
                    onPressed: () => _copyParams(view),
                    icon: AnimatedIconSwap(
                      child: Icon(
                        _copiedAll ? Icons.check_rounded : Icons.copy_rounded,
                        key: ValueKey(_copiedAll),
                        size: 16,
                        color: _copiedAll ? p.accent : p.ink,
                      ),
                    ),
                    label: AnimatedCountText(
                      _copiedAll ? '已复制' : '复制参数',
                      style: TextStyle(
                        color: _copiedAll ? p.accent : p.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      foregroundColor: _copiedAll ? p.accent : p.ink,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
              ],
            ),
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (var i = 0; i < view.paramList.length; i++) ...[
                    InkWell(
                      onTap: view.paramList[i].value.isEmpty
                          ? null
                          : () => _copySingleParam(
                              view.paramList[i].label,
                              view.paramList[i].value,
                            ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 16,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 4,
                              child: Text(
                                view.paramList[i].label,
                                style: TextStyle(
                                  color: p.muted,
                                  fontSize: 13,
                                  height: 1.5,
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              flex: 6,
                              child: Text(
                                view.paramList[i].value.isEmpty
                                    ? '—'
                                    : view.paramList[i].value,
                                textAlign: TextAlign.right,
                                style: TextStyle(
                                  color: p.ink,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  height: 1.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (i < view.paramList.length - 1)
                      const Divider(height: 1, indent: 20, endIndent: 20),
                  ],
                ],
              ),
            ),
            if (view.tags.isNotEmpty) ...[
              const SizedBox(height: 24),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [for (final tag in view.tags) Chip(label: Text(tag))],
              ),
            ],
            const SizedBox(height: 16),
            if (view.url.isNotEmpty)
              Text(
                '来源：Fuji X Weekly · ${view.date}',
                style: TextStyle(
                  color: p.muted,
                  fontSize: 11,
                  height: 1.6,
                ),
              ),
            const InfoNote(
              '用双 C 口线连接相机后即可导入。写入前自动备份目标槽，支持回滚。',
              icon: Icons.usb_rounded,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _copySingleParam(String label, String value) async {
    if (value.isEmpty) return;
    HapticFeedback.selectionClick();
    await Clipboard.setData(ClipboardData(text: '$label：$value'));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已复制「$label：$value」'),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  Future<void> _copyParams(LibraryView view) async {
    HapticFeedback.selectionClick();
    final lines = <String>[
      view.titleZh,
      if (view.models.isNotEmpty) '适用机型：${view.models}',
      '---',
      for (final p in view.paramList)
        '${p.label}：${p.value.isEmpty ? '—' : p.value}',
    ];
    await Clipboard.setData(ClipboardData(text: lines.join('\n')));
    if (!mounted) return;
    _copiedTimer?.cancel();
    setState(() => _copiedAll = true);
    _copiedTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) setState(() => _copiedAll = false);
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('已复制配方参数，可直接对照相机设置'),
          duration: Duration(seconds: 2),
        ),
      );
  }

  Future<void> _copyRecipe(Recipe r) async {
    final c = AppScope.maybeOf(context)?.community;
    if (c == null) return;
    try {
      await c.load();
      final model =
          r.models.length == 1 && CameraProfile.byId(r.models.single) != null
          ? r.models.single
          : '';
      final d = RecipeDraft(
        id: communityId(),
        title: '${r.titleZh} · 我的调整',
        sourceId: r.url.isEmpty ? r.id : r.url,
        recipe: RecipeDefinition.fromLegacy(r.params, cameraModel: model),
      );
      await c.save(d);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RecipeEditorPage(controller: c, draft: d),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('创建草稿失败，请重试；已有内容已保留')));
      }
    }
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
          icon: AnimatedIconSwap(
            child: Icon(
              on ? Icons.bookmark_rounded : Icons.bookmark_outline_rounded,
              key: ValueKey(on),
              color: on ? AppColors.of(context).accent : null,
            ),
          ),
          onPressed: () async {
            final lite = scope.repository.findLiteById(r.id);
            final messenger = ScaffoldMessenger.of(context);
            if (lite == null) {
              messenger
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  const SnackBar(content: Text('该配方不在本机索引内，暂不能收藏')),
                );
              return;
            }
            HapticFeedback.selectionClick();
            final rawEntry = fav.entries
                .where((e) => e['id'] == r.id)
                .firstOrNull;
            try {
              final added = await fav.toggle(lite);
              messenger
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text(added ? '已加入「我的配方」' : '已从「我的配方」移除'),
                    duration: const Duration(seconds: 3),
                    action: added
                        ? null
                        : SnackBarAction(
                            label: '撤销',
                            onPressed: () {
                              if (rawEntry != null) {
                                fav.restoreEntry(rawEntry);
                              } else {
                                fav.toggle(lite);
                              }
                            },
                          ),
                  ),
                );
            } catch (_) {
              messenger
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  const SnackBar(content: Text('收藏状态保存失败，请稍后重试')),
                );
            }
          },
        );
      },
    );
  }
}

/// 效果图画廊：横向滚动，点开可全屏放大。
///
/// 固定画廊高度避免加载跳动；完整照片在全屏查看器中按原比例显示。
class _ImageGallery extends StatelessWidget {
  const _ImageGallery({required this.images});

  final List<String> images;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final tileWidth = images.length == 1
            ? constraints.maxWidth
            : constraints.maxWidth * .86;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeading('拍摄效果', caption: '${images.length} 张样片 · 点击放大'),
            SizedBox(
              height: 320,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: images.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (ctx, i) => SizedBox(
                  width: tileWidth,
                  child: _GalleryTile(
                    url: cloudImageUrl(images[i]),
                    allUrls: [for (final r in images) cloudImageUrl(r)],
                    index: i,
                  ),
                ),
              ),
            ),
          ],
        );
      },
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
    Widget fallback({bool loading = true}) => Container(
      width: double.infinity,
      color: t.colorScheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.image_outlined, color: t.hintColor),
          const SizedBox(height: 6),
          Text(loading ? '样片载入中' : '样片暂不可用', style: t.textTheme.bodySmall),
        ],
      ),
    );

    return Semantics(
      button: true,
      label: '查看第 ${index + 1} 张样片',
      child: TactilePress(
        child: GestureDetector(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  _ImageViewerPage(images: allUrls, initialIndex: index),
            ),
          ),
          child: Hero(
            tag: 'detail-sample-$index-$url',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: url.isEmpty
                  ? fallback(loading: false)
                  : SampleImage(
                      url: url,
                      width: double.infinity,
                      height: 320,
                      fit: BoxFit.cover,
                      cacheWidth: (360 * MediaQuery.devicePixelRatioOf(context))
                          .round(),
                      placeholderBuilder: (_) => fallback(),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 全屏看图（左右滑动切换、双指缩放、双击原地放大/还原）。
class _ImageViewerPage extends StatefulWidget {
  const _ImageViewerPage({required this.images, required this.initialIndex});

  final List<String> images;
  final int initialIndex;

  @override
  State<_ImageViewerPage> createState() => _ImageViewerPageState();
}

class _ImageViewerPageState extends State<_ImageViewerPage>
    with SingleTickerProviderStateMixin {
  late final PageController _controller = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;
  final TransformationController _transformController =
      TransformationController();
  late final AnimationController _zoomController = AnimationController(
    vsync: this,
    duration: AppMotion.normal,
  );
  Animation<Matrix4>? _zoomAnim;
  Offset _doubleTapPosition = Offset.zero;

  @override
  void initState() {
    super.initState();
    _zoomController.addListener(() {
      final anim = _zoomAnim;
      if (anim != null) {
        _transformController.value = anim.value;
      }
    });
  }

  @override
  void dispose() {
    _zoomController.dispose();
    _transformController.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _handleDoubleTap() {
    HapticFeedback.selectionClick();
    final currentScale = _transformController.value.getMaxScaleOnAxis();
    final Matrix4 target;
    if (currentScale > 1.2) {
      target = Matrix4.identity();
    } else {
      const scale = 2.4;
      final x = -_doubleTapPosition.dx * (scale - 1);
      final y = -_doubleTapPosition.dy * (scale - 1);
      target = Matrix4.identity()
        ..translateByDouble(x, y, 0, 1)
        ..scaleByDouble(scale, scale, 1, 1);
    }
    if (AppMotion.reduceMotion(context)) {
      _transformController.value = target;
      return;
    }
    _zoomAnim = Matrix4Tween(
      begin: _transformController.value,
      end: target,
    ).animate(
      CurvedAnimation(parent: _zoomController, curve: AppMotion.easeOut),
    );
    _zoomController.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        titleTextStyle: const TextStyle(color: Colors.white, fontSize: 16),
        title: AnimatedCountText(
          '${_index + 1} / ${widget.images.length}',
          style: const TextStyle(color: Colors.white, fontSize: 16),
        ),
      ),
      body: PageView.builder(
        controller: _controller,
        itemCount: widget.images.length,
        onPageChanged: (i) {
          _transformController.value = Matrix4.identity();
          setState(() => _index = i);
        },
        itemBuilder: (ctx, i) => GestureDetector(
          onDoubleTapDown: (d) => _doubleTapPosition = d.localPosition,
          onDoubleTap: _handleDoubleTap,
          child: InteractiveViewer(
            transformationController: i == _index ? _transformController : null,
            maxScale: 5,
            child: Center(
              child: Hero(
                tag: 'detail-sample-$i-${widget.images[i]}',
                child: SampleImage(
                  url: widget.images[i],
                  fit: BoxFit.contain,
                  placeholderBuilder: (_) => const Text(
                    '样片载入中',
                    style: TextStyle(color: Colors.white70),
                  ),
                  errorBuilder: (_, _, retry) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.broken_image_outlined,
                        color: Colors.white54,
                        size: 48,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        '样片暂不可用',
                        style: TextStyle(color: Colors.white70),
                      ),
                      TextButton(
                        onPressed: retry,
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                        ),
                        child: const Text('重试图片'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
