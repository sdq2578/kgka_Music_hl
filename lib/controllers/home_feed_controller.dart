import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/music_models.dart';
import '../services/cache_service.dart';
import '../services/music_api.dart';

enum HomeModule {
  daily('每日推荐'),
  playlists('推荐歌单'),
  albums('专辑精选'),
  topSongs('新歌速递'),
  topAlbums('新碟上架'),
  recommendedSongCards('推荐歌曲'),
  fm('猜你喜欢');

  const HomeModule(this.label);
  final String label;
}

enum HomeRefreshResult { updated, unchanged, failed, superseded }

class HomeModuleState {
  bool loading = false;
  bool failed = false;
  bool cached = false;
  DateTime? updatedAt;
}

/// Each account and module owns its cache and request generation.
class HomeFeedController extends ChangeNotifier {
  static const batchSize = 15;
  HomeFeedController(this.api, this.cache, {Random? random})
    : _random = random ?? Random();
  final MusicApi api;
  final CacheService cache;
  final Random _random;
  final Map<HomeModule, HomeModuleState> states = {};
  final Map<String, dynamic> payload = {};
  final Map<HomeModule, int> _requests = {};
  final Set<String> _seen = {};
  List<Song> batch = const [];
  String batchMessage = '';
  bool changingBatch = false;
  bool _loggedIn = false;
  bool _cacheEnabled = true;
  bool _disposed = false;
  int _generation = 0;
  String _scope = 'guest';
  int get generation => _generation;
  bool get refreshing => states.values.any((s) => s.loading);
  String get cachePrefix => 'cache_home_v2_$_scope';

  Future<void> setAccount(String? userId, {bool authenticated = false}) async {
    final generation = ++_generation;
    final identified = userId?.isNotEmpty == true;
    _loggedIn = authenticated || identified;
    _cacheEnabled = !_loggedIn || identified;
    _scope = identified
        ? 'user_${Uri.encodeComponent(userId!)}'
        : _loggedIn
        ? 'unresolved_$generation'
        : 'guest';
    payload.clear();
    states.clear();
    _requests.clear();
    _seen.clear();
    batch = const [];
    batchMessage = '';
    changingBatch = false;
    _notify();
    final prefix = cachePrefix;
    try {
      final seen = _cacheEnabled
          ? await cache.read('${prefix}_seen', decode: (j) => j)
          : null;
      if (!_current(generation)) return;
      _seen.addAll(
        (seen?.data['ids'] as List? ?? const []).whereType<String>(),
      );
    } catch (_) {
      /* Cache failure must not prevent online loading. */
    }
    if (!_current(generation)) return;
    await Future.wait([
      for (final module in HomeModule.values)
        if (module != HomeModule.fm || _loggedIn)
          refreshModule(module, restore: true),
    ]);
    if (_current(generation) && batch.isEmpty) _selectBatch();
  }

  Future<void> refresh() async {
    await Future.wait([
      for (final module in HomeModule.values)
        if (module != HomeModule.fm || _loggedIn) refreshModule(module),
    ]);
    if (!_disposed && batch.isEmpty) _selectBatch();
  }

  Future<HomeRefreshResult> refreshModule(
    HomeModule module, {
    bool restore = false,
  }) async {
    final generation = _generation;
    final request = (_requests[module] ?? 0) + 1;
    _requests[module] = request;
    final key = '${cachePrefix}_${module.name}';
    final state = states.putIfAbsent(module, HomeModuleState.new);
    state.loading = true;
    state.failed = false;
    _notify();
    bool current() => _current(generation) && _requests[module] == request;
    var result = HomeRefreshResult.failed;
    try {
      if (restore && _cacheEnabled) {
        try {
          final cached = await cache.read(key, decode: (j) => j);
          if (!current()) return HomeRefreshResult.superseded;
          if (cached != null) {
            payload[module.name] = cached.data['value'];
            state.cached = true;
            state.updatedAt = DateTime.tryParse(cached.data['updatedAt'] ?? '');
            _notify();
          }
        } catch (_) {
          /* Ignore unreadable cache. */
        }
      }
      if (!current()) return HomeRefreshResult.superseded;
      final previous = payload[module.name];
      final value = await _fetch(module).timeout(const Duration(seconds: 25));
      if (!current()) return HomeRefreshResult.superseded;
      result = _sameContent(module, previous, value)
          ? HomeRefreshResult.unchanged
          : HomeRefreshResult.updated;
      payload[module.name] = value;
      state.cached = false;
      state.updatedAt = DateTime.now();
      state.loading = false;
      _notify();
      try {
        if (_cacheEnabled) {
          await cache.write(key, {
            'value': value,
            'updatedAt': state.updatedAt!.toIso8601String(),
          });
        }
      } catch (_) {
        /* Fresh results remain usable if disk writes fail. */
      }
    } catch (_) {
      if (current()) state.failed = true;
    } finally {
      if (current()) {
        state.loading = false;
        if (batch.isEmpty ||
            (batch.length < batchSize && candidates.length > batch.length)) {
          _selectBatch();
        }
        _notify();
      }
    }
    return current() ? result : HomeRefreshResult.superseded;
  }

  bool _sameContent(HomeModule module, dynamic before, dynamic after) {
    if (before == null) return false;
    if (module == HomeModule.daily) {
      // Recommendation metadata may change even when every song stays the same.
      List<String> ids(dynamic value) => DailyRecommend.fromCache(
        Map<String, dynamic>.from(value as Map),
      ).songs.map(_identity).toList();
      return listEquals(ids(before), ids(after));
    }
    if (module == HomeModule.fm) {
      return listEquals(
        _songs(before).map(_identity).toList(),
        _songs(after).map(_identity).toList(),
      );
    }
    return jsonEncode(before) == jsonEncode(after);
  }

  Future<dynamic> _fetch(HomeModule module) async {
    switch (module) {
      case HomeModule.daily:
        return (await api.dailyRecommend()).toCache();
      case HomeModule.playlists:
        return (await api.recommendedPlaylists())
            .map((v) => v.toCache())
            .toList();
      case HomeModule.albums:
        return (await api.albumShop()).map((v) => v.toCache()).toList();
      case HomeModule.topSongs:
        return (await api.topSongs()).map((v) => v.toCache()).toList();
      case HomeModule.topAlbums:
        return (await api.topAlbums(pageSize: 10))
            .map(
              (v) => {
                'albumid': v.id,
                'albumname': v.name,
                'singername': v.singerName,
                'imgurl': v.coverUrl,
                'publishtime': v.publishTime,
                'songcount': v.songCount,
              },
            )
            .toList();
      case HomeModule.recommendedSongCards:
        return (await api.recommendedSongCards())
            .map((v) => v.toCache())
            .toList();
      case HomeModule.fm:
        return (await api.personalFm()).map((v) => v.toCache()).toList();
    }
  }

  List<Song> get fmSongs => _songs(payload['fm']);
  List<Song> _songs(dynamic raw) => (raw is List ? raw : const [])
      .whereType<Map<String, dynamic>>()
      .map(Song.fromCache)
      .toList();
  String _identity(Song s) => '${s.source.name}:${s.hash.toLowerCase()}';
  List<Song> get candidates {
    final daily = payload['daily'];
    final cards = payload['recommendedSongCards'];
    final songs = <Song>[
      ..._songs(daily is Map ? daily['songs'] : null),
      ..._songs(payload['topSongs']),
      ...fmSongs,
      if (cards is List)
        for (final card in cards.whereType<Map>()) ..._songs(card['songs']),
    ];
    final unique = <String, Song>{};
    for (final song in songs) {
      if (song.hash.isNotEmpty) unique.putIfAbsent(_identity(song), () => song);
    }
    return unique.values.take(240).toList();
  }

  Future<void> nextBatch() async {
    if (changingBatch) return;
    final generation = _generation;
    changingBatch = true;
    _notify();
    try {
      if (_loggedIn &&
          candidates.where((s) => !_seen.contains(_identity(s))).length <
              batchSize) {
        await refreshModule(HomeModule.fm);
      } else if (candidates.isEmpty) {
        await refresh();
      }
      if (_current(generation)) _selectBatch();
    } finally {
      if (_current(generation)) {
        changingBatch = false;
        _notify();
      }
    }
  }

  void _selectBatch() {
    final pool = candidates;
    final previous = batch.map(_identity).toSet();
    final fresh = pool.where((s) => !_seen.contains(_identity(s))).toList()
      ..shuffle(_random);
    final older =
        pool
            .where(
              (s) =>
                  _seen.contains(_identity(s)) &&
                  !previous.contains(_identity(s)),
            )
            .toList()
          ..shuffle(_random);
    final repeated = pool.where((s) => previous.contains(_identity(s))).toList()
      ..shuffle(_random);
    final selected = <Song>[];
    final ids = <String>{};
    for (final song in [...fresh, ...older, ...repeated]) {
      if (ids.add(_identity(song))) selected.add(song);
      if (selected.length == batchSize) break;
    }
    batch = selected;
    _seen.addAll(ids);
    while (_seen.length > 500) {
      _seen.remove(_seen.first);
    }
    batchMessage = batch.isEmpty
        ? '暂无候选歌曲，可重试换一批'
        : ids.any(previous.contains)
        ? '候选歌曲较少，本批包含已展示歌曲'
        : fresh.length < batch.length
        ? '已浏览部分候选，本批含此前推荐'
        : '优先展示尚未浏览的歌曲';
    final key = '${cachePrefix}_seen';
    if (_cacheEnabled) {
      unawaited(
        cache.write(key, {'ids': _seen.toList()}).catchError((Object _) {}),
      );
    }
    _notify();
  }

  bool _current(int generation) => !_disposed && generation == _generation;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }
}
