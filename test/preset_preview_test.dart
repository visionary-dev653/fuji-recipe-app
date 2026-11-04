import 'dart:typed_data';

import 'package:film_recipe_advisor/core/ptp/preset_translate.dart';
import 'package:film_recipe_advisor/core/ptp/prop_codec.dart';
import 'package:film_recipe_advisor/core/typec/preset_preview.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('负数和半档保留实际菜单值', () {
    expect(presetValueLabel(0xD19D, packI16(-15)), '-1.5');
    expect(presetValueLabel(0xD19E, packI16(20)), '+2');
    expect(presetValueLabel(0xD19A, packI16(-9)), '-9');
  });
  test('降噪按非线性编码查表而不是当作影调值', () {
    expect(presetValueLabel(0xD1A1, packU16(0x8000)), '-4');
    expect(presetValueLabel(0xD1A1, packU16(0x0000)), '+2');
  });
  test('动态范围显示百分比档位，未知值不显示默认DR', () {
    expect(presetValueLabel(0xD190, packU16(400)), 'DR400');
    expect(presetValueLabel(0xD190, packU16(99)), contains('未知值'));
  });
  test('未知颗粒与异常长度保留原编码', () {
    expect(presetValueLabel(0xD195, packU16(8)), contains('0x0008'));
    expect(presetValueLabel(0xD195, Uint8List.fromList([2])), contains('未知编码'));
  });
  test('名称按PTP字符串显示，空名与截断名有明确提示', () {
    expect(presetValueLabel(0xD18D, packPTPString('OLD NAME')), 'OLD NAME');
    expect(presetValueLabel(0xD18D, packPTPString('')), '（无名称）');
    expect(presetValueLabel(0xD18D, Uint8List.fromList([4, 0])), '名称数据不完整');
  });
}
