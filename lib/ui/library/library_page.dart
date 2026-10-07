/// 配方库列表页（tab 首页原型）。
///
/// 对应小程序 `pages/library/`。本页是迁移骨架的验证载体：
/// 用真实 358 条数据跑通「加载资产 → 搜索 → 分类筛选 → 列表渲染」全链路。
///
/// ⚠️ 封面目前是**占位块**，不是真实图片。原因见迁移文档 §9.1 / 决策项 4：
/// 源数据的图片只有相对路径，小程序侧通过 `toFileID()` 拼成微信 `cloud://` 文件 ID，
/// APP 无法访问微信云存储。图片托管方案尚未决策，所以这里用
/// `image-sizes.json` 里的**真实宽高比**渲染占位块 —— 尺寸对了，
/// 将来换成真图时排版不会跳。
library;

import 'package:flutter/material.dart';

import '../../core/cloud_images.dart';
import '../../core/models.dart';
import '../../core/recipe_repository.dart';
import '../detail/recipe_detail_page.dart';
import '../typec/usb_probe_page.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key, required this.repository});

  final RecipeRepository repository;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  final TextEditingController _searchController = TextEditingController();

  String _keyword = '';
  String? _category;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<RecipeLite> get _results =>
      widget.repository.query(keyword: _keyword, category: _category);

  @override
  Widget build(BuildContext context) {
    final repo = widget.repository;
    final results = _results;

    return Scaffold(
      appBar: AppBar(
        title: const Text('配方库'),
        actions: [
          // USB 通路诊断入口（Type-C 直连富士相机的可行性验证）
          IconButton(
            icon: const Icon(Icons.usb),
            tooltip: 'USB 通路诊断',
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const UsbProbePage())),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Text(
                '${results.length} / ${repo.recipes.length}',
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          _SearchField(
            controller: _searchController,
            onChanged: (value) => setState(() => _keyword = value),
          ),
          _CategoryBar(
            categories: repo.categories,
            selected: _category,
            onSelected: (value) => setState(() => _category = value),
          ),
          _DataNotice(repository: repo),
          const Divider(height: 1),
          Expanded(
            child: results.isEmpty
                ? const _EmptyState()
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: results.length,
                    itemBuilder: (context, index) => _RecipeTile(
                      recipe: results[index],
                      size: repo.coverSize(results[index]),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => RecipeDetailPage(
                            repository: repo,
                            recipeId: results[index].id,
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: '搜索配方 / 机型 / 标签',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.clear),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
          filled: true,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          contentPadding: const EdgeInsets.symmetric(vertical: 4),
        ),
      ),
    );
  }
}

class _CategoryBar extends StatelessWidget {
  const _CategoryBar({
    required this.categories,
    required this.selected,
    required this.onSelected,
  });

  final List<String> categories;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: categories.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          if (index == 0) {
            return FilterChip(
              label: const Text('全部'),
              selected: selected == null,
              onSelected: (_) => onSelected(null),
            );
          }
          final category = categories[index - 1];
          return FilterChip(
            label: Text(category.replaceAll(' Recipes', '')),
            selected: selected == category,
            onSelected: (isSelected) =>
                onSelected(isSelected ? category : null),
          );
        },
      ),
    );
  }
}

/// 数据状况提示条。
///
/// 刻意把「92 条未标注机型」显式暴露出来 —— 它是源数据的真实状态，
/// 不是加载失败。UI 必须让用户能区分这两者。
class _DataNotice extends StatelessWidget {
  const _DataNotice({required this.repository});

  final RecipeRepository repository;

  @override
  Widget build(BuildContext context) {
    final repo = repository;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Row(
        children: [
          Icon(
            Icons.info_outline,
            size: 14,
            color: Theme.of(context).hintColor,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              // 分成「收录 + 静态库」两段说明：静态库快照日期只对静态库成立，
              // 收录是持续追加的（数据来自小程序云数据库），没有统一「快照」概念。
              '共 ${repo.recipes.length} 条'
              '（收录 ${repo.curatedRecipes.length} + 静态库 ${repo.staticRecipes.length}）· '
              '静态库快照 ${repo.meta.snapshot} · '
              '${repo.unspecifiedModelCount} 条未标注机型',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

class _RecipeTile extends StatelessWidget {
  const _RecipeTile({required this.recipe, required this.size, this.onTap});

  final RecipeLite recipe;
  final ImageSize? size;
  final VoidCallback? onTap;

  /// 由分类名派生一个稳定的占位色，保证同分类视觉一致、且每次运行结果相同。
  Color get _placeholderColor {
    final palette = [
      const Color(0xFF6D4C41),
      const Color(0xFF37474F),
      const Color(0xFF4E342E),
      const Color(0xFF1B5E20),
      const Color(0xFF4A148C),
      const Color(0xFF01579B),
      const Color(0xFF880E4F),
      const Color(0xFF33691E),
      const Color(0xFFBF360C),
      const Color(0xFF263238),
    ];
    final hash = recipe.category.codeUnits.fold<int>(0, (a, b) => a + b);
    return palette[hash % palette.length];
  }

  @override
  Widget build(BuildContext context) {
    // 用图片尺寸表里的真实宽高比决定占位块高度（防首屏抖动）。
    final aspect = size?.aspectRatio ?? 1.5;
    const coverWidth = 104.0;
    final coverHeight = (coverWidth / aspect).clamp(64.0, 120.0);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Cover(
              width: coverWidth,
              height: coverHeight,
              color: _placeholderColor,
              label: recipe.titleZh,
              url: cloudImageUrl(recipe.coverRel),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    recipe.titleZh,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    recipe.modelLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontStyle: recipe.isModelUnspecified
                          ? FontStyle.italic
                          : FontStyle.normal,
                      color: recipe.isModelUnspecified
                          ? Theme.of(context).hintColor
                          : null,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: recipe.tags
                        .take(3)
                        .map((tag) => _TagChip(label: tag))
                        .toList(growable: false),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 配方封面：**真实效果图**，取不到时退回占位块。
///
/// 图片在微信云存储，实测桶对匿名 HTTPS 公开可读（`cloud_images.dart` 有说明），
/// 故直接 `Image.network` —— 不打包二进制（960 张共 52MB）。
///
/// 占位块保留为 **loading / 失败** 两种状态：
/// 断网或某张图缺了也不能让列表开天窗，且占位块用的是尺寸表里的真实宽高比，
/// 换真图不会跳版。这正是当初先做占位块的意义。
class _Cover extends StatelessWidget {
  const _Cover({
    required this.width,
    required this.height,
    required this.color,
    required this.label,
    required this.url,
  });

  final double width;
  final double height;
  final Color color;
  final String label;
  final String url;

  @override
  Widget build(BuildContext context) {
    final placeholder = _placeholder(context);
    if (url.isEmpty) return placeholder;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.network(
        url,
        width: width,
        height: height,
        fit: BoxFit.cover,
        // 按显示尺寸解码，别把 800px 原图整张读进内存（列表里几百张会炸内存）
        cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round(),
        loadingBuilder: (ctx, child, progress) =>
            progress == null ? child : placeholder,
        errorBuilder: (ctx, _, _) => placeholder,
      ),
    );
  }

  Widget _placeholder(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [color, Color.lerp(color, Colors.black, 0.45)!],
          ),
        ),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Text(
              label.split('·').last.trim(),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 10,
                height: 1.2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          color: Theme.of(context).colorScheme.onSecondaryContainer,
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.search_off, size: 48, color: Theme.of(context).hintColor),
          const SizedBox(height: 12),
          const Text('没有匹配的配方'),
        ],
      ),
    );
  }
}
