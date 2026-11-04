library;

import 'package:flutter/material.dart';

import '../../core/community/community_controller.dart';
import '../../core/favorites_repository.dart';
import '../../core/recipe_repository.dart';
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
    animation: widget.community,
    builder: (context, _) => Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageIntro(
              eyebrow: 'YOUR RECIPES',
              title: '我的配方',
              subtitle: '收藏喜欢的色彩，也分享自己的拍摄配方',
              trailing: IconButton.filled(
                tooltip: '发布我的配方',
                onPressed: _loading ? null : () => _open(),
                style: IconButton.styleFrom(
                  fixedSize: const Size(52, 52),
                  shape: const CircleBorder(),
                  backgroundColor: AppColors.accent,
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.add, size: 24),
              ),
            ),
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
                  for (final (index, label) in ['收藏', '已发布', '草稿'].indexed)
                    Padding(
                      padding: const EdgeInsets.only(right: 24),
                      child: InkWell(
                        onTap: () {
                          setState(() => _section = index);
                          if (index == 2) _load();
                        },
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 48),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                color: _section == index
                                    ? AppColors.ink
                                    : Colors.transparent,
                                width: 2,
                              ),
                            ),
                          ),
                          child: Text(
                            label,
                            style: TextStyle(
                              color: _section == index
                                  ? AppColors.ink
                                  : AppColors.muted,
                              fontWeight: _section == index
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(_error!),
                    TextButton(
                      onPressed: () => _load(),
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: _section == 0
                  ? FavoritesPage(
                      repository: widget.repository,
                      favorites: widget.favorites,
                      onBrowse: widget.onBrowse,
                      embedded: true,
                    )
                  : _section == 1
                  ? const Center(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          '还没有发布的配方\n发布成功后，作品会加入精选配方，也会显示在这里。',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    )
                  : _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _drafts(),
            ),
          ],
        ),
      ),
    ),
  );
  Widget _drafts() {
    final list = widget.community.drafts;
    if (list.isEmpty) {
      return Center(
        child: PhotoWorkspace(
          icon: Icons.edit_note,
          title: '把灵感写成配方',
          description: '草稿保存在本机，随时可以继续填写。',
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
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 8,
              ),
              title: Text(d.title.trim().isEmpty ? '未命名配方' : d.title),
              subtitle: Text(
                '${d.recipe.cameraModel.isEmpty ? '机型待确认' : d.recipe.cameraModel} · ${d.photos.length} 张照片 · 本机草稿',
              ),
              onTap: () => _open(RecipeDraft.fromJson(d.toJson())),
              trailing: IconButton(
                tooltip: '删除草稿',
                onPressed: () => _remove(d),
                icon: const Icon(Icons.delete_outline),
              ),
            ),
          ),
      ],
    );
  }
}
