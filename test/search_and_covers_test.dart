import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kgka_music_hl/controllers/aggregate_search_controller.dart';
import 'package:kgka_music_hl/controllers/theme_controller.dart';
import 'package:kgka_music_hl/core/api_client.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/cache_service.dart';
import 'package:kgka_music_hl/services/music_api.dart';
import 'package:kgka_music_hl/services/playlist_cover_service.dart';
import 'package:kgka_music_hl/ui/pages/search_page.dart';
import 'package:kgka_music_hl/ui/widgets/playlist_artwork.dart';
import 'package:kgka_music_hl/ui/widgets/artwork.dart';
import 'package:kgka_music_hl/ui/widgets/song_action_sheets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'enhancements_test.dart' as fixtures;
import 'ui_refinement_test.dart' as ui;

PlaylistSummary list(String id, {int count = 10}) => PlaylistSummary(
  id: id,
  title: id,
  sourceGlobalId: id,
  listId: '1',
  type: 0,
  songCount: count,
);

class CoverApi extends MusicApi {
  CoverApi(super.client);
  int calls = 0;
  Future<String?> Function(String) lookup = (_) async =>
      'https://cover.test/new.jpg';
  @override
  Future<String?> latestPlaylistCover(String id) {
    calls++;
    return lookup(id);
  }
}

class SuggestApi extends fixtures.SearchApi {
  SuggestApi(super.client);
  final queries = <String>[];
  Future<List<String>> Function(String) suggest = (_) async => [
    'city of stars',
  ];
  @override
  Future<List<String>> searchSuggest(String keywords) {
    queries.add(keywords);
    return suggest(keywords);
  }
}

void main() {
  setUpAll(() async {
    if (const String.fromEnvironment('UI_PREVIEW_DIRECTORY').isEmpty) return;
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final item in {
      'UiPreview': 'C:/Windows/Fonts/msyh.ttc',
      'MaterialIcons':
          'K:/.tools/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    }.entries) {
      final loader = FontLoader(item.key);
      loader.addFont(File(item.value).readAsBytes().then(ByteData.sublistView));
      await loader.load();
    }
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final theme = ThemeController();
    addTearDown(theme.dispose);
  });

  test(
    'live suggestion response and legacy format retain ordered unique music keywords',
    () async {
      final client = ApiClient(
        client: MockClient(
          (request) async => http.Response(
            jsonEncode({
              'status': 1,
              'data': [
                {
                  'LableName': '',
                  'RecordDatas': [
                    {'HintInfo': 'city of stars'},
                    {'HintInfo': 'City Of Stars'},
                    {'HintInfo': 'city of light'},
                  ],
                },
                {
                  'LableName': 'MV',
                  'RecordDatas': [
                    {'HintInfo': 'unrelated video'},
                  ],
                },
                {
                  'LableName': '专辑',
                  'RecordDatas': [
                    {'HintInfo': 'unrelated album'},
                  ],
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ),
        ),
      );
      addTearDown(client.close);
      expect(await MusicApi(client).searchSuggest('city of'), [
        'city of stars',
        'city of light',
      ]);
      expect(
        MusicApi.parseSearchSuggestions({
          'music': [
            {'keyword': '晴天'},
            {'keyword': ''},
          ],
        }),
        ['晴天'],
      );
    },
  );

  test(
    'search takes at most thirty unique songs per source and retry cannot paginate success',
    () async {
      final client = ApiClient();
      addTearDown(client.close);
      final api = fixtures.SearchApi(client);
      var calls = 0;
      api.kugou = (_, page) async {
        calls++;
        expect(page, 1);
        return List.generate(45, (i) => fixtures.track('$i'));
      };
      api.netease = (_, offset) async {
        calls++;
        expect(offset, 0);
        return List.generate(
          45,
          (i) => fixtures.track('$i', SongSource.netease),
        );
      };
      final search = AggregateSearchController(api);
      addTearDown(search.dispose);
      await search.search('precise');
      expect(search.songs, hasLength(60));
      expect(
        search.sources.values.every((state) => state.songs.length == 30),
        isTrue,
      );
      await search.retry(SongSource.kugou);
      expect(calls, 2);
    },
  );

  testWidgets(
    'typing produces selectable completions and successful search hides count and load-more rows',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final client = ApiClient();
      final api = SuggestApi(client);
      final auth = fixtures.FeedAuth(api, CacheService());
      final player = fixtures.FeedPlayer();
      String? submitted;
      api.kugou = (q, _) async {
        submitted = q;
        return [fixtures.track('song')];
      };
      api.netease = (_, _) async => [];
      await tester.pumpWidget(
        ui.preview(SearchPage(api: api, auth: auth, player: player)),
      );
      await tester.enterText(find.byType(TextField), 'city of');
      await tester.pump(const Duration(milliseconds: 299));
      expect(api.queries, isEmpty);
      await tester.pump(const Duration(milliseconds: 2));
      await tester.pump();
      expect(find.text('city of stars'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      await ui.capture(tester, 'search-suggestions');
      await tester.tap(find.text('city of stars'));
      await tester.pumpAndSettle();
      expect(submitted, 'city of stars');
      expect(find.textContaining('加载更多'), findsNothing);
      expect(find.textContaining('首 ·'), findsNothing);
      expect(find.text('歌曲song'), findsOneWidget);
      await ui.capture(tester, 'search-results');
      await tester.pumpWidget(const SizedBox.shrink());
      auth.dispose();
      player.dispose();
      client.close();
    },
  );

  testWidgets(
    'old suggestions cannot return after query change, clear or submit; errors allow manual search',
    (tester) async {
      final client = ApiClient();
      final api = SuggestApi(client);
      final auth = fixtures.FeedAuth(api, CacheService());
      final player = fixtures.FeedPlayer();
      final old = Completer<List<String>>();
      api.suggest = (q) =>
          q == 'old' ? old.future : Future.value(['new completion']);
      api.kugou = (_, _) async => [];
      api.netease = (_, _) async => [];
      await tester.pumpWidget(
        MaterialApp(
          home: SearchPage(api: api, auth: auth, player: player),
        ),
      );
      await tester.enterText(find.byType(TextField), 'old');
      await tester.pump(const Duration(milliseconds: 310));
      await tester.enterText(find.byType(TextField), 'new');
      await tester.pump(const Duration(milliseconds: 310));
      await tester.pump();
      old.complete(['old completion']);
      await tester.pump();
      expect(find.text('old completion'), findsNothing);
      expect(find.text('new completion'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      expect(find.text('new completion'), findsNothing);
      final submitted = Completer<List<String>>();
      api.suggest = (_) => submitted.future;
      await tester.enterText(find.byType(TextField), 'submitted');
      await tester.pump(const Duration(milliseconds: 310));
      await tester.testTextInput.receiveAction(TextInputAction.search);
      submitted.complete(['late completion']);
      await tester.pumpAndSettle();
      expect(find.text('late completion'), findsNothing);
      api.suggest = (_) async => throw StateError('offline');
      await tester.enterText(find.byType(TextField), 'offline');
      await tester.pump(const Duration(milliseconds: 310));
      await tester.pump();
      expect(find.text('联想暂不可用，可直接搜索'), findsOneWidget);
      expect(find.text('搜索「offline」'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      auth.dispose();
      player.dispose();
      client.close();
    },
  );

  test(
    'cover selects newest collection time across pages rather than first song or release date',
    () async {
      final pages = <String>[];
      final client = ApiClient(
        client: MockClient((request) async {
          final page = request.url.queryParameters['page']!;
          pages.add(page);
          return http.Response(
            jsonEncode({
              'count': 202,
              'songs': page == '1'
                  ? List.generate(
                      200,
                      (i) => {
                        'fileid': i,
                        'hash': '$i',
                        'collecttime': 100,
                        'cover': 'https://cover.test/old.jpg',
                      },
                    )
                  : [
                      {
                        'fileid': 200,
                        'hash': 'new',
                        'collecttime': 300,
                        'publish_date': '1990-01-01',
                        'cover': 'https://cover.test/latest.jpg',
                      },
                      {
                        'fileid': 201,
                        'hash': 'old',
                        'collecttime': 200,
                        'publish_date': '2026-10-01',
                        'cover': 'https://cover.test/wrong.jpg',
                      },
                    ],
            }),
            200,
          );
        }),
      );
      addTearDown(client.close);
      expect(
        await MusicApi(client).latestPlaylistCover('playlist'),
        'https://cover.test/latest.jpg',
      );
      expect(pages, ['1', '2']);
    },
  );

  test(
    'cover handles tied import times, missing artwork and wrapped alternate cover field',
    () async {
      final client = ApiClient(
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'data': {
                'songs': [
                  {
                    'fileid': 1,
                    'hash': '1',
                    'collecttime': 100,
                    'cover': 'https://cover.test/old.jpg',
                  },
                  {
                    'fileid': 2,
                    'hash': '2',
                    'collecttime': 100,
                    'trans_param': {
                      'union_cover': 'https://cover.test/new.jpg',
                    },
                  },
                  {'fileid': 3, 'hash': '3', 'collecttime': 200},
                ],
              },
            }),
            200,
          ),
        ),
      );
      addTearDown(client.close);
      expect(
        await MusicApi(client).latestPlaylistCover('p'),
        'https://cover.test/new.jpg',
      );
    },
  );

  test(
    'cover cache deduplicates requests, survives restart and isolates accounts',
    () async {
      final client = ApiClient();
      addTearDown(client.close);
      final api = CoverApi(client);
      final cache = CacheService();
      final service = PlaylistCoverService(api, cache);
      final pending = Completer<String?>();
      api.lookup = (_) => pending.future;
      final a = service.resolve('A', list('p'));
      final b = service.resolve('A', list('p'));
      await fixtures.flush();
      expect(api.calls, 1);
      pending.complete('https://cover.test/A.jpg');
      expect(await a, await b);
      api.lookup = (_) async => 'https://cover.test/B.jpg';
      expect(
        await PlaylistCoverService(api, cache).resolve('A', list('p')),
        'https://cover.test/A.jpg',
      );
      expect(api.calls, 1);
      expect(await service.resolve('B', list('p')), 'https://cover.test/B.jpg');
      expect(api.calls, 2);
      await service.invalidate('A', 'p');
      expect(await service.resolve('A', list('p')), 'https://cover.test/B.jpg');
      expect(api.calls, 3);
    },
  );

  test(
    'imported user playlist custom cover overrides newest song artwork',
    () async {
      final client = ApiClient();
      addTearDown(client.close);
      final api = CoverApi(client);
      final cache = CacheService();
      final directory = await Directory.systemTemp.createTemp('ka-import-cover-');
      addTearDown(() => directory.delete(recursive: true));
      final source = await File('${directory.path}/qq.png').writeAsBytes([1, 2, 3]);
      final owned = Directory('${directory.path}/owned');
      final imported = PlaylistSummary(
        id: 'qq-imported',
        title: 'QQ导入歌单',
        coverUrl: 'https://cover.test/latest-song.jpg',
        songCount: 12,
        type: 0,
        source: 1,
        listId: '99',
      );
      final service = PlaylistCoverService(
        api,
        cache,
        coverDirectory: () async => owned,
      );
      await service.setCustomCover('A', imported.id, source.path);
      final resolved = await service.resolve('A', imported);
      expect(resolved, startsWith('file:'));
      expect(await File.fromUri(Uri.parse(resolved!)).readAsBytes(), [1, 2, 3]);
      expect(api.calls, 0);
    },
  );

  test(
    'cover refreshes changed counts, retains stale artwork offline, and leaves collected covers intact',
    () async {
      final client = ApiClient();
      addTearDown(client.close);
      final api = CoverApi(client);
      final service = PlaylistCoverService(api, CacheService());
      expect(
        await service.resolve('A', list('p')),
        'https://cover.test/new.jpg',
      );
      api.lookup = (_) async => throw StateError('offline');
      expect(
        await service.resolve('A', list('p', count: 11)),
        'https://cover.test/new.jpg',
      );
      expect(api.calls, 2);
      api.lookup = (_) async => 'https://cover.test/refreshed.jpg';
      expect(
        await service.resolve('A', list('p', count: 11)),
        'https://cover.test/refreshed.jpg',
      );
      final collected = PlaylistSummary(
        id: 'curated',
        title: 'curated',
        sourceGlobalId: 'curated',
        type: 1,
        coverUrl: 'https://cover.test/curated.jpg',
      );
      expect(await service.resolve('A', collected), collected.coverUrl);
      expect(api.calls, 3);
      expect(await service.resolve('A', list('p', count: 0)), isNull);
    },
  );

  test(
    'invalidated in-flight cover cannot overwrite newer imported artwork',
    () async {
      final client = ApiClient();
      addTearDown(client.close);
      final api = CoverApi(client);
      final service = PlaylistCoverService(api, CacheService());
      final old = Completer<String?>();
      api.lookup = (_) => old.future;
      final before = service.resolve('A', list('p'));
      await fixtures.flush();
      await service.invalidate('A', 'p');
      api.lookup = (_) async => 'https://cover.test/newer.jpg';
      await service.resolve('A', list('p'));
      old.complete('https://cover.test/old.jpg');
      await before;
      expect(
        await service.resolve('A', list('p')),
        'https://cover.test/newer.jpg',
      );
    },
  );

  test(
    'cover concurrency is bounded and queued account requests stop after account switch',
    () async {
      final client = ApiClient();
      addTearDown(client.close);
      final api = CoverApi(client);
      var account = 'A';
      final pending = Completer<String?>();
      api.lookup = (_) => pending.future;
      final service = PlaylistCoverService(
        api,
        CacheService(),
        currentAccount: () => account,
      );
      final requests = List.generate(
        8,
        (i) => service.resolve('A', list('$i')),
      );
      await fixtures.flush();
      expect(api.calls, 3);
      account = 'B';
      pending.complete('https://cover.test/A.jpg');
      await Future.wait(requests);
      expect(api.calls, 3);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getKeys().where(
          (key) => key.startsWith('cache_user_playlist_cover'),
        ),
        isEmpty,
      );
    },
  );

  testWidgets('playlist artwork rejects another account late response', (
    tester,
  ) async {
    final client = ApiClient();
    final api = CoverApi(client);
    final auth = fixtures.FeedAuth(api, CacheService())..activate('A');
    final old = Completer<String?>();
    api.lookup = (_) => old.future;
    await tester.pumpWidget(
      MaterialApp(
        home: PlaylistArtwork(auth: auth, playlist: list('p'), size: 44),
      ),
    );
    await tester.pump();
    api.lookup = (_) async => 'https://cover.test/B.jpg';
    auth.activate('B');
    await tester.pump();
    await tester.pump();
    old.complete('https://cover.test/A.jpg');
    await tester.pump();
    await tester.pump();
    expect(
      tester.widget<Artwork>(find.byType(Artwork)).url,
      'https://cover.test/B.jpg',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    auth.dispose();
    client.close();
  });

  testWidgets('add-to-playlist sheet uses the shared newest-song cover cache', (
    tester,
  ) async {
    final client = ApiClient();
    final api = CoverApi(client);
    final auth = fixtures.FeedAuth(api, CacheService())..activate('A');
    auth.playlists = [list('港乐')];
    await tester.runAsync(
      () => auth.playlistCovers.resolve('A', auth.playlists.single),
    );
    expect(api.calls, 1);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showAddToPlaylistSheet(
                context: context,
                auth: auth,
                song: fixtures.track('song'),
              ),
              child: const Text('添加'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('添加'));
    await tester.pumpAndSettle();
    expect(find.text('添加到歌单'), findsOneWidget);
    expect(
      tester.widget<Artwork>(find.byType(Artwork)).url,
      'https://cover.test/new.jpg',
    );
    expect(
      api.calls,
      1,
      reason: 'library and player sheet reuse the same resolved cover',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    auth.dispose();
    client.close();
  });
}
