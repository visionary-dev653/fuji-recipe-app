import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/community/auth/wechat_auth.dart';
import 'package:film_recipe_advisor/ui/community/wechat_login_sheet.dart';

import 'community_wechat_auth_test.dart' show FakeApi, FakeBridge, MemoryVault;

void main() {
  testWidgets('页面发起微信登录，成功后关闭并更新账号；取消时停留', (tester) async {
    final bridge = FakeBridge()..cancel = true;
    final auth = CommunityAuthController(
      api: FakeApi(),
      bridge: bridge,
      vault: MemoryVault(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(body: WechatAccountButton(auth: auth)),
        ),
      ),
    );
    await tester.tap(find.text('微信登录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续微信登录'));
    await tester.pumpAndSettle();
    expect(find.text('已取消微信授权'), findsOneWidget);
    expect(auth.session, isNull);
    bridge.cancel = false;
    await tester.tap(find.text('继续微信登录'));
    await tester.pumpAndSettle();
    expect(find.text('微信用户 · 退出登录'), findsOneWidget);
    expect(find.text('继续微信登录'), findsNothing);
  });
  testWidgets('缺配置时提示真实状态，不展示已登录', (tester) async {
    final auth = CommunityAuthController(
      api: HttpCommunityAuthApi(baseUrl: ''),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: WechatAccountButton(auth: auth)),
      ),
    );
    await tester.tap(find.text('微信登录'));
    await tester.pumpAndSettle();
    expect(find.textContaining('微信登录尚未完成应用配置'), findsOneWidget);
    expect(auth.session, isNull);
  });
}
