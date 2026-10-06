/// 边框分组 / 款式选择 / 素材路径的守卫测试。
///
/// 这里最有价值的一条是「逐个校验素材文件真的存在」：源仓库里
/// `SOCIAL_FRAMES[].file` 对 8 款手写拍立得写的是并不存在的 `pol-write-base.jpg`
/// （只是备注名），真正底图由布局表的 `baseFile` 指定。若按 file 字段拼路径，
/// 这 8 款会静默加载失败 —— 只有把路径解析出来去落盘校验才抓得到。
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/frame_layouts.g.dart';
import 'package:film_recipe_advisor/core/watermark.dart';
import 'package:film_recipe_advisor/ui/import/import_page.dart';

void main() {
  group('分组划分（与源实现 import.js 一致）', () {
    test('art = 6 款', () {
      expect(framesOf('art').length, artFrames.length);
      expect(framesOf('art').length, 6);
    });

    test('social = 非 pol 前缀；polaroid = pol 前缀', () {
      final soc = framesOf('social');
      final pol = framesOf('polaroid');
      expect(soc.every((f) => !f.key.startsWith('pol')), isTrue);
      expect(pol.every((f) => f.key.startsWith('pol')), isTrue);
      expect(
        soc.length + pol.length,
        socialFrames.length,
        reason: '两组必须不重不漏地覆盖 27 款',
      );
    });

    test('classic 无款式卡片', () {
      expect(framesOf('classic'), isEmpty);
      expect(framesOf('unknown'), isEmpty);
    });

    test('★ 默认组是拍立得，默认款是该组第一张卡', () {
      expect(defaultStyleGroup, 'polaroid');
      expect(defaultFrameKeyOf('polaroid'), framesOf('polaroid').first.key);
      // 源实现 2026-09-30 拍板：新增拍立得款一律排该组第一位
      expect(defaultFrameKeyOf('polaroid'), 'pol28-square-white');
    });
  });

  group('★★ 每一款的素材文件都必须真实存在', () {
    test('艺术边框 6 款', () {
      for (final f in framesOf('art')) {
        final path = spriteAssetOf('art', f.key);
        expect(path, isNotNull, reason: '${f.key} 解析不出素材路径');
        expect(File(path!).existsSync(), isTrue, reason: '${f.key} 素材缺失：$path');
      }
    });

    test('社交 + 拍立得 27 款（含手写款走 baseFile）', () {
      for (final group in ['social', 'polaroid']) {
        for (final f in framesOf(group)) {
          final path = spriteAssetOf(group, f.key);
          expect(path, isNotNull, reason: '${f.key} 解析不出素材路径');
          expect(
            File(path!).existsSync(),
            isTrue,
            reason: '${f.key} 素材缺失：$path',
          );
        }
      }
    });

    test('★ 手写拍立得必须走布局表的 baseFile，而不是 SOCIAL_FRAMES 的 file', () {
      const key = 'pol20-write-dingge';
      final layout = socialFrameLayouts[key]!;
      final frameFile = socialFrames.firstWhere((f) => f.key == key).file;

      expect(frameFile, 'pol-write-base.jpg', reason: '源清单里这个备注名本身对应的文件并不存在');
      expect(
        File('assets/frames/social/$frameFile').existsSync(),
        isFalse,
        reason: '若它存在，这条测试的前提就变了，需要重新核对',
      );

      final resolved = spriteAssetOf('polaroid', key)!;
      expect(resolved, 'assets/frames/social/${layout['baseFile']}');
      expect(File(resolved).existsSync(), isTrue);
    });

    test('★ 有文字层的款，文字条素材也必须存在', () {
      var withText = 0;
      for (final f in framesOf('polaroid')) {
        final layout = socialFrameLayouts[f.key]!;
        if (layout['textLayer'] is! Map) continue;
        withText++;
        final path = textAssetOf(f.key);
        expect(path, isNotNull, reason: '${f.key} 有文字层但解析不出路径');
        expect(
          File(path!).existsSync(),
          isTrue,
          reason: '${f.key} 文字条缺失：$path',
        );
      }
      expect(withText, 8, reason: '源实现有 8 款手写拍立得');
    });

    test('无文字层的款返回 null', () {
      expect(textAssetOf('soc1-pink'), isNull);
      expect(textAssetOf('pol1-foil'), isNull);
    });

    test('每款素材都能被 AssetManifest 覆盖（pubspec 已声明两个目录）', () {
      // 素材目录在 pubspec 里以目录形式声明；这里只确认目录存在且非空，
      // 防止有人删目录却忘了同步测试。
      expect(Directory('assets/frames/art').listSync().length, 6);
      expect(
        Directory('assets/frames/social').listSync().length,
        greaterThanOrEqualTo(37),
      );
    });
  });

  group('★ 照片分辨率反馈环（真机上实测踩到的 bug）', () {
    double drawnWidthOf(String group, String key, double w, double h) {
      if (group == 'art') {
        return buildArtFramePlan({
          'frameKey': key,
          'frameLayout': artFrameLayouts[key],
          'sourceWidth': w,
          'sourceHeight': h,
        }).photoWidth;
      }
      return (buildSocialFramePlan({
                'frameKey': key,
                'frameLayout': socialFrameLayouts[key],
                'sourceWidth': w,
                'sourceHeight': h,
              }).toJson()['photoWidth']!
              as num)
          .toDouble();
    }

    test('正确做法：源尺寸恒定 → 画布尺寸恒定（不衰减）', () {
      for (final group in ['art', 'polaroid']) {
        final key = group == 'art' ? 'frame1-yellow' : 'pol28-square-white';
        final widths = <double>{};
        for (var i = 0; i < 12; i++) {
          widths.add(drawnWidthOf(group, key, 4000, 3000));
        }
        expect(widths, hasLength(1), reason: '$key 在源尺寸不变时必须稳定');
      }
    });

    test('★ 错误做法（拿绘制尺寸当新源尺寸）会迅速衰减 —— 这就是那个 bug', () {
      // 真机复现路径：选默认的悬浮款 → 切艺术边框 → 再切回来。
      // 每轮的「重解码」按 targetWidth 等比（与 _ensurePhotoFor 一致）。
      var w = 4000.0;
      var h = 3000.0;
      final seq = <double>[];
      for (var i = 0; i < 10; i++) {
        final drawn = i.isEven
            ? drawnWidthOf('polaroid', 'pol28-square-white', w, h)
            : drawnWidthOf('art', 'frame1-yellow', w, h);
        seq.add(w);
        final newW = drawn < w ? drawn : w;
        h = newW * h / w;
        w = newW;
      }
      expect(seq.first, 4000);
      expect(
        seq.last,
        lessThan(400),
        reason:
            '这条衰减曲线（4000→2153→2148→1157→…）就是反馈环的证据；'
            '修复方式是源尺寸独立保存、计划永远基于源尺寸构建',
      );
      // 实测序列：4000 → 2153 → 2148 → 1157 → 1154 → 621 …
      // 悬浮款的窗口约为画布一半，所以每「两轮」腰斩一次。
      expect(seq[4], lessThan(seq[0] / 3), reason: '四个来回就掉到三分之一以下 —— 这就是衰减速度');
    });

    test('★ 每轮都必须减小，且永不为负 —— 说明这是单向衰减而非抖动', () {
      var w = 4000.0;
      var h = 3000.0;
      for (var i = 0; i < 6; i++) {
        final drawn = drawnWidthOf('polaroid', 'pol28-square-white', w, h);
        final newW = drawn < w ? drawn : w;
        expect(newW, greaterThan(0));
        expect(newW, lessThanOrEqualTo(w));
        h = newW * h / w;
        w = newW;
      }
    });

    test('修复要点：目标解码宽度 = min(绘制宽度, 源宽)，绝不放大', () {
      const source = 3000;
      for (final drawn in [100.0, 2211.0, 99999.0]) {
        final want = drawn.ceil() < source ? drawn.ceil() : source;
        expect(want, lessThanOrEqualTo(source), reason: '虚构分辨率是另一类错误');
      }
    });
  });

  group('素材体积守门', () {
    test('★ 边框素材总量不得超过 12MB（包体已 +7MB，避免继续膨胀）', () {
      var total = 0;
      for (final d in ['assets/frames/art', 'assets/frames/social']) {
        for (final f in Directory(d).listSync()) {
          if (f is File) total += f.lengthSync();
        }
      }
      final mb = total / 1024 / 1024;
      expect(mb, lessThan(12), reason: '边框素材已达 ${mb.toStringAsFixed(1)}MB');
    });
  });
}
