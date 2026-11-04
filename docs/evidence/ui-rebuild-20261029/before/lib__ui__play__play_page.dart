/// 玩法：取景分析与照片边框的统一入口。
library;

import 'package:flutter/material.dart';

import '../../core/recipe_repository.dart';
import '../app_theme.dart';
import '../app_widgets.dart';
import '../import/import_page.dart';
import 'capture_page.dart';

class PlayPage extends StatelessWidget {
  const PlayPage({super.key, required this.repository});
  final RecipeRepository repository;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: ContentArrival(
        child: ListView(
          padding: EdgeInsets.only(
            bottom:
                24 +
                AppTheme.dockClearance +
                MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            const PageIntro(
              eyebrow: 'FILM LAB',
              title: '让灵感，有迹可循',
              subtitle: '从眼前的光线，到属于你的胶片色彩',
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _FeatureCard(
                    number: '01',
                    icon: Icons.center_focus_strong_rounded,
                    title: '取景分析',
                    subtitle: '读懂光线，找到适合的配方',
                    description: '拍一张现场照片，本地识别光线与色调。',
                    dark: true,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => CapturePage(repository: repository),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _FeatureCard(
                    number: '02',
                    icon: Icons.add_photo_alternate_outlined,
                    title: '导入照片',
                    subtitle: '给喜欢的照片，一个完整的表达',
                    description: '胶片水印、艺术边框与拍立得款式。',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const ImportPage()),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const InfoNote('取景分析和照片绘制都在本机完成，照片不会上传。'),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.number,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.description,
    required this.onTap,
    this.dark = false,
  });
  final String number;
  final IconData icon;
  final String title;
  final String subtitle;
  final String description;
  final VoidCallback onTap;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final foreground = dark ? Colors.white : AppColors.ink;
    final muted = dark ? Colors.white60 : AppColors.muted;
    return Semantics(
      button: true,
      child: Material(
        color: dark ? AppColors.ink : Colors.white,
        borderRadius: BorderRadius.circular(28),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          splashColor: dark ? Colors.white12 : null,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: dark ? Colors.white12 : AppColors.soft,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(icon, color: foreground, size: 28),
                    ),
                    const Spacer(),
                    Text(
                      number,
                      style: TextStyle(
                        color: muted,
                        fontSize: 12,
                        letterSpacing: 2,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 28),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          color: foreground,
                          fontSize: 25,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.arrow_outward_rounded,
                      color: foreground,
                      size: 23,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 13,
                    height: 1.6,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  description,
                  style: TextStyle(color: muted, fontSize: 11, height: 1.6),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
