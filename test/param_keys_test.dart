/// 参数键归一的测试。
///
/// ## 为什么需要这一层（实测背景）
///
/// 配方数据有两个来源，键名体系不同：
/// - 静态库 358 条：英文键 `"Film Simulation"`
/// - 配方收录 27 条：中文键 `"胶片模拟"`，且**同为手工填写，写法不统一**
///
/// 不做归一的实测后果：**27 条收录配方一条都映射不出来（0/27）**。
/// 归一后：27/27。
///
/// 夹具 `test/fixtures/curated-recipes-20261007.json` 是从微信开发者工具
/// 模拟器存储里取出的**线上真实数据**（`curatedCache`），不是构造的。
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/ptp/fuji_enums.dart';
import 'package:film_recipe_advisor/core/ptp/param_keys.dart';
import 'package:film_recipe_advisor/core/ptp/recipe_to_preset.dart';

List<Map<String, dynamic>> curated() => (jsonDecode(
  File('test/fixtures/curated-recipes-20261007.json').readAsStringSync(),
) as List).cast<Map<String, dynamic>>();

void main() {
  test('云端大海蓝调的独立白平衡偏移不会被同名归一吞掉', () {
    for (final raw in [
      {'白平衡': '自动', '色彩偏移': 'R-2，B+3'},
      {'色彩偏移': 'R-2，B+3', '白平衡': '自动'},
    ]) {
      final normalized = canonicalizeParams(raw);
      expect(normalized[ParamKeys.whiteBalance], '自动，R-2，B+3');
      final mapped = mapRecipeParamsToPreset(normalized);
      expect(mapped.values.wbShiftR, -2);
      expect(mapped.values.wbShiftB, 3);
    }
  });

  test('白平衡偏移不与已经指定偏移的白平衡互相覆盖', () {
    final normalized = canonicalizeParams({
      '白平衡': '自动，R+1，B-2',
      '白平衡偏移': 'R-2，B+3',
    });
    expect(normalized[ParamKeys.whiteBalance], '自动，R+1，B-2');
    expect(normalized['白平衡偏移'], 'R-2，B+3');
  });

  group('键名归一（中文 → 规范英文）', () {
    test('范围优先的中英别名不会归成普通动态范围', () {
      for (final key in [
        'D-Range Priority',
        'Dynamic Range Priority',
        '动态范围优先级',
      ]) {
        expect(canonicalParamKey(key), ParamKeys.dRangePriority, reason: key);
      }
    });
    test('收录里出现过的每个中文键都能归一', () {
      const cases = {
        '胶片模拟': ParamKeys.filmSimulation,
        '动态范围': ParamKeys.dynamicRange,
        '锐度': ParamKeys.sharpness,
        '色彩效果': ParamKeys.colorChromeEffect,
        '彩色 FX 蓝色': ParamKeys.colorChromeBlue,
        '颗粒效果': ParamKeys.grainEffect,
        '白平衡': ParamKeys.whiteBalance,
        '高 ISO 降噪': ParamKeys.highIsoNr,
        '清晰度': ParamKeys.clarity,
        '光滑皮肤效果': ParamKeys.smoothSkinEffect,
        '曝光': ParamKeys.exposureCompensation,
        'D范围优先级': ParamKeys.dRangePriority,
        '镜头': ParamKeys.lens,
        '闪光灯': ParamKeys.flash,
        '色彩': ParamKeys.color,
      };
      for (final e in cases.entries) {
        expect(canonicalParamKey(e.key), e.value, reason: '「${e.key}」归一失败');
      }
    });

    test('★ 别名顺序：越具体的键必须先命中（否则会被子串抢走）', () {
      // 「色彩效果」（Color Chrome Effect）含有「色彩」；「彩色 FX 蓝色」含「彩色」
      expect(
        canonicalParamKey('色彩效果'),
        ParamKeys.colorChromeEffect,
        reason: '若顺序反了会归成 Color',
      );
      expect(
        canonicalParamKey('彩色 FX 蓝色'),
        ParamKeys.colorChromeBlue,
        reason: '若顺序反了会归成 Color 或 Color Chrome Effect',
      );
      expect(canonicalParamKey('色彩'), ParamKeys.color);
      expect(
        canonicalParamKey('色彩偏移'),
        ParamKeys.whiteBalance,
        reason: '「色彩偏移」是白平衡漂移，不是 Color',
      );
    });

    test('★ 实测的写法变体都能归一', () {
      const variants = {
        '彩色 FX 蓝色': ParamKeys.colorChromeBlue,
        '彩色 FX蓝色': ParamKeys.colorChromeBlue,
        '彩色FX蓝色': ParamKeys.colorChromeBlue,
        '高 ISO 降噪': ParamKeys.highIsoNr,
        '高 iso 降噪': ParamKeys.highIsoNr,
        '高光色调': ParamKeys.highlight,
        '高光': ParamKeys.highlight,
        '阴影色调': ParamKeys.shadow,
        '阴影': ParamKeys.shadow,
      };
      for (final e in variants.entries) {
        expect(canonicalParamKey(e.key), e.value, reason: '「${e.key}」归一失败');
      }
    });

    test('英文键原样通过（静态库不受影响）', () {
      expect(canonicalParamKey('Film Simulation'), ParamKeys.filmSimulation);
      expect(canonicalParamKey('Dynamic Range'), ParamKeys.dynamicRange);
      expect(
        canonicalParamKey('Color Chrome Effect Blue'),
        ParamKeys.colorChromeBlue,
      );
      expect(canonicalParamKey('Color'), ParamKeys.color);
    });

    test('认不出的键保留原名，不静默丢弃', () {
      final out = canonicalizeParams({'某个没见过的键': 'x', '胶片模拟': 'Cc'});
      expect(
        out.containsKey('某个没见过的键'),
        isTrue,
        reason: '要交给下游报「未映射」，而不是在这里吞掉',
      );
      expect(out['Film Simulation'], 'Cc');
    });
  });

  group('★ 复合键拆分（色调曲线 / 色彩曲线）', () {
    test('复合曲线保留斜杠数值原文，由转换层提示而非截断', () {
      final curve = splitCompositeCurve('高光-2，阴影-1/2')!;
      expect(curve[ParamKeys.shadow], '-1/2');
      final mapped = mapRecipeParamsToPreset({'色调曲线': '高光-2，阴影-1/2'});
      expect(mapped.affectedPropIds, isNot(contains(0xD19E)));
      expect(mapped.unmapped.single.rawValue, '-1/2');
    });
    test('中文写法：高光-1.5，阴影+1', () {
      final s = splitCompositeCurve('高光-1.5，阴影+1');
      expect(s, isNotNull);
      expect(s![ParamKeys.highlight], '-1.5');
      expect(s[ParamKeys.shadow], '+1');
    });

    test('缩写写法：H-1，S0 / H-1 S-2', () {
      for (final raw in ['H-1，S0', 'H-1 S-2']) {
        final s = splitCompositeCurve(raw);
        expect(s, isNotNull, reason: '「$raw」应能拆分');
        expect(s!.containsKey(ParamKeys.highlight), isTrue);
        expect(s.containsKey(ParamKeys.shadow), isTrue);
      }
    });

    test('★ 只有一侧时返回 null，绝不猜', () {
      expect(
        splitCompositeCurve('高光-1.5'),
        isNull,
        reason: '缺阴影时若把值填给阴影，就是把参数写错，比不写更糟',
      );
      expect(splitCompositeCurve(''), isNull);
    });

    test('拆分后两项都能进入映射', () {
      final m = mapRecipeParamsToPreset({'色调曲线': '高光-1.5，阴影+1'});
      expect(m.mapped.length, 2);
      expect(m.unmapped, isEmpty);
    });
  });

  group('★ 收录用的胶片模拟写法', () {
    test('明确的胶片模拟缩写能识别，Neo Classic不得猜成Classic Chrome', () {
      const cases = {
        'Classic Chrome': FilmSim.classicChrome,
        'Cc': FilmSim.classicChrome,
        'Classic Negative': FilmSim.classicNeg,
        'Classic Neg': FilmSim.classicNeg,
        'Nostalgic': FilmSim.nostalgicNeg,
      };
      for (final e in cases.entries) {
        final r = parseFilmSimulation(e.key);
        expect(r, isNotNull, reason: '「${e.key}」解析失败');
        expect(r!.$1, e.value, reason: '「${e.key}」映射错了');
      }
      expect(parseFilmSimulation('Neo Classic'), isNull);
    });

    test('静态库的 18 种写法仍然有效（无回归）', () {
      expect(parseFilmSimulation('Provia/STD')!.$1, FilmSim.provia);
      expect(parseFilmSimulation('Acros+G')!.$1, FilmSim.acrosG);
      expect(
        parseFilmSimulation('Eterna Bleach Bypass')!.$1,
        FilmSim.eternaBleach,
      );
      expect(parseFilmSimulation('PRO Neg. Hi')!.$1, FilmSim.proNegHi);
    });
  });

  group('★ 白平衡：两套格式都要认', () {
    test('AUTO前缀保留独立优先模式及偏移，不降为普通自动', () {
      for (final raw in ['AUTO 白色优先，R+2，B0', 'AUTO White Priority，R+2，B0']) {
        final wb = parseWhiteBalance(raw)!;
        expect(wb.mode, WbMode.whitePriority);
        expect(wb.shiftR, 2);
        expect(wb.shiftB, 0);
      }
      final ambience = parseWhiteBalance('AUTO 环境优先，R-3，B-2')!;
      expect(ambience.mode, WbMode.ambiencePriority);
      expect(ambience.shiftR, -3);
      expect(ambience.shiftB, -2);
    });
    test('静态库英文格式（无回归）', () {
      final a = parseWhiteBalance('Auto, +1 Red & -2 Blue')!;
      expect(a.mode, WbMode.auto);
      expect(a.shiftR, 1);
      expect(a.shiftB, -2);

      final b = parseWhiteBalance('3200K, +8 Red & -8 Blue')!;
      expect(b.mode, WbMode.colorTemp);
      expect(b.colorTemp, 3200);
    });

    test('收录中文格式（全部为实测写法）', () {
      final a = parseWhiteBalance('自动，R+1，B-2')!;
      expect(a.mode, WbMode.auto);
      expect(a.shiftR, 1);
      expect(a.shiftB, -2);

      final b = parseWhiteBalance('自动')!;
      expect(b.mode, WbMode.auto);
      expect(b.shiftR, 0);

      // 偏移写在数字后面（顺序与上面相反）
      final c = parseWhiteBalance('荧光灯，-2R，-4B')!;
      expect(c.mode, WbMode.fluorescent1);
      expect(c.shiftR, -2);
      expect(c.shiftB, -4);

      // 冒号写法
      final d = parseWhiteBalance('自动（R：-2，B：2）')!;
      expect(d.mode, WbMode.auto);
      expect(d.shiftR, -2);
      expect(d.shiftB, 2);

      // 色温数字写在 K 后面
      final e = parseWhiteBalance('K 值 5900，R+0，B-0')!;
      expect(e.mode, WbMode.colorTemp);
      expect(e.colorTemp, 5900);

      // 原文区间不能代替用户选取一个端点。
      expect(parseWhiteBalance('5100-5300 ，R-2/3，B+2/3'), isNull);
    });

    test('分数偏移不四舍五入成未经用户确认的整数', () {
      expect(parseWhiteBalance('Auto，R-2/3，B+2/3'), isNull);
    });

    test('★★ 安全性：模式缺失或未确认时不猜，返回 null', () {
      expect(
        parseWhiteBalance('R0，B-2'),
        isNull,
        reason: '只写了偏移没写模式 —— 猜一个模式写进机身比不写更糟',
      );
      expect(
        parseWhiteBalance('白色优先或自动, R-2, B+1'),
        isNull,
        reason: '多个白平衡候选仍须明确决定，不取第一个',
      );
    });
  });

  group('★ 动态范围：两套格式都要认', () {
    test('静态库与收录写法', () {
      expect(parseDynamicRange('DR400'), DynRange.dr400);
      expect(parseDynamicRange('DR 200'), DynRange.dr200, reason: '收录里有带空格的写法');
      expect(parseDynamicRange('400%'), DynRange.dr400);
      expect(parseDynamicRange('200%'), DynRange.dr200);
      expect(parseDynamicRange('200'), DynRange.dr200);
      expect(parseDynamicRange('DR100'), DynRange.dr100);
    });

    test('★ DR-Auto / 范围优先走另一寄存器，不硬映射', () {
      expect(parseDynamicRange('自动'), isNull);
      expect(parseDynamicRange('DR-P 强'), isNull);
    });
  });

  group('★★ 端到端：线上 27 条收录配方（真实数据夹具）', () {
    test('夹具是线上真实数据（27 条）', () {
      final items = curated();
      expect(items.length, 27);
      // ⚠️ 缓存里**没有** status 字段 —— 小程序写入 curatedCache 时剥掉了。
      // 线上数据库里的 27 条全部是 published（另有导出文件可查），
      // 但断言必须只依赖夹具真实拥有的字段。
      expect(items.every((i) => i['id'].toString().startsWith('cur-')), isTrue);
      expect(items.every((i) => (i['params'] as Map).isNotEmpty), isTrue);
    });

    test('26条明确胶片模拟可识别，咖啡静物保留Neo Classic待用户选择', () {
      final items = curated();
      final failed = <String>[];
      for (final it in items) {
        final m = mapRecipeParamsToPreset(
          (it['params'] as Map).cast<String, Object?>(),
        );
        if (!m.hasFilmSimulation) failed.add('${it['id']}');
      }
      expect(failed, ['cur-1790176623376-uutjy']);
    });

    test('★ 每一条都实际映射出足够多的字段（不是"只认出了胶片模拟"）', () {
      final items = curated();
      final counts = <int>[];
      for (final it in items) {
        final m = mapRecipeParamsToPreset(
          (it['params'] as Map).cast<String, Object?>(),
        );
        counts.add(m.mapped.length);
      }
      // 实测：27 条共 250 个字段，平均 9.3
      expect(
        counts.reduce((a, b) => a + b),
        greaterThan(230),
        reason: '折算下来平均每条应映射 8 项以上',
      );
      expect(counts.every((c) => c >= 3), isTrue, reason: '最少的一条也应映射出 3 项');
    });

    test('★ 未映射的项必须都是"设计上就不映射"的类别', () {
      final items = curated();
      final labels = <String>{};
      for (final it in items) {
        final m = mapRecipeParamsToPreset(
          (it['params'] as Map).cast<String, Object?>(),
        );
        for (final u in m.unmapped) {
          if (it['id'] == 'cur-1790176623376-uutjy' &&
              u.label == 'Film Simulation') {
            expect(u.rawValue, 'Neo Classic');
            expect(u.reason, contains('显式选择'));
            continue;
          }
          if (it['id'] == 'cur-1790168804338-f8mrv' && u.label == 'Color') {
            expect(u.rawValue, (it['params'] as Map)['色彩']);
            expect(u.reason, contains('单一数值'));
            // 该原文是带解释段落的手写值；不能把未知旁注静默截掉后当明确菜单值。
            continue;
          }
          const slashFields = {
            'Color': '-2/3',
            'Shadow': '-1/2',
            'High ISO NR': '-2/4',
          };
          if (slashFields.containsKey(u.label)) {
            expect(it['id'], 'cur-1789147602539-1lyir');
            expect(u.rawValue, slashFields[u.label]);
            expect(u.reason, contains('单一数值'));
            continue;
          }
          labels.add(u.label);
        }
      }
      const byDesign = {
        'Flash', // 闪光灯不是机身预设项
        'Lens', // 镜头
        'Exposure Compensation', // 拍摄参数
        'Dynamic Range', // DR-Auto / DR-P 走另一寄存器
        'D Range Priority', // 寄存器值未经真机确认
        'Smooth Skin Effect', // 本版未映射的预设字段
        'Grain Effect', // 弱/关等歧义不猜；只缺尺寸已按用户策略补小
        'White Balance', // 缺模式或其他条件不猜
      };
      expect(
        labels.difference(byDesign),
        isEmpty,
        reason: '出现了未预期类别的未映射项，说明归一有漏',
      );
    });
  });
}
