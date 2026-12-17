/// 配方库、玩法、收藏及二级页面共用的浅/深色视觉规范。
library;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;

import 'app_motion.dart';

/// 语义化色板：随浅色（暖白纸感）与深色（暗房黑曜）主题自动切换。
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.paper,
    required this.surface,
    required this.ink,
    required this.muted,
    required this.soft,
    required this.line,
    required this.photoPlaceholder,
    required this.glassTint,
    required this.glassBorder,
    required this.scrim,
    required this.isDark,
  });

  final Color accent;
  final Color onAccent;
  final Color accentSoft;
  final Color paper;
  final Color surface;
  final Color ink;
  final Color muted;
  final Color soft;
  final Color line;
  final Color photoPlaceholder;
  final Color glassTint;
  final Color glassBorder;
  final Color scrim;
  final bool isDark;

  static const light = AppPalette(
    accent: Color(0xFF25634E),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFE4EFEA),
    paper: Color(0xFFF7F7F4),
    surface: Color(0xFFFFFFFF),
    ink: Color(0xFF20211F),
    muted: Color(0xFF62665F),
    soft: Color(0xFFECEEE9),
    line: Color(0xFFDEDFD9),
    photoPlaceholder: Color(0xFFEAE8E2),
    glassTint: Color(0xFFFFFFFF),
    glassBorder: Color(0xFFFFFFFF),
    scrim: Color(0xFFF3F2EE),
    isDark: false,
  );

  static const dark = AppPalette(
    accent: Color(0xFF56B892),
    onAccent: Color(0xFF0E1A15),
    accentSoft: Color(0xFF1B332A),
    paper: Color(0xFF121312),
    surface: Color(0xFF1C1E1C),
    ink: Color(0xFFF2F1EC),
    muted: Color(0xFF9EA39A),
    soft: Color(0xFF252825),
    line: Color(0xFF333733),
    photoPlaceholder: Color(0xFF222421),
    glassTint: Color(0xFF222522),
    glassBorder: Color(0xFF434843),
    scrim: Color(0xFF0E100E),
    isDark: true,
  );

  @override
  AppPalette copyWith({
    Color? accent,
    Color? onAccent,
    Color? accentSoft,
    Color? paper,
    Color? surface,
    Color? ink,
    Color? muted,
    Color? soft,
    Color? line,
    Color? photoPlaceholder,
    Color? glassTint,
    Color? glassBorder,
    Color? scrim,
    bool? isDark,
  }) => AppPalette(
    accent: accent ?? this.accent,
    onAccent: onAccent ?? this.onAccent,
    accentSoft: accentSoft ?? this.accentSoft,
    paper: paper ?? this.paper,
    surface: surface ?? this.surface,
    ink: ink ?? this.ink,
    muted: muted ?? this.muted,
    soft: soft ?? this.soft,
    line: line ?? this.line,
    photoPlaceholder: photoPlaceholder ?? this.photoPlaceholder,
    glassTint: glassTint ?? this.glassTint,
    glassBorder: glassBorder ?? this.glassBorder,
    scrim: scrim ?? this.scrim,
    isDark: isDark ?? this.isDark,
  );

  @override
  AppPalette lerp(covariant ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return AppPalette(
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      paper: Color.lerp(paper, other.paper, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      soft: Color.lerp(soft, other.soft, t)!,
      line: Color.lerp(line, other.line, t)!,
      photoPlaceholder: Color.lerp(photoPlaceholder, other.photoPlaceholder, t)!,
      glassTint: Color.lerp(glassTint, other.glassTint, t)!,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t)!,
      scrim: Color.lerp(scrim, other.scrim, t)!,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

abstract final class AppColors {
  static const accent = Color(0xFF25634E);
  static const paper = Color(0xFFF7F7F4);
  static const ink = Color(0xFF20211F);
  static const muted = Color(0xFF62665F);
  static const soft = Color(0xFFECEEE9);
  static const line = Color(0xFFDEDFD9);

  /// 按当前深浅色主题取出语义色板；未挂载自定义扩展时按亮度自动兜底。
  static AppPalette of(BuildContext context) {
    final theme = Theme.of(context);
    final ext = theme.extension<AppPalette>();
    if (ext != null) return ext;
    return theme.brightness == Brightness.dark
        ? AppPalette.dark
        : AppPalette.light;
  }
}

abstract final class AppTheme {
  /// 滚动内容末尾留给悬浮导航和系统手势区的空间。
  static const dockClearance = 88.0;

  static const pageTitle = TextStyle(
    color: AppColors.ink,
    fontSize: 30,
    height: 1.25,
    fontWeight: FontWeight.w800,
    letterSpacing: 0.5,
  );

  static TextStyle pageTitleOf(BuildContext context) =>
      pageTitle.copyWith(color: AppColors.of(context).ink);

  static final light = _buildTheme(AppPalette.light);
  static final dark = _buildTheme(AppPalette.dark);

  static ThemeData _buildTheme(AppPalette p) {
    final isDark = p.isDark;
    final onPrimary = isDark ? const Color(0xFF121312) : Colors.white;
    final colorScheme = isDark
        ? ColorScheme.dark(
            primary: p.ink,
            onPrimary: onPrimary,
            primaryContainer: p.soft,
            onPrimaryContainer: p.ink,
            secondary: p.muted,
            onSecondary: onPrimary,
            secondaryContainer: p.soft,
            onSecondaryContainer: p.ink,
            tertiary: p.accent,
            tertiaryContainer: p.accentSoft,
            onTertiaryContainer: p.ink,
            surface: p.paper,
            onSurface: p.ink,
            onSurfaceVariant: p.muted,
            surfaceContainerLowest: const Color(0xFF151715),
            surfaceContainerLow: p.surface,
            surfaceContainer: p.soft,
            surfaceContainerHigh: const Color(0xFF2C302C),
            surfaceContainerHighest: const Color(0xFF343934),
            outline: p.muted,
            outlineVariant: p.line,
            surfaceTint: Colors.transparent,
          )
        : ColorScheme.light(
            primary: p.ink,
            onPrimary: onPrimary,
            primaryContainer: p.soft,
            onPrimaryContainer: p.ink,
            secondary: p.muted,
            onSecondary: onPrimary,
            secondaryContainer: p.soft,
            onSecondaryContainer: p.ink,
            tertiary: p.muted,
            tertiaryContainer: p.soft,
            onTertiaryContainer: p.ink,
            surface: p.paper,
            onSurface: p.ink,
            onSurfaceVariant: p.muted,
            surfaceContainerLowest: p.surface,
            surfaceContainerLow: const Color(0xFFF0EDE7),
            surfaceContainer: p.soft,
            surfaceContainerHigh: const Color(0xFFE3DFD7),
            surfaceContainerHighest: const Color(0xFFDBD7CF),
            outline: p.muted,
            outlineVariant: p.line,
            surfaceTint: Colors.transparent,
          );

    return ThemeData(
      useMaterial3: true,
      brightness: isDark ? Brightness.dark : Brightness.light,
      scaffoldBackgroundColor: p.paper,
      hintColor: p.muted,
      colorScheme: colorScheme,
      extensions: [p],
      appBarTheme: AppBarTheme(
        backgroundColor: p.paper,
        foregroundColor: p.ink,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        systemOverlayStyle: isDark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        titleSpacing: 20,
        titleTextStyle: TextStyle(
          color: p.ink,
          fontSize: 21,
          fontWeight: FontWeight.w700,
        ),
      ),
      cardTheme: CardThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: p.line, width: 0.6),
        ),
      ),
      iconTheme: IconThemeData(color: p.muted),
      dividerColor: p.line,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: _SoftPageTransition(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: _SoftPageTransition(),
          TargetPlatform.windows: _SoftPageTransition(),
          TargetPlatform.linux: _SoftPageTransition(),
        },
      ),
      chipTheme: ChipThemeData(
        backgroundColor: p.surface,
        selectedColor: p.ink,
        secondarySelectedColor: p.ink,
        labelStyle: TextStyle(
          color: WidgetStateColor.resolveWith(
            (states) =>
                states.contains(WidgetState.selected) ? onPrimary : p.ink,
          ),
          fontSize: 12,
        ),
        secondaryLabelStyle: TextStyle(color: onPrimary, fontSize: 12),
        checkmarkColor: onPrimary,
        side: isDark ? BorderSide(color: p.line, width: 0.6) : BorderSide.none,
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 18,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.ink),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF2B2F2B) : p.ink,
        contentTextStyle: TextStyle(
          color: isDark ? p.ink : Colors.white,
          fontSize: 13.5,
        ),
        actionTextColor: p.accent,
        insetPadding: const EdgeInsets.fromLTRB(20, 0, 20, 104),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.paper,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.ink,
          minimumSize: const Size(48, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          side: BorderSide(color: p.line),
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: p.ink,
        selectionColor: p.ink.withValues(alpha: 0.2),
        selectionHandleColor: p.ink,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.ink,
          foregroundColor: onPrimary,
          minimumSize: const Size(48, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        ),
      ),
    );
  }
}

class _SoftPageTransition extends PageTransitionsBuilder {
  const _SoftPageTransition();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (AppMotion.reduceMotion(context)) return child;
    final enter = CurvedAnimation(
      parent: animation,
      curve: AppMotion.easeOut,
      reverseCurve: AppMotion.exit,
    );
    final exit = CurvedAnimation(
      parent: secondaryAnimation,
      curve: AppMotion.easeOut,
    );
    return FadeTransition(
      opacity: enter,
      child: SlideTransition(
        position: enter.drive(
          Tween(begin: const Offset(0, 0.022), end: Offset.zero),
        ),
        child: ScaleTransition(
          scale: exit.drive(Tween(begin: 1.0, end: 0.985)),
          child: child,
        ),
      ),
    );
  }
}

/// 主页面统一的大标题、辅助文字、左右留白和顶部品牌层级。
class PageIntro extends StatelessWidget {
  const PageIntro({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  final String eyebrow;
  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final p = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: Text(title, style: AppTheme.pageTitleOf(context))),
              ?trailing,
            ],
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: TextStyle(color: p.muted, fontSize: 13),
          ),
        ],
      ),
    );
  }
}
