/// `preset_translate.dart` 对 FilmKit 原始实现的**差分测试**。
///
/// 黄金文件由 `tool/gen_ptp_golden.mjs` 用 esbuild 编译 **FilmKit 原始 TypeScript**
/// 后在 124 + 46 组输入上生成。Dart 移植版逐例比对，对错由机器判定。
///
/// 重新生成：`node tool/gen_ptp_golden.mjs`
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/ptp/preset_translate.dart';

Uint8List _bytes(Object? raw) =>
    Uint8List.fromList((raw as List<dynamic>).cast<int>());

/// 黄金文件里的 `values` 只记录非默认字段，这里在默认值之上叠加。
PresetUIValues _values(Map<String, dynamic> j) {
  final v = presetDefaults();
  j.forEach((k, raw) {
    final n = raw as num;
    switch (k) {
      case 'filmSimulation':
        v.filmSimulation = n.toInt();
      case 'dynamicRange':
        v.dynamicRange = n.toInt();
      case 'grainEffect':
        v.grainEffect = n.toInt();
      case 'smoothSkin':
        v.smoothSkin = n.toInt();
      case 'colorChrome':
        v.colorChrome = n.toInt();
      case 'colorChromeFxBlue':
        v.colorChromeFxBlue = n.toInt();
      case 'whiteBalance':
        v.whiteBalance = n.toInt();
      case 'wbShiftR':
        v.wbShiftR = n.toInt();
      case 'wbShiftB':
        v.wbShiftB = n.toInt();
      case 'wbColorTemp':
        v.wbColorTemp = n.toInt();
      case 'highlightTone':
        v.highlightTone = n.toDouble();
      case 'shadowTone':
        v.shadowTone = n.toDouble();
      case 'color':
        v.color = n.toDouble();
      case 'sharpness':
        v.sharpness = n.toDouble();
      case 'noiseReduction':
        v.noiseReduction = n.toDouble();
      case 'clarity':
        v.clarity = n.toDouble();
      case 'exposure':
        v.exposure = n.toDouble();
      case 'dRangePriority':
        v.dRangePriority = n.toInt();
      case 'monoWC':
        v.monoWC = n.toDouble();
      case 'monoMG':
        v.monoMG = n.toDouble();
      default:
        fail('黄金文件出现未知字段：$k');
    }
  });
  return v;
}

void main() {
  late Map<String, dynamic> golden;
  late List<RawProp> baseProps;

  setUpAll(() {
    final file = File('test/golden/ptp_preset.json');
    expect(
      file.existsSync(),
      isTrue,
      reason: '黄金文件缺失，请先运行：node tool/gen_ptp_golden.mjs',
    );
    golden = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    baseProps = (golden['baseProps'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .map((p) => RawProp(id: p['id'] as int, bytes: _bytes(p['bytes'])))
        .toList(growable: false);
  });

  test('黄金文件与 FilmKit 同源，且用例数没缩水', () {
    expect(golden['uiToPreset'], hasLength(124));
    expect(golden['presetToUI'], hasLength(46));
    expect(baseProps, hasLength(24));
    expect((golden['_meta'] as Map)['source'], contains('FilmKit'));
  });

  group('常量表', () {
    test('高ISO降噪编码表与 FilmKit 逐项一致', () {
      final expected =
          (golden['constants'] as Map)['NR_ENCODE'] as Map<String, dynamic>;
      expect(expected, hasLength(9));
      expected.forEach((k, v) {
        final ui = int.parse(k);
        expect(
          nrEncode[ui],
          v,
          reason: 'UI=$ui 的编码应为 0x${(v as num).toInt().toRadixString(16)}',
        );
      });
      // 反向解码表必须与编码表互为逆映射
      nrEncode.forEach((ui, enc) {
        expect(
          nrDecode[enc],
          ui,
          reason: '编码 0x${enc.toRadixString(16)} 应解回 $ui',
        );
      });
    });

    test('预设默认值与 FilmKit 一致', () {
      final expected =
          (golden['constants'] as Map)['PRESET_DEFAULTS']
              as Map<String, dynamic>;
      final d = presetDefaults();
      expected.forEach((k, v) {
        final mine = d.toJson()[k];
        expect(
          (mine! as num).toDouble(),
          (v as num).toDouble(),
          reason: '默认值 $k',
        );
      });
    });
  });

  group('UI → 寄存器（124 例）', () {
    test('写入项、顺序与字节与 FilmKit 完全一致', () {
      final cases = (golden['uiToPreset'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final mismatches = <String>[];

      for (final c in cases) {
        final name = c['name'] as String;
        final values = _values((c['values'] as Map).cast<String, dynamic>());
        final base = c['hasBase'] == true ? baseProps : null;
        final actual = translateUIToPresetProps(values, base);
        final expected = (c['out'] as List<dynamic>)
            .cast<Map<String, dynamic>>();

        if (actual.length != expected.length) {
          mismatches.add(
            '[$name] 项数 期望 ${expected.length} 实际 ${actual.length}\n'
            '   期望 id: ${expected.map((e) => (e['id'] as int).toRadixString(16)).toList()}\n'
            '   实际 id: ${actual.map((e) => e.id.toRadixString(16)).toList()}',
          );
          continue;
        }
        for (var i = 0; i < expected.length; i++) {
          final eid = expected[i]['id'] as int;
          final ebytes = _bytes(expected[i]['bytes']);
          final a = actual[i];
          if (a.id != eid ||
              a.bytes.length != ebytes.length ||
              !_sameBytes(a.bytes, ebytes)) {
            mismatches.add(
              '[$name] 第 $i 项 0x${eid.toRadixString(16)}：'
              '期望 ${_hex(ebytes)} 实际 ${_hex(a.bytes)}（id=${a.id.toRadixString(16)}）',
            );
          }
        }
      }

      expect(
        mismatches,
        isEmpty,
        reason: '${mismatches.length} 例不一致：\n${mismatches.take(5).join('\n')}',
      );
    });
  });

  group('寄存器 → UI（46 例）', () {
    test('所有字段与 FilmKit 完全一致', () {
      final cases = (golden['presetToUI'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final mismatches = <String>[];

      for (final c in cases) {
        final name = c['name'] as String;
        final settings = (c['settings'] as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .map(
              (s) => RawProp(
                id: s['id'] as int,
                bytes: Uint8List(0),
                value: s['value'], // 可能是字符串，用于验证「非数值视为无此属性」
              ),
            )
            .toList(growable: false);

        final actual = translatePresetToUI(settings).toJson();
        final expected = (c['out'] as Map).cast<String, dynamic>();

        expected.forEach((k, v) {
          final a = actual[k];
          if (a == null) {
            mismatches.add('[$name] 缺少字段 $k');
            return;
          }
          if ((a as num).toDouble() != (v as num).toDouble()) {
            mismatches.add('[$name] $k：期望 $v 实际 $a');
          }
        });
      }

      expect(
        mismatches,
        isEmpty,
        reason: '${mismatches.length} 处不一致：\n${mismatches.take(8).join('\n')}',
      );
    });
  });

  group('条件写入的语义（防回归）', () {
    test('单色系且 WC/MG 非 0 时写入 0xD193/0xD194，且跳过 0xD19F', () {
      final v = presetDefaults()
        ..filmSimulation =
            0x0C // Acros
        ..monoWC = 3
        ..monoMG = -3;
      final ids = translateUIToPresetProps(
        v,
        baseProps,
      ).map((p) => p.id).toList();
      expect(ids, contains(0xD193));
      expect(ids, contains(0xD194));
      expect(ids, isNot(contains(0xD19F)), reason: '单色系不应写色彩');
    });

    test('彩色系不写 0xD193/0xD194，但写 0xD19F', () {
      final v = presetDefaults()
        ..filmSimulation =
            0x01 // Provia
        ..monoWC = 5
        ..monoMG = 5;
      final ids = translateUIToPresetProps(
        v,
        baseProps,
      ).map((p) => p.id).toList();
      expect(ids, isNot(contains(0xD193)));
      expect(ids, isNot(contains(0xD194)));
      expect(ids, contains(0xD19F));
    });

    test('只有一个色温白平衡才写 0xD19C，且紧跟 0xD199', () {
      final v = presetDefaults()
        ..whiteBalance = 0x8007
        ..wbColorTemp = 4200;
      final ids = translateUIToPresetProps(
        v,
        baseProps,
      ).map((p) => p.id).toList();
      final iWb = ids.indexOf(0xD199);
      final iCt = ids.indexOf(0xD19C);
      expect(iCt, greaterThan(iWb), reason: '色温必须写在白平衡模式之后');
      expect(iCt, iWb + 1, reason: '色温必须紧跟白平衡模式');
    });

    test('非色温白平衡不写 0xD19C', () {
      final v = presetDefaults()
        ..whiteBalance = 0x0002
        ..wbColorTemp = 5000;
      expect(
        translateUIToPresetProps(v, baseProps).map((p) => p.id),
        isNot(contains(0xD19C)),
      );
    });
  });

  group('JS 舍入语义', () {
    test('jsRound 的 .5 一律向上取整（与 Math.round 一致，与 Dart round 不同）', () {
      expect(jsRound(0.5), 1);
      expect(jsRound(1.5), 2);
      expect(jsRound(2.5), 3);
      // Dart 的 (-0.5).round() 是 -1，JS Math.round(-0.5) 是 0
      expect(jsRound(-0.5), 0);
      expect(jsRound(-1.5), -1);
      expect(jsRound(-2.5), -2);
    });
  });
}

bool _sameBytes(Uint8List a, Uint8List b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

String _hex(Uint8List b) =>
    '[${b.map((x) => x.toRadixString(16).padLeft(2, '0')).join(' ')}]';
