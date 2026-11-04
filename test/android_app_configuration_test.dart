import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Set<String> _declarations(String manifest, String tag) =>
    RegExp('<$tag(?=[\\s/>])[^>]*android:name="([^"]+)"[^>]*>')
        .allMatches(manifest)
        .map((match) => match.group(1)!)
        .toSet();

void main() {
  final mainManifest = File('android/app/src/main/AndroidManifest.xml')
      .readAsStringSync();

  test('XML声明匹配不会把activity-alias当作activity', () {
    const xml =
        '<activity-alias android:name="alias" /><activity android:name="real" />';
    expect(_declarations(xml, 'activity'), {'real'});
    expect(_declarations(xml, 'activity-alias'), {'alias'});
  });

  test('微信授权回调和调试包别名均指向本应用的SDK回调入口', () {
    final debug = File('android/app/src/debug/AndroidManifest.xml')
        .readAsStringSync();
    expect(
      _declarations(mainManifest, 'activity'),
      contains('.wxapi.WXEntryActivity'),
    );
    expect(_declarations(debug, 'activity-alias'), {
      r'${applicationId}.wxapi.WXEntryActivity',
    });
    expect(
      debug,
      contains(
        'android:targetActivity="com.filmrecipeadvisor.film_recipe_advisor.wxapi.WXEntryActivity"',
      ),
    );
    expect(_declarations(mainManifest, 'package'), contains('com.tencent.mm'));
  });

  test('正式包声明联网权限，样片不依赖 debug 或 profile 清单', () {
    expect(
      _declarations(mainManifest, 'uses-permission'),
      contains('android.permission.INTERNET'),
    );
  });

  test('相机只走 USB，不申请蓝牙和扫描定位权限', () {
    final permissions = _declarations(mainManifest, 'uses-permission');
    expect(permissions.where((name) => name.contains('BLUETOOTH')), isEmpty);
    expect(
      permissions,
      isNot(contains('android.permission.ACCESS_FINE_LOCATION')),
    );
    expect(
      _declarations(mainManifest, 'uses-feature'),
      isNot(contains('android.hardware.bluetooth_le')),
    );
    expect(
      _declarations(mainManifest, 'uses-feature'),
      contains('android.hardware.usb.host'),
    );
    expect(
      _declarations(mainManifest, 'package'),
      isNot(contains('com.fujifilm.xapp')),
    );
  });

  test('调试包不再暴露蓝牙研究活动或申请网络状态权限', () {
    final debugManifest = File('android/app/src/debug/AndroidManifest.xml')
        .readAsStringSync();
    expect(_declarations(debugManifest, 'activity'), isEmpty);
    expect(
      _declarations(debugManifest, 'uses-permission'),
      isNot(contains('android.permission.ACCESS_NETWORK_STATE')),
    );
  });
}
