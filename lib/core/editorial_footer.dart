/// 经典白边的三栏页脚：器材信息 / 品牌字标 / 拍摄参数与署名。
library;

import 'watermark.dart';

/// 按 1280 × 155 的参考白条比例计算几何，绘制层负责文本省略。
///
/// 该版面不显示时间，不补写未提供的器材或参数，作者直接显示原署名。
FooterLayout buildEditorialFooterLayout(
  WatermarkPlan plan, {
  String lensModel = '',
}) {
  final scale = plan.canvasWidth / 1280;
  final footerTop = plan.photoY + plan.photoHeight;
  final lens = cleanText(lensModel, 80);
  final hasInfo =
      plan.cameraModel.isNotEmpty ||
      lens.isNotEmpty ||
      (plan.showParams && plan.paramsText.isNotEmpty) ||
      plan.author.isNotEmpty;
  final texts = <FooterText>[];

  void addText(
    String text, {
    required double x,
    required double centerY,
    required double fontSize,
    required bool bold,
    required double maxWidth,
  }) {
    if (text.isEmpty) return;
    texts.add(
      FooterText(
        text: text,
        x: x * scale,
        centerY: footerTop + centerY * scale,
        fontSize: fontSize * scale,
        bold: bold,
        align: 'left',
        colorHex: bold ? '#111111' : '#999999',
        maxWidth: maxWidth * scale,
      ),
    );
  }

  if (hasInfo) {
    addText(
      plan.cameraModel,
      x: 44,
      centerY: 55,
      fontSize: 28,
      bold: true,
      maxWidth: 532,
    );
    addText(lens, x: 44, centerY: 98, fontSize: 23, bold: false, maxWidth: 532);
    if (plan.showParams) {
      addText(
        plan.paramsText,
        x: 846,
        centerY: 55,
        fontSize: 28,
        bold: true,
        maxWidth: 390,
      );
    }
    addText(
      plan.author,
      x: 846,
      centerY: 98,
      fontSize: 23,
      bold: false,
      maxWidth: 390,
    );
  }

  final logoWidth = 200 * scale;
  final logoHeight = logoWidth / (176.5 / 29.5);
  return FooterLayout(
    footerTop: footerTop,
    texts: texts,
    logo: FooterImage(
      path: plan.brandLogo,
      x: hasInfo ? 600 * scale : (plan.canvasWidth - logoWidth) / 2,
      y: footerTop + (plan.bottom - logoHeight) / 2,
      width: logoWidth,
      height: logoHeight,
    ),
    dividers: hasInfo
        ? [
            FooterDivider(
              x: 820 * scale,
              y: footerTop + 35 * scale,
              height: 77 * scale,
              width: 2 * scale,
              colorHex: '#DCDCDC',
            ),
          ]
        : const [],
    qrX: 0,
    qrY: 0,
    qrSize: 0,
  );
}
