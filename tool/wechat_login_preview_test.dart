/// 仅本机 Widget 渲染证据，不表示真实微信授权。
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/community/auth/wechat_auth.dart';
import 'package:film_recipe_advisor/ui/community/wechat_login_sheet.dart';
import 'package:film_recipe_advisor/ui/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final data = ByteData.sublistView(
      File('/System/Library/Fonts/Supplemental/Arial Unicode.ttf')
          .readAsBytesSync(),
    );
    for (final family in ['Ahem', 'Roboto', 'sans-serif', 'PreviewChinese']) {
      await (FontLoader(family)..addFont(Future.value(data))).load();
    }
    await (FontLoader('MaterialIcons')..addFont(
          Future.value(
            ByteData.sublistView(
              File(
                '/Volumes/mac外置尿袋/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
              ).readAsBytesSync(),
            ),
          ),
        ))
        .load();
  });
  testWidgets('微信登录缺配置时展示真实提示', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final key = GlobalKey();
    final auth = CommunityAuthController(
      api: HttpCommunityAuthApi(baseUrl: ''),
    );
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          home: Scaffold(
            appBar: AppBar(
              title: const Text(
                '我的配方',
                style: TextStyle(fontFamily: 'PreviewChinese'),
              ),
            ),
            body: Align(
              alignment: Alignment.topCenter,
              child: WechatAccountButton(auth: auth),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('微信登录'));
    await tester.pumpAndSettle();
    expect(find.textContaining('微信登录尚未完成应用配置'), findsOneWidget);
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      File('docs/evidence/wechat-login-20261024/login-unconfigured.png')
          .writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
