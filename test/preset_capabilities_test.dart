import 'package:film_recipe_advisor/core/ptp/preset_translate.dart';
import 'package:film_recipe_advisor/core/ptp/prop_desc.dart';
import 'package:film_recipe_advisor/core/typec/preset_capabilities.dart';
import 'package:film_recipe_advisor/core/typec/preset_writer.dart';
import 'package:flutter_test/flutter_test.dart';

PresetWritePlan _plan(Map<int, (int, int)> values) => PresetWritePlan(
  slot: 1,
  name: '',
  changes: [
    for (final e in values.entries)
      PresetChange(
        propId: e.key,
        label: presetPropLabel(e.key),
        before: packU16(e.value.$1),
        after: packU16(e.value.$2),
      ),
  ],
);

PropDesc _descriptor(
  int id, {
  bool writable = true,
  int type = PtpDataType.uint16,
  List<Object>? values,
  PropRange? range,
}) => PropDesc(
  code: id,
  dataType: type,
  writable: writable,
  factoryDefault: 0,
  current: 0,
  formFlag: values != null
      ? PropFormFlag.enumeration
      : range != null
      ? PropFormFlag.range
      : PropFormFlag.none,
  enumValues: values,
  range: range,
);

void main() {
  test('颗粒描述符列出关闭回读码6/7时允许关闭写入码1，其他值仍严格', () {
    for (final closed in [6, 7]) {
      expect(
        presetCapabilityIssue(
          _plan({0xD195: (2, 1)}),
          {0xD195},
          {
            0xD195: _descriptor(0xD195, values: [2, 3, closed]),
          },
        ),
        isNull,
      );
    }
    expect(
      presetCapabilityIssue(
        _plan({0xD195: (2, 1)}),
        {0xD195},
        {
          0xD195: _descriptor(0xD195, values: [2, 3]),
        },
      ),
      isNotNull,
    );
  });
  test('切换白平衡时当前Auto下色温只读不应否决依赖写入', () {
    final plan = _plan({0xD199: (2, 0x8007), 0xD19C: (6500, 5000)});
    expect(
      presetCapabilityIssue(
        plan,
        {0xD199, 0xD19C},
        {0xD19C: _descriptor(0xD19C, writable: false)},
      ),
      isNull,
    );
  });
  test('高位白平衡按描述符有符号类型匹配枚举', () {
    expect(
      presetCapabilityIssue(
        _plan({0xD199: (2, 0x8020)}),
        {0xD199},
        {
          0xD199: _descriptor(
            0xD199,
            type: PtpDataType.int16,
            values: [-32736],
          ),
        },
      ),
      isNull,
    );
  });
  test('描述符不可用时仍允许进入实际写入和回读', () {
    expect(
      presetCapabilityIssue(_plan({0xD192: (1, 11)}), {0xD192}, {0xD192: null}),
      isNull,
    );
  });
  test('明确只读的独立字段阻止写入', () {
    expect(
      presetCapabilityIssue(
        _plan({0xD192: (1, 11)}),
        {0xD192},
        {0xD192: _descriptor(0xD192, writable: false)},
      ),
      contains('只读'),
    );
  });
  test('影调按协议整数检查半档步长，未对UI值误判', () {
    final descriptors = {
      0xD19D: _descriptor(
        0xD19D,
        type: PtpDataType.int16,
        range: const PropRange(min: -20, max: 40, step: 5),
      ),
    };
    expect(
      presetCapabilityIssue(_plan({0xD19D: (0, -15)}), {0xD19D}, descriptors),
      isNull,
    );
    expect(
      presetCapabilityIssue(_plan({0xD19D: (0, -12)}), {0xD19D}, descriptors),
      contains('步长'),
    );
  });
  test('未公布的参数不能因描述符缺失绕过检查', () {
    expect(
      presetCapabilityIssue(_plan({0xD192: (1, 11)}), {}, {}),
      contains('未开放'),
    );
  });
}
