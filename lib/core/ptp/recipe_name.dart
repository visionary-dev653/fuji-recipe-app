/// 相机写入名独立于中文展示名。沿用传输层原有的 14 字符保守上限。
library;

import '../models.dart';

String cameraPresetName(Recipe recipe) {
  final explicit = recipe.cameraName.trim();
  if (RegExp(r'^[A-Z0-9 ]{1,14}$').hasMatch(explicit)) return explicit;

  // 静态库可直接使用英文原标题；含中文的收录不只截取「CC」等公共前缀。
  final title = recipe.title.trim();
  if (title.isNotEmpty && !RegExp(r'[\u3400-\u9fff]').hasMatch(title)) {
    final ascii = title
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]+'), ' ')
        .trim();
    if (ascii.isNotEmpty) {
      return ascii.length <= 14 ? ascii : ascii.substring(0, 14).trimRight();
    }
  }

  // 未提供人工命名时，以稳定 ID 生成短标识，避免所有中文配方都退成 RECIPE。
  var hash = 0x811c9dc5;
  for (final unit in recipe.id.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return 'R${hash.toRadixString(36).toUpperCase()}';
}
