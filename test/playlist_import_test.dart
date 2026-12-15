import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kgka_music_hl/controllers/auth_controller.dart';
import 'package:kgka_music_hl/core/api_client.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/cache_service.dart';
import 'package:kgka_music_hl/services/music_api.dart';
import 'package:kgka_music_hl/services/playlist_import_service.dart';
import 'package:kgka_music_hl/services/playlist_song_matcher.dart';
import 'package:kgka_music_hl/services/qq_playlist_service.dart';
import 'package:kgka_music_hl/ui/widgets/import_playlist_sheet.dart';

http.Response qqPage(List<Map<String, Object>> songs, {int total = 1}) =>
    http.Response(
      jsonEncode({
        'code': 0,
        'req_0': {
          'code': 0,
          'data': {
            'code': 0,
            'dirinfo': {'title': '测试歌单', 'songnum': total},
            'songlist': songs,
          },
        },
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, Object> qqSong(String id, String artist) => {
  'mid': id,
  'name': '同名歌曲',
  'interval': 180,
  'singer': [
    {'name': artist},
  ],
};

const candidate = Song(
  id: '1',
  hash: 'HASH',
  title: '同名歌曲',
  artist: '歌手甲',
  duration: Duration(seconds: 180),
);
const sourceTrack = ExternalPlaylistTrack(
  title: '同名歌曲',
  artist: '歌手甲',
  duration: Duration(seconds: 180),
);

class ImportApi extends MusicApi {
  ImportApi() : super(ApiClient());
  List<Song> candidates = [candidate];
  final added = <Song>[];
  bool failAdd = false;
  final requestedListIds = <String>[];
  Future<List<Song>>? delayedSearch;
  Future<List<Song>> Function(String)? search;
  final queries = <String>[];
  @override
  Future<List<Song>> searchSongs(
    String keywords, {
    int page = 1,
    int pageSize = 30,
  }) async {
    queries.add(keywords);
    return search?.call(keywords) ?? delayedSearch ?? candidates;
  }

  @override
  Future<void> addSongsToPlaylist(String listId, List<Song> songs) async {
    if (failAdd) throw StateError('write failed');
    requestedListIds.add(listId);
    added.addAll(songs);
  }

  @override
  Future<List<Song>> playlistSongs(
    String id, {
    int page = 1,
    int pageSize = 80,
    bool fetchAll = false,
  }) async => List.of(added);
  @override
  Future<ExternalPlaylistParseResult> parseExternalPlaylist(
    String sourceText,
  ) async => const ExternalPlaylistParseResult(
    sourcePlatform: 'QQ音乐',
    playlistName: '测试歌单',
    songNames: ['同名歌曲'],
    tracks: [sourceTrack],
  );
}

class ImportAuth extends AuthController {
  ImportAuth(super.api, super.cacheService) {
    session = const LoginSession(token: 'test-only');
  }
  var refreshes = 0;
  @override
  Future<void> createPlaylist(String name, {bool private = false}) async {
    playlists = [
      PlaylistSummary(
        id: 'global-id',
        title: name,
        listId: 'local-id',
        sourceGlobalId: 'global-id',
        type: 0,
      ),
    ];
  }

  @override
  Future<void> refreshImportedPlaylist(PlaylistSummary playlist) async {
    refreshes++;
  }
}

void main() {
  test(
    'real QQ metadata preserves versions and resolves 11 of 14 missed songs',
    () async {
      final fixture =
          jsonDecode(
                File(
                  'test/fixtures/qq_import_matching.json',
                ).readAsStringSync(),
              )
              as List;
      final response = qqPage([
        for (final item in fixture)
          Map<String, Object>.from(item['source'] as Map),
      ], total: fixture.length);
      final client = MockClient((_) async => response);
      final parsed = await QqPlaylistService(
        client,
      ).load(Uri.parse('https://y.qq.com/n/ryqq/playlist/123'));
      expect(parsed.tracks.length, 14);
      var matches = 0;
      for (var i = 0; i < fixture.length; i++) {
        final item = fixture[i];
        final track = parsed.tracks[i];
        expect(track.title, item['source']['title']);
        expect(track.originalTitle, item['source']['name']);
        final songs = (item['results'] as List)
            .map((s) => Song.fromSearch(Map<String, dynamic>.from(s as Map)))
            .toList();
        final matched = PlaylistSongMatcher(track).match(songs);
        expect(matched?.hash, item['expectedHash'], reason: track.displayName);
        if (matched != null) matches++;
      }
      expect(matches, 11);
    },
  );

  test(
    'title fallback finds a duet after the full-credit query misses it',
    () async {
      final api = ImportApi()
        ..search = (query) async => query == '同名歌曲' ? [candidate] : [];
      expect(await PlaylistImportService(api).match(sourceTrack), candidate);
      expect(api.queries, ['歌手甲 同名歌曲', '同名歌曲']);
    },
  );

  test(
    'network errors remain failures unless another query finds a match',
    () async {
      final api = ImportApi()
        ..search = (query) async {
          if (query == '同名歌曲') return [candidate];
          throw const SocketException('offline');
        };
      expect(await PlaylistImportService(api).match(sourceTrack), candidate);
      api.search = (_) async => throw const SocketException('offline');
      final result = await PlaylistImportService(api).import(
        listId: '1',
        tracks: [sourceTrack],
        existingHashes: {},
        onProgress: (_) {},
        shouldCancel: () => false,
      );
      expect(result.failed, [sourceTrack.displayName]);
      expect(result.unmatched, isEmpty);
    },
  );

  test(
    'translation fallback requires album and duration and preserves recording versions',
    () {
      const track = ExternalPlaylistTrack(
        title: 'リセット (重启)',
        artist: '向井太一',
        albumName: 'リセット',
        duration: Duration(seconds: 249),
      );
      Song song(
        String title, {
        String album = 'リセット',
        int seconds = 249,
        String artist = '向井太一',
      }) => Song(
        id: title,
        hash: title,
        title: title,
        artist: artist,
        albumName: album,
        duration: Duration(seconds: seconds),
      );
      final matcher = PlaylistSongMatcher(track);
      expect(matcher.match([song('リセット (Reset)')])?.title, 'リセット (Reset)');
      expect(matcher.match([song('リセット (Reset)', album: '另一张专辑')]), isNull);
      expect(matcher.match([song('リセット (Reset)', seconds: 260)]), isNull);
      expect(matcher.match([song('リセット (Reset)', artist: '其他歌手')]), isNull);
      for (final version in [
        'Live',
        'Remix',
        '伴奏',
        '网友改编',
        'TV Size',
        'Acoustic',
        'DJ版',
        '片段',
        '粤语',
      ]) {
        expect(
          matcher.match([song('リセット ($version)')]),
          isNull,
          reason: version,
        );
      }
    },
  );

  test('cancelling an empty first search prevents fallback requests', () async {
    final search = Completer<List<Song>>();
    final api = ImportApi()..delayedSearch = search.future;
    var cancelled = false;
    final run = PlaylistImportService(api).import(
      listId: '1',
      tracks: [sourceTrack],
      existingHashes: {},
      onProgress: (_) {},
      shouldCancel: () => cancelled,
    );
    cancelled = true;
    search.complete([]);
    expect((await run).processed, 0);
    expect(api.queries.length, 1);
    expect(api.added, isEmpty);
  });

  for (final outcome in ['add', 'duplicate', 'failure']) {
    testWidgets('manual matching confirms selection and handles $outcome', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 1920);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const manual = Song(
        id: 'manual',
        title: '歌曲的另一个译名',
        artist: '歌手甲',
        hash: 'MANUAL',
        albumName: '专辑名称',
        duration: Duration(seconds: 180),
      );
      final api = ImportApi()..candidates = [manual];
      if (outcome == 'duplicate') api.added.add(manual);
      if (outcome == 'failure') api.failAdd = true;
      final auth = ImportAuth(api, CacheService());
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ImportPlaylistSheet(api: api, auth: auth),
          ),
        ),
      );
      await tester.enterText(
        find.byType(TextField),
        'https://y.qq.com/n/ryqq/playlist/123',
      );
      await tester.tap(find.text('解析歌单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始导入'));
      await tester.pumpAndSettle();
      expect(find.text('新增 0 · 已存在 0 · 未匹配 1 · 失败 0'), findsOneWidget);
      await tester.tap(find.text('未匹配的歌曲（可手动选择）'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('选择匹配'));
      await tester.tap(find.text('选择匹配'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(manual.title));
      await tester.pumpAndSettle();
      expect(find.text('确认歌曲版本'), findsOneWidget);
      expect(api.requestedListIds, isEmpty);
      await tester.tap(find.text('返回选择'));
      await tester.pumpAndSettle();
      expect(api.requestedListIds, isEmpty);
      await tester.tap(find.text(manual.title));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认添加'));
      await tester.pumpAndSettle();
      if (outcome == 'failure') {
        expect(find.text('新增 0 · 已存在 0 · 未匹配 1 · 失败 0'), findsOneWidget);
        expect(find.textContaining('补充导入未完成'), findsOneWidget);
        expect(api.added, isEmpty);
      } else {
        expect(
          find.text(
            outcome == 'add'
                ? '新增 1 · 已存在 0 · 未匹配 0 · 失败 0'
                : '新增 0 · 已存在 1 · 未匹配 0 · 失败 0',
          ),
          findsOneWidget,
        );
        expect(api.added.length, 1);
        expect(api.requestedListIds, outcome == 'add' ? ['local-id'] : isEmpty);
      }
      expect(tester.takeException(), isNull);
    });
  }

  test(
    'QQ links in share text and Markdown are recognized, unrelated hosts excluded',
    () {
      expect(
        QqPlaylistService.shareUri(
          '[分享](https://c6.y.qq.com/base/fcgi-bin/u?__=abc)',
        )?.query,
        '__=abc',
      );
      expect(
        QqPlaylistService.shareUri(
          'https://y.qq.com.evil.example/playlist/123',
        ),
        isNull,
      );
      expect(
        QqPlaylistService.shareUri('https://music.163.com/playlist?id=123'),
        isNull,
      );
    },
  );

  test(
    'short link redirect resolves playlist ID before requesting a webpage',
    () async {
      final hosts = <String>[];
      final client = MockClient((request) async {
        hosts.add(request.url.host);
        expect(request.headers.containsKey('X-Kg-Session-Id'), false);
        if (request.url.host == 'c6.y.qq.com') {
          return http.Response(
            '',
            302,
            headers: {
              'location':
                  'https://i.y.qq.com/n2/m/share/details/taoge.html?id=123&openinqqmusic=1',
            },
          );
        }
        final payload = jsonDecode(request.url.queryParameters['data']!);
        expect(payload['req_0']['param']['disstid'], 123);
        return qqPage([qqSong('one', '歌手甲')]);
      });
      final result = await QqPlaylistService(
        client,
      ).load(Uri.parse('https://c6.y.qq.com/base/fcgi-bin/u?__=abc'));
      expect(hosts, ['c6.y.qq.com', 'u.y.qq.com']);
      expect(result.importTracks.single.artist, '歌手甲');
      expect(result.importTracks.single.duration, const Duration(seconds: 180));
    },
  );

  test('pagination retains same-title songs by different singers', () async {
    final offsets = <int>[];
    final client = MockClient((request) async {
      final offset =
          jsonDecode(
                request.url.queryParameters['data']!,
              )['req_0']['param']['song_begin']
              as int;
      offsets.add(offset);
      return offset == 0
          ? qqPage([qqSong('one', '歌手甲'), qqSong('two', '歌手乙')], total: 3)
          : qqPage([qqSong('three', '歌手丙')], total: 3);
    });
    final result = await QqPlaylistService(
      client,
    ).load(Uri.parse('https://y.qq.com/n/ryqq_v2/playlist/123'));
    expect(offsets, [0, 2]);
    expect(result.importTracks.length, 3);
    expect(result.songNames.toSet().length, 1);
  });

  test('private or unavailable playlist produces a useful error', () async {
    final client = MockClient(
      (_) async => http.Response('{"code":0,"req_0":{"code":1000}}', 200),
    );
    await expectLater(
      QqPlaylistService(
        client,
      ).load(Uri.parse('https://y.qq.com/n/ryqq/playlist/123')),
      throwsA(isA<FormatException>()),
    );
  });

  test('external redirects are rejected', () async {
    var calls = 0;
    final client = MockClient((_) async {
      calls++;
      return http.Response(
        '',
        302,
        headers: {'location': 'https://example.com/playlist/123'},
      );
    });
    await expectLater(
      QqPlaylistService(
        client,
      ).load(Uri.parse('https://c6.y.qq.com/base/fcgi-bin/u?__=abc')),
      throwsA(isA<FormatException>()),
    );
    expect(calls, 1);
  });

  test('pagination stops if QQ repeats a page', () async {
    final client = MockClient(
      (_) async => qqPage([qqSong('one', '歌手甲')], total: 10),
    );
    await expectLater(
      QqPlaylistService(
        client,
      ).load(Uri.parse('https://y.qq.com/n/ryqq/playlist/123')),
      throwsA(isA<FormatException>()),
    );
  });

  test(
    'unavailable tracks keep the original total so the UI can disclose the difference',
    () async {
      var calls = 0;
      final client = MockClient(
        (_) async =>
            qqPage(calls++ == 0 ? [qqSong('one', '歌手甲')] : [], total: 2),
      );
      final result = await QqPlaylistService(
        client,
      ).load(Uri.parse('https://y.qq.com/n/ryqq/playlist/123'));
      expect(result.tracks.length, 1);
      expect(result.totalSongCount, 2);
    },
  );

  test(
    'matching rejects a cover, live version and different duration',
    () async {
      final api = ImportApi()
        ..candidates = [
          const Song(
            id: 'cover',
            hash: 'C',
            title: '同名歌曲',
            artist: '歌手乙',
            duration: Duration(seconds: 180),
          ),
          const Song(
            id: 'live',
            hash: 'L',
            title: '同名歌曲 (Live)',
            artist: '歌手甲',
            duration: Duration(seconds: 180),
          ),
          const Song(
            id: 'long',
            hash: 'D',
            title: '同名歌曲',
            artist: '歌手甲',
            duration: Duration(seconds: 250),
          ),
          candidate,
        ];
      expect(await PlaylistImportService(api).match(sourceTrack), candidate);
      api.candidates.removeLast();
      expect(await PlaylistImportService(api).match(sourceTrack), isNull);
    },
  );

  test(
    'legacy title-only imports do not take an unrelated first result',
    () async {
      final api = ImportApi();
      expect(
        await PlaylistImportService(
          api,
        ).match(const ExternalPlaylistTrack(title: '另一个歌名')),
        isNull,
      );
    },
  );

  test('duplicates in destination and source are skipped', () async {
    final api = ImportApi();
    final service = PlaylistImportService(api);
    var result = await service.import(
      listId: '1',
      tracks: [sourceTrack, sourceTrack],
      existingHashes: {},
      onProgress: (_) {},
      shouldCancel: () => false,
    );
    expect(result.added, 1);
    expect(result.duplicates, 1);
    expect(api.added.length, 1);
    result = await service.import(
      listId: '1',
      tracks: [sourceTrack],
      existingHashes: {'hash'},
      onProgress: (_) {},
      shouldCancel: () => false,
    );
    expect(result.added, 0);
    expect(result.duplicates, 1);
  });

  test(
    'failed writes are not reported as imported and do not stop later songs',
    () async {
      final api = ImportApi()..failAdd = true;
      final result = await PlaylistImportService(api).import(
        listId: '1',
        tracks: [sourceTrack, sourceTrack],
        existingHashes: {},
        onProgress: (_) {},
        shouldCancel: () => false,
      );
      expect(result.added, 0);
      expect(result.failed.length, 2);
      expect(result.processed, 2);
    },
  );

  test('cancel while searching prevents a subsequent write', () async {
    final search = Completer<List<Song>>();
    final api = ImportApi()..delayedSearch = search.future;
    var cancelled = false;
    final run = PlaylistImportService(api).import(
      listId: '1',
      tracks: [sourceTrack],
      existingHashes: {},
      onProgress: (_) {},
      shouldCancel: () => cancelled,
    );
    cancelled = true;
    search.complete([candidate]);
    final result = await run;
    expect(api.added, isEmpty);
    expect(result.processed, 0);
  });

  test('HTTP 200 business failure does not count as successful add', () async {
    final client = ApiClient(
      client: MockClient(
        (_) async => http.Response('{"status":0,"msg":"failed"}', 200),
      ),
    );
    addTearDown(client.close);
    await expectLater(
      MusicApi(client).addSongsToPlaylist('1', [candidate]),
      throwsA(isA<ApiException>()),
    );
  });

  testWidgets('import panel offers a new playlist when the library is empty', (
    tester,
  ) async {
    final api = ImportApi();
    final auth = AuthController(api, CacheService());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportPlaylistSheet(api: api, auth: auth),
        ),
      ),
    );
    await tester.enterText(
      find.byType(TextField),
      'https://y.qq.com/n/ryqq/playlist/123',
    );
    await tester.tap(find.text('解析歌单'));
    await tester.pumpAndSettle();
    expect(find.text('新建歌单'), findsOneWidget);
    expect(find.text('新歌单名称'), findsOneWidget);
    expect(find.text('开始导入'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'new playlist flow writes the selected list ID and displays completion',
    (tester) async {
      final api = ImportApi();
      final auth = ImportAuth(api, CacheService());
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ImportPlaylistSheet(api: api, auth: auth),
          ),
        ),
      );
      await tester.enterText(
        find.byType(TextField),
        'https://y.qq.com/n/ryqq/playlist/123',
      );
      await tester.tap(find.text('解析歌单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始导入'));
      await tester.pumpAndSettle();
      expect(api.requestedListIds, ['local-id']);
      expect(auth.refreshes, 1);
      expect(find.text('导入完成：1/1 首'), findsOneWidget);
      expect(find.text('新增 1 · 已存在 0 · 未匹配 0 · 失败 0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
