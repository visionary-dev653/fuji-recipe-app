library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/community/community_controller.dart';
import '../../core/favorites_repository.dart';
import '../../core/recipe_repository.dart';
import '../app_motion.dart';
import '../app_theme.dart';
import '../app_widgets.dart';
import '../favorites/favorites_page.dart';
import 'recipe_editor_page.dart';
import 'wechat_login_sheet.dart';

class MyRecipesPage extends StatefulWidget {
  const MyRecipesPage({
    super.key,
    required this.repository,
    required this.favorites,
    required this.community,
    this.onBrowse,
  });
  final RecipeRepository repository;
  final FavoritesRepository favorites;
  final CommunityController community;
  final VoidCallback? onBrowse;
  @override
  State<MyRecipesPage> createState() => _MyRecipesPageState();
}

class _MyRecipesPageState extends State<MyRecipesPage> {
  @override
  void initState() {
    super.initState();
    widget.community.auth.restore();
    // 静默预读草稿数量，让分栏徽标一目了然，失败时不打断当前浏览。
    if (!widget.community.loaded) {
      widget.community.load().catchError((_) {});
    }
  }

  int _section = 0;
  String? _error;
  bool _loading = false;
  Future<bool> _load() async {
    if (widget.community.loaded) return true;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await widget.community.load();
      return true;
    } catch (_) {
      if (mounted) setState(() => _error = '草稿读取失败，原数据已保留。请重试。');
      return false;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open([RecipeDraft? draft]) async {
    if (!await _load() || !mounted) return;
    final d = draft ?? widget.community.createDraft();
    try {
      await widget.community.save(d);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              RecipeEditorPage(controller: widget.community, draft: d),
        ),
      );
    } catch (_) {
      if (mounted) setState(() => _error = '草稿保存失败，请重试。');
    }
  }

  Future<void> _remove(RecipeDraft d) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('删除这份草稿？'),
        content: const Text('此操作会删除本机草稿。'),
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
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.community.delete(d.id);
    } catch (_) {
      if (mounted) setState(() => _error = '删除失败，草稿已保留');
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([
      widget.community,
      widget.community.auth,
      widget.favorites,
    ]),
    builder: (context, _) {
      // 社区服务尚未配置且未登录时，不展示不可用的微信登录按钮与空发布栏。
      final showPublishUi =
          widget.community.auth.configured ||
          widget.community.auth.session != null;
      final tabs = showPublishUi
          ? <(int id, String label, int count)>[
              (0, '收藏', widget.favorites.count),
              (1, '已发布', widget.community.published.length),
              (2, '草稿', widget.community.drafts.length),
            ]
          : <(int id, String label, int count)>[
              (0, '收藏', widget.favorites.count),
              (2, '草稿', widget.community.drafts.length),
            ];
      final activeSection = (!showPublishUi && _section == 1) ? 0 : _section;
      final p = AppColors.of(context);
      return Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageIntro(
                eyebrow: 'YOUR RECIPES',
                title: '我的配方',
                subtitle: showPublishUi
                    ? '收藏喜欢的色彩，也分享自己的拍摄配方'
                    : '收藏喜欢的色彩，记下自己的配方草稿',
                trailing: TactilePress(
                  scale: AppMotion.compactPressScale,
                  enabled: !_loading,
                  child: IconButton.filled(
                    tooltip: '发布我的配方',
                    onPressed: _loading ? null : () => _open(),
                    style: IconButton.styleFrom(
                      fixedSize: const Size(52, 52),
                      shape: const CircleBorder(),
                      backgroundColor: p.accent,
                      foregroundColor: p.onAccent,
                    ),
                    icon: const Icon(Icons.add, size: 24),
                  ),
                ),
              ),
              if (showPublishUi)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: WechatAccountButton(auth: widget.community.auth),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: Row(
                  children: [
                    for (final (sectionId, label, count) in tabs)
                      Padding(
                        padding: const EdgeInsets.only(right: 24),
                        child: TactilePress(
                          scale: AppMotion.compactPressScale,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _section = sectionId);
                              if (sectionId == 2) _load();
                            },
                            child: AnimatedContainer(
                              duration: AppMotion.duration(
                                context,
                                AppMotion.quick,
                              ),
                              curve: AppMotion.easeOut,
                              constraints: const BoxConstraints(minHeight: 48),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(
                                    color: activeSection == sectionId
                                        ? p.ink
                                        : Colors.transparent,
                                    width: 2,
                                  ),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AnimatedDefaultTextStyle(
                                    duration: AppMotion.duration(
                                      context,
                                      AppMotion.quick,
                                    ),
                                    curve: AppMotion.easeOut,
                                    style: TextStyle(
                                      fontSize: 15,
                                      color: activeSection == sectionId
                                          ? p.ink
                                          : p.muted,
                                      fontWeight: activeSection == sectionId
                                          ? FontWeight.w700
                                          : FontWeight.w400,
                                    ),
                                    child: Text(label),
                                  ),
                                  if (count > 0) ...[
                                    const SizedBox(width: 5),
                                    AnimatedCountText(
                                      '$count',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: activeSection == sectionId
                                            ? p.ink
                                            : p.muted,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              AnimatedReveal(
                visible: _error != null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(_error ?? ''),
                      TextButton(
                        onPressed: () => _load(),
                        child: const Text('重试'),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: SmoothStateSwitcher(
                  child: activeSection == 0
                      ? KeyedSubtree(
                          key: const ValueKey('my-recipes-favorites'),
                          child: FavoritesPage(
                            repository: widget.repository,
                            favorites: widget.favorites,
                            onBrowse: widget.onBrowse,
                            embedded: true,
                          ),
                        )
                      : activeSection == 1
                      ? const Center(
                          key: ValueKey('my-recipes-published'),
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              '还没有发布的配方\n发布成功后，作品会加入精选配方，也会显示在这里。',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                      : _loading
                      ? const Center(
                          key: ValueKey('my-recipes-loading'),
                          child: CircularProgressIndicator(),
                        )
                      : KeyedSubtree(
                          key: const ValueKey('my-recipes-drafts'),
                          child: _drafts(),
                        ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
  Widget _drafts() {
    final list = widget.community.drafts;
    if (list.isEmpty) {
      return Center(
        child: PhotoWorkspace(
          icon: Icons.edit_note,
          title: '把灵感写成配方',
          description: '随时记录并继续编辑你的专属配方。',
          action: FilledButton.icon(
            onPressed: () => _open(),
            icon: const Icon(Icons.add),
            label: const Text('写第一份配方'),
          ),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        20,
        0,
        20,
        24 + AppTheme.dockClearance,
      ),
      children: [
        for (final d in list)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TactilePress(
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  title: Text(d.title.trim().isEmpty ? '未命名配方' : d.title),
                  subtitle: Text(
                    '${d.recipe.cameraModel.isEmpty ? '未选机型' : d.recipe.cameraModel} · '
                    '${d.photos.isEmpty ? '尚未添加照片' : '${d.photos.length} 张照片'}',
                  ),
                  onTap: () => _open(RecipeDraft.fromJson(d.toJson())),
                  trailing: IconButton(
                    tooltip: '删除草稿',
                    onPressed: () => _remove(d),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
