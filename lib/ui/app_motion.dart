/// 全应用统一的苹果级动效语言与状态变化原语。
///
/// 设计原则：
/// 1. 单一节奏与曲线：全项目共用同一组减速/对称曲线与时长阶梯，拒绝各处自行发明。
/// 2. 仅动合成属性：优先 `Transform` 与 `Opacity`，120Hz 滚动与切屏零重排负担。
/// 3. 不抢手势、可随时打断：按压反馈基于非竞争 `Listener`，快速往返切态（A→B→A）
///    绝不残留旧子树、绝不触发重复 Key 冲突，也绝不干扰无障碍与实时状态读取。
/// 4. 完整尊重系统「减少动态效果」：`MediaQuery.disableAnimationsOf(context)` 开启时自动归零。
library;

import 'package:flutter/material.dart';

abstract final class AppMotion {
  /// 主减速曲线：起手利落、收尾柔和（iOS / SwiftUI 默认手感）。
  static const Curve easeOut = Cubic(0.22, 1.0, 0.36, 1.0);

  /// 对称过渡曲线：用于可逆的展开/收起与胶囊变形。
  static const Curve easeInOut = Cubic(0.4, 0.0, 0.2, 1.0);

  /// 退出加速曲线：消失不拖泥带水。
  static const Curve exit = Cubic(0.32, 0.0, 0.67, 0.0);

  /// 极轻弹性曲线：仅用于微小点睛（如点赞、按钮晚半拍浮现）。
  static const Curve gentleSpring = Cubic(0.18, 0.89, 0.32, 1.12);

  /// 按压即时反馈（高频触发，必须足够短）。
  static const Duration press = Duration(milliseconds: 100);

  /// 微状态切换：图标替换、数字滚动、标签高亮、小提示切换。
  static const Duration quick = Duration(milliseconds: 170);

  /// 标准内容过渡：分栏切页、步骤切换、空态/加载/结果互换。
  static const Duration normal = Duration(milliseconds: 240);

  /// 空间展开：票根展开、搜索胶囊展开、滚动回顶。
  static const Duration expand = Duration(milliseconds: 340);

  /// 空间收起：比展开更快，不拖慢用户下一步。
  static const Duration collapse = Duration(milliseconds: 240);

  static const double pressScale = 0.965;
  static const double compactPressScale = 0.93;

  static bool reduceMotion(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);

  static Duration duration(BuildContext context, Duration normalDuration) =>
      reduceMotion(context) ? Duration.zero : normalDuration;
}

/// 苹果风格的非竞争按压反馈包装器。
///
/// 使用底层 [Listener] 追踪指针按下、移动与抬起，绝不与内部 [InkWell]、
/// [GestureDetector]、[PageView] 或滚动容器争夺手势竞技场；
/// 手指滑动超过 10px 时自动平滑回弹，避免滚动列表时卡住缩放态。
class TactilePress extends StatefulWidget {
  const TactilePress({
    super.key,
    required this.child,
    this.scale = AppMotion.pressScale,
    this.enabled = true,
  });

  final Widget child;
  final double scale;
  final bool enabled;

  @override
  State<TactilePress> createState() => _TactilePressState();
}

class _TactilePressState extends State<TactilePress> {
  bool _pressed = false;
  Offset? _downPosition;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final reduce = AppMotion.reduceMotion(context);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        _downPosition = event.position;
        if (!reduce) _setPressed(true);
      },
      onPointerMove: (event) {
        if (!_pressed || _downPosition == null) return;
        if ((event.position - _downPosition!).distance > 10) {
          _setPressed(false);
        }
      },
      onPointerUp: (_) {
        _downPosition = null;
        _setPressed(false);
      },
      onPointerCancel: (_) {
        _downPosition = null;
        _setPressed(false);
      },
      child: AnimatedScale(
        scale: (_pressed && !reduce) ? widget.scale : 1.0,
        duration: reduce ? Duration.zero : AppMotion.press,
        curve: AppMotion.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// 图标状态切换原语（收藏/取消收藏、喜欢、复制→已复制、搜索↔关闭）。
///
/// 单子树原地弹性入场（0.82 → 1.0 + 透明度柔和过渡），
/// 高频连点往返切换（A→B→A）完全可打断且绝无重复 Key 冲突。
class AnimatedIconSwap extends StatefulWidget {
  const AnimatedIconSwap({
    super.key,
    required this.child,
    this.duration = AppMotion.quick,
  });

  final Widget child;
  final Duration duration;

  @override
  State<AnimatedIconSwap> createState() => _AnimatedIconSwapState();
}

class _AnimatedIconSwapState extends State<AnimatedIconSwap>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: 1,
  );

  @override
  void didUpdateWidget(covariant AnimatedIconSwap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (widget.child.key != oldWidget.child.key) {
      if (AppMotion.reduceMotion(context)) {
        _controller.value = 1;
      } else {
        _controller.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (AppMotion.reduceMotion(context)) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (_, child) {
        final t = AppMotion.easeOut.transform(_controller.value);
        return Opacity(
          opacity: 0.45 + 0.55 * t,
          child: Transform.scale(scale: 0.84 + 0.16 * t, child: child),
        );
      },
    );
  }
}

/// 内容/状态切换原语（空态 ↔ 加载 ↔ 内容 ↔ 错误、步骤切换、分栏切换）。
///
/// 新状态以极轻的 6px 纵向位移 + 淡入承接，单子树渲染避免快速往返切屏时残留旧树。
class SmoothStateSwitcher extends StatefulWidget {
  const SmoothStateSwitcher({
    super.key,
    required this.child,
    this.duration = AppMotion.normal,
    this.slidePx = 6.0,
  });

  final Widget child;
  final Duration duration;
  final double slidePx;

  @override
  State<SmoothStateSwitcher> createState() => _SmoothStateSwitcherState();
}

class _SmoothStateSwitcherState extends State<SmoothStateSwitcher>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: 1,
  );

  @override
  void didUpdateWidget(covariant SmoothStateSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (widget.child.key != oldWidget.child.key) {
      if (AppMotion.reduceMotion(context)) {
        _controller.value = 1;
      } else {
        _controller.forward(from: _controller.isAnimating ? 0.35 : 0.0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (AppMotion.reduceMotion(context)) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (_, child) {
        final t = AppMotion.easeOut.transform(_controller.value);
        return Opacity(
          opacity: (0.2 + 0.8 * t).clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, widget.slidePx * (1 - t)),
            child: child,
          ),
        );
      },
    );
  }
}

/// 数值与状态计数柔和切换（等宽数字 `tabularFigures` 防抖动，单文本节点零残影）。
class AnimatedCountText extends StatefulWidget {
  const AnimatedCountText(
    this.text, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.alignment = Alignment.centerLeft,
  });

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int maxLines;
  final TextOverflow overflow;
  final AlignmentGeometry alignment;

  @override
  State<AnimatedCountText> createState() => _AnimatedCountTextState();
}

class _AnimatedCountTextState extends State<AnimatedCountText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppMotion.quick,
    value: 1,
  );

  @override
  void didUpdateWidget(covariant AnimatedCountText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      if (AppMotion.reduceMotion(context)) {
        _controller.value = 1;
      } else {
        _controller.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tabularStyle = (widget.style ?? const TextStyle()).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final textWidget = Text(
      widget.text,
      textAlign: widget.textAlign,
      maxLines: widget.maxLines,
      overflow: widget.overflow,
      style: tabularStyle,
    );
    if (AppMotion.reduceMotion(context)) return textWidget;
    return AnimatedBuilder(
      animation: _controller,
      child: textWidget,
      builder: (_, child) {
        final t = AppMotion.easeOut.transform(_controller.value);
        return Opacity(
          opacity: 0.45 + 0.55 * t,
          child: Transform.translate(
            offset: Offset(0, 3.5 * (1 - t)),
            child: child,
          ),
        );
      },
    );
  }
}

/// 条件显隐平滑展开/收起（错误提示条、操作按钮、辅助胶囊），避免突然挤跳下方内容。
class AnimatedReveal extends StatelessWidget {
  const AnimatedReveal({
    super.key,
    required this.visible,
    required this.child,
    this.alignment = Alignment.topCenter,
    this.duration = AppMotion.normal,
  });

  final bool visible;
  final Widget child;
  final AlignmentGeometry alignment;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final effective = AppMotion.duration(context, duration);
    return AnimatedSize(
      duration: effective,
      curve: AppMotion.easeOut,
      alignment: alignment,
      clipBehavior: Clip.hardEdge,
      child: visible
          ? TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.0, end: 1.0),
              duration: effective,
              curve: AppMotion.easeOut,
              child: child,
              builder: (_, value, inner) =>
                  Opacity(opacity: value, child: inner),
            )
          : const SizedBox.shrink(),
    );
  }
}
