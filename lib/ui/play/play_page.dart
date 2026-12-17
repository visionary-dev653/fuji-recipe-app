/// 玩法：取景分析与照片边框的统一入口。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/recipe_repository.dart';
import '../app_motion.dart';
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
              title: '玩法',
              subtitle: '让灵感，有迹可循',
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
                    description: '拍一张现场照片，识别光线与色调。',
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
                    title: '照片边框',
                    subtitle: '给喜欢的照片，一个完整的表达',
                    description: '经典白边、社交卡与拍立得款式。',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const ImportPage()),
                    ),
                  ),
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
    final p = AppColors.of(context);
    final cardColor = dark
        ? (p.isDark ? const Color(0xFF232724) : AppColors.ink)
        : p.surface;
    final foreground = dark ? Colors.white : p.ink;
    final muted = dark ? Colors.white60 : p.muted;
    return Semantics(
      button: true,
      child: TactilePress(
        child: Material(
          color: cardColor,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
            side: dark && !p.isDark
                ? BorderSide.none
                : BorderSide(color: p.line, width: dark ? 0.7 : 0.6),
          ),
          child: InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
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
                          color: dark ? Colors.white12 : p.soft,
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
      ),
    );
  }
}
