/// 把预览上的手指位移换算为照片裁切位置。
library;

import 'dart:math' as math;
import 'dart:ui';

/// [currentPan] 与结果均使用 [-0.5, 0.5]，正值让照片向右或下移动。
/// 没有裁切余量的轴归零，避免切换照片或款式后继承无效偏移。
Offset framePanAfterDrag({
  required Map<String, Object?> plan,
  required Size previewSize,
  required Offset currentPan,
  required Offset delta,
}) {
  if (plan['panEnabled'] != true) return Offset.zero;
  double value(String key) => (plan[key] as num?)?.toDouble() ?? 0;
  final cw = value('canvasWidth');
  final ch = value('canvasHeight');
  final sw = value('visibleWidth');
  final sh = value('visibleHeight');
  final pw = value('photoWidth');
  final ph = value('photoHeight');
  if ([
    cw,
    ch,
    sw,
    sh,
    pw,
    ph,
    previewSize.width,
    previewSize.height,
  ].any((number) => !number.isFinite || number <= 0)) {
    return Offset.zero;
  }

  final fit = math.max(pw / sw, ph / sh);
  final overflowX = (sw * fit - pw) * previewSize.width / cw;
  final overflowY = (sh * fit - ph) * previewSize.height / ch;

  double move(double current, double distance, double overflow) {
    // 忽略浮点运算产生的极小余量，避免无裁切轴轻轻一碰就跳到极限。
    if (overflow <= 0.000001) return 0;
    final start = current.isFinite ? current : 0.0;
    final change = distance.isFinite ? distance : 0.0;
    return (start + change / overflow).clamp(-0.5, 0.5);
  }

  return Offset(
    move(currentPan.dx, delta.dx, overflowX),
    move(currentPan.dy, delta.dy, overflowY),
  );
}
