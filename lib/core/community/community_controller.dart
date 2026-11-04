library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'auth/wechat_auth.dart';
import 'recipe_definition.dart';

String communityId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${Random.secure().nextInt(1 << 32).toRadixString(36)}';

class DraftPhoto {
  const DraftPhoto({
    required this.id,
    required this.path,
    required this.width,
    required this.height,
    this.cameraModel = '',
    this.exposure = '',
  });
  final String id, path, cameraModel, exposure;
  final int width, height;
  Map<String, dynamic> toJson() => {
    'id': id,
    'path': path,
    'width': width,
    'height': height,
    'cameraModel': cameraModel,
    'exposure': exposure,
  };
  factory DraftPhoto.fromJson(Map<String, dynamic> j) => DraftPhoto(
    id: j['id'] as String,
    path: j['path'] as String,
    width: j['width'] as int,
    height: j['height'] as int,
    cameraModel: j['cameraModel'] as String? ?? '',
    exposure: j['exposure'] as String? ?? '',
  );
}

class RecipeDraft {
  RecipeDraft({
    required this.id,
    this.title = '',
    this.description = '',
    this.tags = '',
    this.shootingNotes = '',
    this.edited = false,
    this.sourceId = '',
    this.step = 0,
    RecipeDefinition? recipe,
    List<DraftPhoto>? photos,
    int? updatedAt,
  }) : recipe = recipe ?? RecipeDefinition(),
       photos = List.of(photos ?? []),
       updatedAt = updatedAt ?? DateTime.now().millisecondsSinceEpoch;
  final String id;
  String title, description, tags, shootingNotes, sourceId;
  bool edited;
  int step, updatedAt;
  final RecipeDefinition recipe;
  final List<DraftPhoto> photos;
  String get status => 'draft';
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'tags': tags,
    'shootingNotes': shootingNotes,
    'edited': edited,
    'sourceId': sourceId,
    'step': step,
    'updatedAt': updatedAt,
    'recipe': recipe.toJson(),
    'photos': photos.map((p) => p.toJson()).toList(),
  };
  factory RecipeDraft.fromJson(Map<String, dynamic> j) => RecipeDraft(
    id: j['id'] as String,
    title: j['title'] as String? ?? '',
    description: j['description'] as String? ?? '',
    tags: j['tags'] as String? ?? '',
    shootingNotes: j['shootingNotes'] as String? ?? '',
    edited: j['edited'] == true,
    sourceId: j['sourceId'] as String? ?? '',
    step: (j['step'] as int? ?? 0).clamp(0, 2),
    updatedAt: j['updatedAt'] as int?,
    recipe: RecipeDefinition.fromJson(
      Map<String, dynamic>.from(j['recipe'] as Map),
    ),
    photos: (j['photos'] as List? ?? [])
        .map((p) => DraftPhoto.fromJson(Map<String, dynamic>.from(p as Map)))
        .toList(),
  );
}

abstract class DraftStore {
  Future<String?> read();
  Future<void> write(String data);
}

class MemoryDraftStore implements DraftStore {
  String? raw;
  bool failWrites = false;
  @override
  Future<String?> read() async => raw;
  @override
  Future<void> write(String data) async {
    if (failWrites) throw StateError('存储失败');
    raw = data;
  }
}

class FileDraftStore implements DraftStore {
  FileDraftStore({Future<Directory> Function()? directory})
    : directory = directory ?? getApplicationSupportDirectory;
  final Future<Directory> Function() directory;
  Future<File> _file() async =>
      File('${(await directory()).path}/community/drafts-v1.json');
  @override
  Future<String?> read() async {
    final f = await _file();
    return await f.exists() ? f.readAsString() : null;
  }

  @override
  Future<void> write(String data) async {
    final f = await _file();
    await f.parent.create(recursive: true);
    final temp = File('${f.path}.tmp');
    await temp.writeAsString(data, flush: true);
    await temp.rename(f.path);
  }
}

class CommunityUnavailable implements Exception {
  const CommunityUnavailable();
  @override
  String toString() => '投稿暂不可用，登录与上传服务尚未接通；草稿已保留';
}

class CommunityUnavailableLoggedIn extends CommunityUnavailable {
  const CommunityUnavailableLoggedIn();
  @override
  String toString() => '投稿暂不可用，照片上传与发布服务尚未接通；草稿已保留';
}

class CommunityController extends ChangeNotifier {
  CommunityController({required this.store, CommunityAuthController? auth})
    : auth = auth ?? CommunityAuthController();
  final CommunityAuthController auth;
  final DraftStore store;
  final List<RecipeDraft> _drafts = [];
  List<RecipeDraft> get drafts => List.unmodifiable(
    _drafts.toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)),
  );
  List<RecipeDraft> get published => const [];
  bool _loaded = false;
  bool get loaded => _loaded;
  Future<void>? _loading;
  Future<void> _tail = Future.value();
  Future<void> load() => _loaded
      ? Future.value()
      : _loading ??= _read().whenComplete(() => _loading = null);
  Future<void> _read() async {
    final raw = await store.read();
    final list = raw == null
        ? <RecipeDraft>[]
        : ((jsonDecode(raw) as Map)['drafts'] as List)
              .map(
                (j) =>
                    RecipeDraft.fromJson(Map<String, dynamic>.from(j as Map)),
              )
              .toList();
    if (list.map((d) => d.id).toSet().length != list.length) {
      throw const FormatException('草稿 ID 重复，原文件已保留');
    }
    _drafts
      ..clear()
      ..addAll(list);
    _loaded = true;
    notifyListeners();
  }

  RecipeDraft createDraft() => RecipeDraft(id: communityId());
  Future<void> save(RecipeDraft d) {
    if (!_loaded) return Future.error(StateError('草稿尚未成功读取，禁止覆盖原存储'));
    d.updatedAt = DateTime.now().millisecondsSinceEpoch;
    final snapshot = RecipeDraft.fromJson(
      jsonDecode(jsonEncode(d.toJson())) as Map<String, dynamic>,
    );
    return _enqueue(() async {
      final next = [..._drafts.where((x) => x.id != snapshot.id), snapshot];
      await store.write(
        jsonEncode({
          'schemaVersion': 1,
          'drafts': next.map((x) => x.toJson()).toList(),
        }),
      );
      _drafts
        ..clear()
        ..addAll(next);
      notifyListeners();
    });
  }

  Future<void> delete(String id) => _enqueue(() async {
    if (!_loaded) throw StateError('草稿尚未成功读取');
    final next = _drafts.where((d) => d.id != id).toList();
    await store.write(
      jsonEncode({
        'schemaVersion': 1,
        'drafts': next.map((d) => d.toJson()).toList(),
      }),
    );
    _drafts
      ..clear()
      ..addAll(next);
    notifyListeners();
  });
  Future<void> _enqueue(Future<void> Function() fn) {
    final result = _tail.then((_) => fn());
    _tail = result.then<void>((_) {}, onError: (Object e, StackTrace s) {});
    return result;
  }

  Future<void> publish(RecipeDraft d) async {
    await save(d);
    if (auth.session != null) {
      throw const CommunityUnavailableLoggedIn();
    }
    throw const CommunityUnavailable();
  }
}
