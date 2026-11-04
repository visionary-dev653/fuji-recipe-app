/// 富士颗粒效果的菜单语义：粗糙度与尺寸是独立维度。
///
/// 不完整原文默认保留未知尺寸；仅在调用方明确启用策略时按小补全。
library;

enum GrainStrength { off, weak, strong }

enum GrainSize { small, large }

class GrainMenuSetting {
  const GrainMenuSetting({
    required this.strength,
    this.size,
    this.sizeWasDefaulted = false,
  });

  final GrainStrength strength;
  final GrainSize? size;
  final bool sizeWasDefaulted;

  String get strengthZh => switch (strength) {
    GrainStrength.off => '关',
    GrainStrength.weak => '弱',
    GrainStrength.strong => '强',
  };

  String? get sizeZh => switch (size) {
    GrainSize.small => '小',
    GrainSize.large => '大',
    null => null,
  };

  String get canonicalValue {
    if (strength == GrainStrength.off) return 'Off';
    final roughness = strength == GrainStrength.weak ? 'Weak' : 'Strong';
    return size == null
        ? roughness
        : '$roughness, ${size == GrainSize.small ? 'Small' : 'Large'}';
  }

  String get menuText {
    if (strength == GrainStrength.off) return '粗糙度：关';
    return '粗糙度：$strengthZh；尺寸：${sizeZh ?? '未指定'}'
        '${sizeWasDefaulted ? '（尺寸按小补全）' : ''}';
  }
}

/// 完整消费颗粒原文；备选值、条件值和缺少强度均不猜。
///
/// 两条已核实的旧机型说明只解释尺寸缺失，不改变前面的明确组合。
GrainMenuSetting? parseGrainMenu(
  String raw, {
  bool defaultMissingSize = false,
}) {
  var text = raw
      .replaceAll(RegExp(r'[*_]+'), '')
      .replaceAll('\u00a0', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .toLowerCase();
  if (text.isEmpty) return null;

  if (RegExp(
    r'^strong,\s*small\s*\(\s*strong for those cameras without grain size\s*\)$',
  ).hasMatch(text)) {
    text = 'strong, small';
  } else if (RegExp(r'^weak,\s*small\s*—\s*weak for x-t3/x-t30$')
      .hasMatch(text)) {
    text = 'weak, small';
  }

  // 有明确字段名时，先校验值属于对应维度，不能把「尺寸：弱」当强度。
  final fieldLabels = RegExp(r'(粗糙度|强度|roughness|strength|尺寸|大小|size)\s*[:：]');
  final fieldValues = RegExp(
    r'(粗糙度|强度|roughness|strength|尺寸|大小|size)\s*[:：]\s*([^\s,，;；/]+)',
  );
  final namedValues = fieldValues.allMatches(text).toList();
  if (fieldLabels.allMatches(text).length != namedValues.length) return null;
  const strengthTokens = {'off', 'weak', 'strong', '关', '关闭', '弱', '强'};
  const sizeTokens = {'small', 'large', '小', '大'};
  for (final field in namedValues) {
    final isSize = const {'尺寸', '大小', 'size'}.contains(field[1]);
    if (!(isSize ? sizeTokens : strengthTokens).contains(field[2])) return null;
  }

  // 只移除菜单字段名，保留其他所有原文，由允许的词表完整校验。
  text = text
      .replaceAll(RegExp(r'(?:粗糙度|强度|roughness|strength)\s*[:：]\s*'), '')
      .replaceAll(RegExp(r'(?:尺寸|大小|size)\s*[:：]\s*'), '')
      .replaceAll(RegExp(r'[,，;；/]+'), ' ')
      .replaceAllMapped(RegExp(r'^(强|弱)(大|小)$'), (m) => '${m[1]} ${m[2]}');
  final tokens = text
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .toSet();
  const allowed = {
    'off',
    'weak',
    'strong',
    'small',
    'large',
    '关',
    '关闭',
    '弱',
    '强',
    '小',
    '大',
  };
  if (tokens.isEmpty || tokens.any((token) => !allowed.contains(token))) {
    return null;
  }
  final strengths = <GrainStrength>{
    if (tokens.contains('off') || tokens.contains('关') || tokens.contains('关闭'))
      GrainStrength.off,
    if (tokens.contains('weak') || tokens.contains('弱')) GrainStrength.weak,
    if (tokens.contains('strong') || tokens.contains('强')) GrainStrength.strong,
  };
  final sizes = <GrainSize>{
    if (tokens.contains('small') || tokens.contains('小')) GrainSize.small,
    if (tokens.contains('large') || tokens.contains('大')) GrainSize.large,
  };
  if (strengths.length != 1 || sizes.length > 1) return null;
  final strength = strengths.single;
  if (strength == GrainStrength.off) {
    return sizes.isEmpty
        ? const GrainMenuSetting(strength: GrainStrength.off)
        : null;
  }
  final shouldDefault = sizes.isEmpty && defaultMissingSize;
  return GrainMenuSetting(
    strength: strength,
    size: sizes.isNotEmpty
        ? sizes.single
        : shouldDefault
        ? GrainSize.small
        : null,
    sizeWasDefaulted: shouldDefault,
  );
}
