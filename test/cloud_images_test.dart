/// 云端图片地址的测试。
///
/// 背景：小程序用 `wx.cloud` 取临时 URL；APP 没有这套 SDK，原 `buildImageUrl()`
/// 生成的 `cloud://` 是微信内部协议，Flutter 取不了 —— 所以 APP 侧一直只显示占位块。
///
/// 实测发现云存储桶对**匿名 HTTPS 是公开可读的**，故改用本模块直接取图，
/// 既不用打包 52MB 二进制，也不用配密钥。这里把 URL 形状钉死。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/cloud_images.dart';

void main() {
  group('cloudImageUrl', () {
    test('★ 生成的是 tcb.qcloud.la 网关（不是返回 403 的 cos 域名）', () {
      final u = cloudImageUrl('recipes/a/b.jpg');
      expect(u, startsWith('https://$cloudBucket.tcb.qcloud.la/'));
      expect(
        u,
        isNot(contains('myqcloud.com')),
        reason: 'cos.<region>.myqcloud.com 实测返回 403，不能用',
      );
    });

    test('★ 路径里的空格必须编码（分类名如 `Bayer Recipes`）', () {
      final u = cloudImageUrl('recipes/Bayer Recipes/x/y.jpg');
      expect(u, contains('Bayer%20Recipes'));
      expect(u, isNot(contains(' ')));
    });

    test('非 ASCII 字符也要编码', () {
      final u = cloudImageUrl('recipes/中文/图.jpg');
      expect(u, isNot(contains('中')));
      expect(Uri.parse(u).path, contains('recipes'));
    });

    test('空路径返回空串（调用方据此走占位块）', () {
      expect(cloudImageUrl(''), '');
    });

    test('已是完整 URL 时原样返回（便于将来换 CDN）', () {
      const full = 'https://cdn.example.com/a.jpg';
      expect(cloudImageUrl(full), full);
      expect(cloudImageUrl('http://x/y.jpg'), 'http://x/y.jpg');
    });

    test('生成的 URL 可被 Uri 解析且主机正确', () {
      final u = Uri.parse(cloudImageUrl('recipes/a.jpg'));
      expect(u.scheme, 'https');
      expect(u.host, cloudImageHost);
      expect(u.path, '/recipes/a.jpg');
    });
  });

  group('wechatCloudFileId（保留用于对照，APP 侧不取图）', () {
    test('形状与源实现 buildImageUrl 一致', () {
      final id = wechatCloudFileId('recipes/a.jpg', envId: 'env-1');
      expect(id, 'cloud://env-1.$cloudBucket/recipes/a.jpg');
      expect(
        id,
        startsWith('cloud://'),
        reason: '这是微信内部协议，Flutter 无法直接请求 —— 只是留作对照',
      );
    });
  });
}
