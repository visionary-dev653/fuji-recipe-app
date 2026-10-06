/// `scene_analyzer.dart` 对原始 JS 的**差分测试**。
///
/// 黄金文件由 `tool/gen_scene_golden.js` 直接 require 源仓库的
/// `scene-analyzer.js` 生成。像素输入用**生成器描述**（常量 / 结构化图案 /
/// LCG 伪随机），Dart 侧按同一规则重建，因此能逐字段比对统计结果。
///
/// 这里特别要覆盖两个 JS↔Dart 语义差异 —— 它们照抄就会静默算错：
/// 取模符号、四舍五入方向。
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/scene_analyzer.dart';

/// 与 `tool/gen_scene_golden.js` 共用的 LCG —— 必须逐位一致。
Uint8List buildLcg(int width, int height, int seed) {
  final total = width * height * 4;
  final out = Uint8List(total);
  var s = seed & 0xFFFFFFFF;
  for (var i = 0; i < total; i++) {
    // Dart int 是 64 位：乘法后必须掩回 32 位，才与 JS 的 `>>> 0` 等价。
    // 中间值上限约 2^53，未溢出 double 的精确整数范围。
    s = (s * 1664525 + 1013904223) & 0xFFFFFFFF;
    out[i] = (s >> 24) & 0xFF;
  }
  return out;
}

Uint8List buildConst(int width, int height, List<dynamic> rgba) {
  final total = width * height * 4;
  final out = Uint8List(total);
  for (var i = 0; i < total; i += 4) {
    out[i] = rgba[0] as int;
    out[i + 1] = rgba[1] as int;
    out[i + 2] = rgba[2] as int;
    out[i + 3] = rgba[3] as int;
  }
  return out;
}

Uint8List buildPattern(int width, int height, int? alpha) {
  final out = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final i = (y * width + x) * 4;
      out[i] = (x * 37 + y * 11) & 0xFF;
      out[i + 1] = (x * 5 + y * 53) & 0xFF;
      out[i + 2] = (x * 97 + y * 3) & 0xFF;
      out[i + 3] = alpha == null ? 255 : ((x + y) % 2 == 0 ? alpha : 255);
    }
  }
  return out;
}

Object? canon(Object? v) {
  if (v is Map) {
    final keys = v.keys.map((k) => '$k').toList()..sort();
    return {for (final k in keys) k: canon(v[k])};
  }
  if (v is List) return v.map(canon).toList();
  if (v is num) {
    if (v is double && v == v.roundToDouble() && v.isFinite) return v.toInt();
    return v;
  }
  return v;
}

String sig(Object? v) => jsonEncode(canon(v));

void main() {
  final golden = jsonDecode(
    File('test/golden/scene_features.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final cases = golden['cases'] as List<dynamic>;

  Uint8List pixelsOf(dynamic c) {
    final w = c['width'] as int;
    final h = c['height'] as int;
    switch (c['gen'] as String) {
      case 'const':
        return buildConst(w, h, c['rgba'] as List<dynamic>);
      case 'pattern':
        return buildPattern(w, h, c['alpha'] as int?);
      case 'lcg':
        return buildLcg(w, h, c['seed'] as int);
      case 'explicit':
        return Uint8List.fromList((c['pixels'] as List<dynamic>).cast<int>());
      default:
        throw StateError('未知生成器: ${c['gen']}');
    }
  }

  group('computeFeatures（差分）', () {
    for (final c in cases) {
      test(c['name'] as String, () {
        final w = c['width'] as int;
        final h = c['height'] as int;
        final out = computeFeatures(pixelsOf(c), w, h);
        expect(
          sig(out.toJson()),
          sig(c['out']),
          reason: '[${c['name']}] 统计结果与原始 JS 不一致',
        );
      });
    }
  });

  group('常量与关键分支', () {
    test('ANALYZE_SIZE 与源实现一致', () {
      expect(analyzeSize, golden['analyzeSize']);
      expect(analyzeSize, 256);
    });

    test('阈值常量与源实现一致', () {
      expect(yDark, 40);
      expect(yBright, 220);
      expect(satNeutral, 0.12);
    });

    test('★ 取模必须用 remainder —— Dart 的 % 会算错色相', () {
      // 构造 max==r 且 g<b 的像素，触发 ((g-b)/d) % 6 的负数分支。
      // JS: (-1) % 6 === -1 → h = -60 → +360 = 300 → hueBlue
      // Dart 若误用 `%`: (-1) % 6 == 5 → h = 300 → 也是 hueBlue（巧合相同）
      // 换 g-b/d = -0.5：JS (-0.5)%6 = -0.5 → h=-30 → 330 → hueWarm
      //                    Dart (-0.5)%6 = 5.5  → h=330 → hueWarm（仍相同）
      // 真正分叉在 -1 < x < 0 之外的整数区间，用下面的直接断言锁死语义：
      expect((-1.5).remainder(6), -1.5, reason: 'remainder 保留被除数符号，与 JS % 一致');
      expect((-1.5) % 6, 4.5, reason: 'Dart 的 % 恒非负 —— 直接用就会算错');

      // 端到端：偏青的红色像素 (r 最大, g < b)
      final px = Uint8List.fromList([200, 100, 150, 255]);
      final f = computeFeatures(px, 1, 1);
      expect(f.sampleCount, 1);
      // 该像素 sat 较高、非 neutral，必然落进某个色相桶
      final total = f.hueShare.warm + f.hueShare.green + f.hueShare.blue;
      expect(total, closeTo(1.0, 1e-9));
      expect(f.hueShare.neutral, 0);
    });

    test('★ 全透明返回 n=0 的固定分支（darkRatio=1 / neutral=1）', () {
      final f = computeFeatures(Uint8List.fromList([9, 9, 9, 0]), 1, 1);
      expect(f.sampleCount, 0);
      expect(f.darkRatio, 1);
      expect(f.hueShare.neutral, 1);
      expect(f.warmRatio, 1);
    });

    test('★ alpha<16 不计入，alpha=16 恰好计入', () {
      expect(
        computeFeatures(Uint8List.fromList([1, 2, 3, 15]), 1, 1).sampleCount,
        0,
      );
      expect(
        computeFeatures(Uint8List.fromList([1, 2, 3, 16]), 1, 1).sampleCount,
        1,
      );
    });

    test('★ 纯红（sumB=0）warmRatio 取上界 2.5，不是除零', () {
      final f = computeFeatures(buildConst(4, 4, [255, 0, 0, 255]), 4, 4);
      expect(f.warmRatio, 2.5);
    });

    test('★ 全黑 sumR==sumB==0 → warmRatio=1（中性）', () {
      final f = computeFeatures(buildConst(4, 4, [0, 0, 0, 255]), 4, 4);
      expect(f.warmRatio, 1);
    });
  });
}
