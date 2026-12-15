import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/music_models.dart';
import 'cache_service.dart';
import 'music_api.dart';

/// Artwork is local presentation only; never changes the remote playlist.
class PlaylistCoverService {
  PlaylistCoverService(
    this.api,
    this.cache, {
    this.currentAccount,
    this.coverDirectory,
  });
  final MusicApi api;
  final CacheService cache;
  final String? Function()? currentAccount;
  final Future<Directory> Function()? coverDirectory;
  final _pending = <String, Future<String?>>{};
  final _revisions = <String, int>{};
  final _waiters = Queue<Completer<void>>();
  int _active = 0;
  static const ttl = Duration(minutes: 30);

  String _customKey(String account, String id) =>
      'playlist_custom_cover_v1_${Uri.encodeComponent(account)}_${Uri.encodeComponent(id)}';

  Future<Directory> _directory() async => coverDirectory != null
      ? coverDirectory!()
      : Directory(
          '${(await getApplicationSupportDirectory()).path}/playlist_covers',
        );

  Future<String?> customCover(String account, String id) async {
    final prefs = await SharedPreferences.getInstance();
    final name = prefs.getString(_customKey(account, id));
    if (name == null || name.contains('/') || name.contains('\\')) return null;
    final file = File('${(await _directory()).path}/$name');
    return await file.exists() ? file.uri.toString() : null;
  }

  /// Keep personal images outside the disposable API cache. Reset only deletes
  /// the app-owned copy, never the original photo selected by the user.
  Future<void> setCustomCover(
    String account,
    String id,
    String? sourcePath,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _customKey(account, id);
    final previous = prefs.getString(key);
    final directory = await _directory();
    if (sourcePath == null) {
      await prefs.remove(key);
    } else {
      await directory.create(recursive: true);
      final name =
          '${base64Url.encode(utf8.encode('$account:$id'))}_${DateTime.now().microsecondsSinceEpoch}.image';
      final copy = await File(sourcePath).copy('${directory.path}/$name');
      if (!await prefs.setString(key, name)) {
        await copy.delete();
        throw StateError('无法保存歌单封面');
      }
    }
    await invalidate(account, id);
    if (previous != null &&
        !previous.contains('/') &&
        !previous.contains('\\')) {
      final old = File('${directory.path}/$previous');
      try {
        if (await old.exists()) await old.delete();
      } catch (_) {
        /* A displayed image can remain open temporarily on Windows. */
      }
    }
  }

  String _key(String account, String id) =>
      'cache_user_playlist_cover_${Uri.encodeComponent(account)}_${Uri.encodeComponent(id)}';

  Future<void> invalidate(String account, String id) async {
    final key = _key(account, id);
    _revisions[key] = (_revisions[key] ?? 0) + 1;
    _pending.remove(key);
    await cache.remove(key);
  }

  Future<String?> resolve(String account, PlaylistSummary playlist) {
    if (account.isEmpty ||
        !(playlist.isCreatedPlaylist || playlist.isLikedPlaylist)) {
      return Future.value(playlist.coverUrl);
    }
    final key = _key(account, playlist.id);
    return _pending.putIfAbsent(key, () {
      final revision = _revisions[key] ?? 0;
      return _resolve(account, key, playlist, revision).whenComplete(() {
        if ((_revisions[key] ?? 0) == revision) _pending.remove(key);
      });
    });
  }

  Future<String?> _resolve(
    String account,
    String key,
    PlaylistSummary playlist,
    int revision,
  ) async {
    final custom = await customCover(account, playlist.id);
    if (custom != null) return custom;
    final cached = await cache.read<Map<String, dynamic>>(
      key,
      decode: (json) => json,
      ttl: ttl,
    );
    final fallback = asString(cached?.data['url']) ?? playlist.coverUrl;
    if (cached != null &&
        !cached.isStale &&
        cached.data['count'] == playlist.songCount) {
      return fallback;
    }
    if (_active >= 3) {
      final waiter = Completer<void>();
      _waiters.add(waiter);
      await waiter.future;
    } else {
      _active++;
    }
    try {
      if ((_revisions[key] ?? 0) != revision ||
          (currentAccount != null && currentAccount!() != account)) {
        return fallback;
      }
      final url = playlist.songCount == 0
          ? null
          : await api.latestPlaylistCover(playlist.id);
      if ((_revisions[key] ?? 0) == revision &&
          (currentAccount == null || currentAccount!() == account)) {
        await cache.write(key, {'url': url, 'count': playlist.songCount});
      }
      return await customCover(account, playlist.id) ??
          url ??
          playlist.coverUrl;
    } catch (_) {
      // Keep working offline and retry on the next visit rather than caching failures.
      return fallback;
    } finally {
      if (_waiters.isEmpty) {
        _active--;
      } else {
        _waiters.removeFirst().complete();
      }
    }
  }
}
