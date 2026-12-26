import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/music_models.dart';
import '../services/music_api.dart';

class SearchSourceState {
  final List<Song> songs = [];
  bool loading = false;
  bool failed = false;
  bool hasMore = true;
  int page = 0;

  bool get completed => page > 0 || failed;
}

class AggregateSearchController extends ChangeNotifier {
  AggregateSearchController(this.api);
  final MusicApi api;
  final Map<SongSource, SearchSourceState> sources = {};
  String query = '';
  int _generation = 0;
  bool _disposed = false;
  static const pageSize = 30;
  bool get loading => sources.values.any((s) => s.loading);
  bool get failed => sources.values.any((s) => s.failed);
  bool get completed => sources.isNotEmpty && sources.values.every((s) => s.completed);
  bool get allEmpty => completed && sources.values.every((s) => s.songs.isEmpty);

  /// Keep platform identity: matching titles are not necessarily the same recording.
  List<Song> get songs {
    final lists = sources.values.map((s) => s.songs).toList();
    return [
      for (var i = 0; lists.any((s) => i < s.length); i++)
        for (final list in lists)
          if (i < list.length) list[i],
    ];
  }

  void clear() {
    _generation++;
    query = '';
    sources.clear();
    _notify();
  }

  Future<void> search(String text, {SongSource? only}) async {
    clear();
    query = text.trim();
    if (query.isEmpty) return;
    for (final source
        in only == null ? [SongSource.kugou, SongSource.netease] : [only]) {
      sources[source] = SearchSourceState();
    }
    await Future.wait(sources.keys.map(_loadSource).toList());
  }

  Future<void> retry(SongSource source) async {
    if (sources[source]?.failed != true) return;
    await _loadSource(source);
  }

  Future<void> _loadSource(SongSource source) async {
    final state = sources[source];
    if (state == null || state.loading || !state.hasMore) return;
    final generation = _generation;
    final keyword = query;
    const page = 1;
    state.loading = true;
    state.failed = false;
    _notify();
    try {
      final result =
          await (source == SongSource.kugou
                  ? api.searchSongs(keyword, page: page, pageSize: pageSize)
                  : api.searchNetEaseSongs(
                      keyword,
                      limit: pageSize,
                      offset: (page - 1) * pageSize,
                    ))
              .timeout(const Duration(seconds: 25));
      if (!_current(generation)) return;
      final ids = state.songs.map((s) => '${s.source.name}:${s.hash}').toSet();
      final fresh = result
          .where((s) => ids.add('${s.source.name}:${s.hash}'))
          .toList();
      state.songs.addAll(fresh.take(pageSize));
      state.page = page;
      state.hasMore = false;
    } catch (_) {
      if (_current(generation)) state.failed = true;
    } finally {
      if (_current(generation)) {
        state.loading = false;
        _notify();
      }
    }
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
