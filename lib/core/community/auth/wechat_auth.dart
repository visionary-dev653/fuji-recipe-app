library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AuthFailure implements Exception {
  const AuthFailure(this.code);
  final String code;
  String get message => switch (code) {
    'NOT_CONFIGURED' ||
    'WECHAT_NOT_CONFIGURED' => '微信登录尚未完成应用配置，请稍后再试；草稿可以继续保存',
    'NOT_INSTALLED' => '请先安装微信，再使用微信登录',
    'CANCELLED' => '已取消微信授权',
    'DENIED' => '微信授权未获同意，可以重新登录',
    'INVALID_STATE' ||
    'INVALID_ATTEMPT' ||
    'CODE_REUSED' ||
    'TIMEOUT' => '本次授权已失效，请重新发起微信登录',
    'UNAUTHENTICATED' => '登录已过期，请重新使用微信登录',
    'SECURE_STORAGE_FAILED' => '登录信息未能安全保存，请重试',
    'UNSUPPORTED_PLATFORM' => '当前平台暂不支持微信登录',
    'RATE_LIMITED' => '操作频繁，请稍后再试',
    'WECHAT_EXCHANGE_FAILED' => '微信登录未完成，请重新授权',
    _ => '暂时无法完成登录，请检查网络后重试',
  };
  @override
  String toString() => message;
}

class WechatAttempt {
  const WechatAttempt({required this.appId, required this.state});
  final String appId, state;
}

class WechatCode {
  const WechatCode({required this.state, required this.code});
  final String state, code;
}

class AuthSession {
  const AuthSession({
    required this.token,
    required this.userId,
    required this.displayName,
    required this.expiresAt,
  });
  final String token, userId, displayName;
  final int expiresAt;
  bool get expired => expiresAt <= DateTime.now().millisecondsSinceEpoch;
  Map<String, dynamic> toJson() => {
    'token': token,
    'expiresAt': expiresAt,
    'user': {'id': userId, 'displayName': displayName},
  };
  factory AuthSession.fromJson(Map<String, dynamic> j) {
    final user = Map<String, dynamic>.from(j['user'] as Map);
    final token = j['token'] as String;
    final id = user['id'] as String;
    final expiry = j['expiresAt'] as int;
    if (token.isEmpty || id.isEmpty || expiry <= 0) {
      throw const AuthFailure('BAD_RESPONSE');
    }
    return AuthSession(
      token: token,
      userId: id,
      displayName: user['displayName'] as String? ?? '微信用户',
      expiresAt: expiry,
    );
  }
}

abstract class CommunityAuthApi {
  bool get configured;
  Future<WechatAttempt> start();
  Future<AuthSession> exchange(String state, String code);
  Future<AuthSession> verify(AuthSession session);
  Future<void> logout(String token);
}

abstract class WechatBridge {
  Future<WechatCode> authorize(WechatAttempt attempt);
}

abstract class SessionVault {
  Future<String?> read();
  Future<void> write(String data);
  Future<void> clear();
}

/// 原生层负责官方微信 SDK 和 Android Keystore，不把会话写入普通偏好存储。
class NativeWechatBridge implements WechatBridge, SessionVault {
  const NativeWechatBridge();
  static const channel = MethodChannel('film_recipe_advisor/wechat_auth');
  Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      throw const AuthFailure('UNSUPPORTED_PLATFORM');
    } on PlatformException catch (e) {
      throw AuthFailure(e.code);
    }
  }

  @override
  Future<WechatCode> authorize(WechatAttempt a) async {
    final r = await _call<Map>('authorize', {
      'appId': a.appId,
      'state': a.state,
    });
    if (r?['code'] is! String || r?['state'] is! String) {
      throw const AuthFailure('BAD_RESPONSE');
    }
    return WechatCode(state: r!['state'] as String, code: r['code'] as String);
  }

  @override
  Future<String?> read() => _call<String>('readSession');
  @override
  Future<void> write(String data) async {
    await _call<void>('writeSession', {'data': data});
  }

  @override
  Future<void> clear() async {
    await _call<void>('clearSession');
  }
}

class HttpCommunityAuthApi implements CommunityAuthApi {
  HttpCommunityAuthApi({
    String baseUrl = const String.fromEnvironment('COMMUNITY_API_BASE_URL'),
  }) : _base = Uri.tryParse(baseUrl.endsWith('/') ? baseUrl : '$baseUrl/');
  final Uri? _base;
  @override
  bool get configured =>
      _base?.scheme == 'https' &&
      _base!.host.isNotEmpty &&
      _base.userInfo.isEmpty &&
      _base.query.isEmpty &&
      _base.fragment.isEmpty;
  Future<Map<String, dynamic>> _request(
    String path, {
    Map<String, Object?>? body,
    String? token,
  }) async {
    if (!configured) throw const AuthFailure('NOT_CONFIGURED');
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final request = await client
          .openUrl(body == null ? 'GET' : 'POST', _base!.resolve(path))
          .timeout(const Duration(seconds: 12));
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (token != null) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }
      final response = await request.close().timeout(
        const Duration(seconds: 12),
      );
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 12))) {
        bytes.addAll(chunk);
        if (bytes.length > 65536) throw const AuthFailure('BAD_RESPONSE');
      }
      final parsed = jsonDecode(utf8.decode(bytes));
      if (parsed is! Map) throw const AuthFailure('BAD_RESPONSE');
      final result = Map<String, dynamic>.from(parsed);
      if (response.statusCode != 200) {
        throw AuthFailure(
          response.statusCode == 401
              ? 'UNAUTHENTICATED'
              : (result['error'] is Map
                        ? (result['error'] as Map)['code'] as String?
                        : null) ??
                    'NETWORK',
        );
      }
      return result;
    } on AuthFailure {
      rethrow;
    } catch (_) {
      throw const AuthFailure('NETWORK');
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<WechatAttempt> start() async {
    final j = await _request('auth/wechat/start', body: {});
    final appId = j['appId'], state = j['state'];
    if (appId is! String ||
        !RegExp(r'^wx[a-zA-Z0-9]{16}$').hasMatch(appId) ||
        state is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(state)) {
      throw const AuthFailure('BAD_RESPONSE');
    }
    return WechatAttempt(appId: appId, state: state);
  }

  @override
  Future<AuthSession> exchange(String state, String code) async =>
      AuthSession.fromJson(
        await _request(
          'auth/wechat/login',
          body: {'state': state, 'code': code},
        ),
      );
  @override
  Future<AuthSession> verify(AuthSession session) async {
    final j = await _request('auth/me', token: session.token);
    return AuthSession.fromJson({...j, 'token': session.token});
  }

  @override
  Future<void> logout(String token) async {
    await _request('auth/logout', body: {}, token: token);
  }
}

class CommunityAuthController extends ChangeNotifier {
  CommunityAuthController({
    CommunityAuthApi? api,
    WechatBridge? bridge,
    SessionVault? vault,
  }) : api = api ?? HttpCommunityAuthApi(),
       bridge = bridge ?? const NativeWechatBridge(),
       vault = vault ?? const NativeWechatBridge();
  final CommunityAuthApi api;
  final WechatBridge bridge;
  final SessionVault vault;
  AuthSession? session;
  String? message;
  bool busy = false;
  bool _disposed = false;
  int _generation = 0;
  Future<void>? _inFlight;
  bool get configured => api.configured;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> login() =>
      _inFlight ??= _login().whenComplete(() => _inFlight = null);
  Future<void> _login() async {
    _generation++;
    busy = true;
    message = null;
    _notify();
    try {
      if (!configured) throw const AuthFailure('NOT_CONFIGURED');
      final attempt = await api.start();
      final code = await bridge.authorize(attempt);
      if (code.state != attempt.state || code.code.isEmpty) {
        throw const AuthFailure('INVALID_STATE');
      }
      final issued = await api.exchange(attempt.state, code.code);
      if (issued.expired) throw const AuthFailure('UNAUTHENTICATED');
      try {
        await vault.write(jsonEncode(issued.toJson()));
      } catch (_) {
        try {
          await api.logout(issued.token);
        } catch (_) {}
        throw const AuthFailure('SECURE_STORAGE_FAILED');
      }
      session = issued;
    } on AuthFailure catch (e) {
      message = e.message;
      rethrow;
    } catch (_) {
      const e = AuthFailure('NETWORK');
      message = e.message;
      throw e;
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> _clearExpiredSession() async {
    try {
      await vault.clear();
    } catch (_) {
      message = '过期登录信息清理失败，请稍后重试';
    }
    session = null;
  }

  Future<void> restore() async {
    if (!configured || busy) return;
    final generation = _generation;
    try {
      final raw = await vault.read();
      if (raw == null) return;
      final cached = AuthSession.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
      if (cached.expired) throw const AuthFailure('UNAUTHENTICATED');
      final verified = await api.verify(cached);
      if (generation != _generation) return;
      if (verified.userId != cached.userId || verified.expired) {
        throw const AuthFailure('UNAUTHENTICATED');
      }
      session = verified;
      _notify();
    } on AuthFailure catch (e) {
      if (generation != _generation) return;
      if (e.code == 'UNAUTHENTICATED') {
        await _clearExpiredSession();
      }
      _notify();
    } on FormatException {
      if (generation == _generation) {
        await _clearExpiredSession();
        _notify();
      }
    } catch (_) {
      /* 临时网络或存储失败保留密文，不能将其当作已登录。 */
    }
  }

  Future<void> logout() async {
    if (busy) return;
    _generation++;
    final token = session?.token;
    try {
      await vault.clear();
    } catch (_) {
      throw const AuthFailure('SECURE_STORAGE_FAILED');
    }
    session = null;
    message = null;
    _notify();
    if (token != null) {
      try {
        await api.logout(token);
      } catch (_) {
        message = '已退出本机，服务端撤销尚未确认';
        _notify();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
