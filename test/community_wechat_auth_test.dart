import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:film_recipe_advisor/core/community/auth/wechat_auth.dart';

class FakeApi implements CommunityAuthApi {
  @override
  bool get configured => true;
  int starts = 0, exchanges = 0, revokes = 0;
  bool denied = false;
  @override
  Future<WechatAttempt> start() async {
    starts++;
    return const WechatAttempt(appId: 'wx0123456789abcdef', state: 'state-a');
  }

  @override
  Future<AuthSession> exchange(String state, String code) async {
    exchanges++;
    return AuthSession(
      token: 'app-token',
      userId: 'u-a',
      displayName: '微信用户',
      expiresAt: DateTime.now()
          .add(const Duration(days: 1))
          .millisecondsSinceEpoch,
    );
  }

  @override
  Future<AuthSession> verify(AuthSession session) async {
    if (denied) throw const AuthFailure('UNAUTHENTICATED');
    return session;
  }

  @override
  Future<void> logout(String token) async {
    revokes++;
  }
}

class FakeBridge implements WechatBridge {
  String returnedState = 'state-a';
  bool cancel = false;
  int calls = 0;
  @override
  Future<WechatCode> authorize(WechatAttempt a) async {
    calls++;
    if (cancel) throw const AuthFailure('CANCELLED');
    return WechatCode(state: returnedState, code: 'wechat-code');
  }
}

class MemoryVault implements SessionVault {
  String? raw;
  bool fail = false;
  @override
  Future<String?> read() async => raw;
  @override
  Future<void> write(String data) async {
    if (fail) throw StateError('disk');
    raw = data;
  }

  @override
  Future<void> clear() async {
    raw = null;
  }
}

class FailingClearVault extends MemoryVault {
  @override
  Future<void> clear() async {
    throw StateError('keystore unavailable');
  }
}

void main() {
  test('微信回调state不一致、取消时不换取会话', () async {
    final api = FakeApi();
    final bridge = FakeBridge()..returnedState = 'wrong';
    final auth = CommunityAuthController(
      api: api,
      bridge: bridge,
      vault: MemoryVault(),
    );
    await expectLater(auth.login(), throwsA(isA<AuthFailure>()));
    expect(api.exchanges, 0);
    expect(auth.session, isNull);
    bridge.cancel = true;
    await expectLater(auth.login(), throwsA(isA<AuthFailure>()));
    expect(api.exchanges, 0);
  });
  test('重复点击只触发一次授权，会话安全写入成功才登录', () async {
    final api = FakeApi();
    final bridge = FakeBridge();
    final vault = MemoryVault();
    final auth = CommunityAuthController(
      api: api,
      bridge: bridge,
      vault: vault,
    );
    await Future.wait([auth.login(), auth.login()]);
    expect(bridge.calls, 1);
    expect(api.exchanges, 1);
    expect(auth.session!.userId, 'u-a');
    expect(jsonDecode(vault.raw!)['token'], 'app-token');
    await auth.logout();
    expect(vault.raw, isNull);
    expect(auth.session, isNull);
    expect(api.revokes, 1);
  });
  test('会话落盘失败时撤销新会话，不能显示已登录', () async {
    final api = FakeApi();
    final vault = MemoryVault()..fail = true;
    final auth = CommunityAuthController(
      api: api,
      bridge: FakeBridge(),
      vault: vault,
    );
    await expectLater(auth.login(), throwsA(isA<AuthFailure>()));
    expect(auth.session, isNull);
    expect(api.revokes, 1);
  });
  test('重开需服务端验证，过期与已撤销的会话会清除', () async {
    final api = FakeApi();
    final vault = MemoryVault();
    final auth = CommunityAuthController(
      api: api,
      bridge: FakeBridge(),
      vault: vault,
    );
    await auth.login();
    final restored = CommunityAuthController(
      api: api,
      bridge: FakeBridge(),
      vault: vault,
    );
    await restored.restore();
    expect(restored.session!.userId, 'u-a');
    api.denied = true;
    final denied = CommunityAuthController(
      api: api,
      bridge: FakeBridge(),
      vault: vault,
    );
    await denied.restore();
    expect(denied.session, isNull);
    expect(vault.raw, isNull);
  });
  test('正式配置拒绝明文HTTP与带凭据地址', () {
    expect(
      HttpCommunityAuthApi(baseUrl: 'http://evil.example').configured,
      isFalse,
    );
    expect(
      HttpCommunityAuthApi(baseUrl: 'https://user:password@example.com')
          .configured,
      isFalse,
    );
    expect(
      HttpCommunityAuthApi(baseUrl: 'https://example.com/community').configured,
      isTrue,
    );
  });
  test('过期会话清理遇到存储异常不能让页面启动崩溃', () async {
    final vault = FailingClearVault()
      ..raw = jsonEncode(
        AuthSession(
          token: 'expired',
          userId: 'u',
          displayName: '微信用户',
          expiresAt: DateTime.now().millisecondsSinceEpoch - 1000,
        ).toJson(),
      );
    final auth = CommunityAuthController(
      api: FakeApi(),
      bridge: FakeBridge(),
      vault: vault,
    );
    await expectLater(auth.restore(), completes);
    expect(auth.session, isNull);
  });
}
