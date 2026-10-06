/// 玩法 tab（参数顾问入口）。
///
/// 迁移自小程序 `pages/play/play.wxml`：一张「取景分析」卡片、一张「导入照片」
/// 卡片、一条本地计算说明，以及管理员才可见的「配方收录」。
///
/// 说明：源实现的「配方收录」依赖微信云函数 `curatedRecipes` 的 checkAdmin；
/// Flutter 侧没有该后端，因此**不展示**该入口（而不是展示一个点了没反应的卡片）。
library;

import 'package:flutter/material.dart';

import '../../core/recipe_repository.dart';
import '../import/import_page.dart';
import 'capture_page.dart';

class PlayPage extends StatelessWidget {
  const PlayPage({super.key, required this.repository});

  final RecipeRepository repository;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('玩法')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Text(
            '参数顾问',
            style: t.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '对准画面，自动匹配胶片配方',
            style: t.textTheme.bodyMedium?.copyWith(color: t.hintColor),
          ),
          const SizedBox(height: 18),

          _PlayCard(
            icon: Icons.center_focus_strong,
            title: '取景分析',
            desc:
                '拍一张现场照片，本地识别光线与色调，'
                '从配方库匹配胶片模拟 + 参数',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => CapturePage(repository: repository),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _PlayCard(
            icon: Icons.add_photo_alternate_outlined,
            title: '导入照片',
            desc: '选一张照片，加上胶片水印边框并保存',
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const ImportPage())),
          ),

          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.lock_outline, size: 15, color: t.hintColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '玩法说明：取景画面仅在手机本地计算，不上传、不保存。',
                  style: t.textTheme.bodySmall?.copyWith(color: t.hintColor),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PlayCard extends StatelessWidget {
  const _PlayCard({
    required this.icon,
    required this.title,
    required this.desc,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String desc;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final enabled = onTap != null;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: enabled
                      ? t.colorScheme.primaryContainer
                      : t.colorScheme.surfaceContainerHighest,
                ),
                child: Icon(
                  icon,
                  color: enabled
                      ? t.colorScheme.onPrimaryContainer
                      : t.hintColor,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: t.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: enabled ? null : t.hintColor,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      desc,
                      style: t.textTheme.bodySmall?.copyWith(
                        color: t.hintColor,
                      ),
                    ),
                  ],
                ),
              ),
              if (enabled)
                Icon(Icons.chevron_right, color: t.hintColor)
              else
                Text(
                  '未迁移',
                  style: t.textTheme.labelSmall?.copyWith(color: t.hintColor),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
