import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kgka_music_hl/controllers/theme_controller.dart';
import 'package:kgka_music_hl/core/api_client.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/music_api.dart';
import 'package:kgka_music_hl/ui/app_theme.dart';
import 'package:kgka_music_hl/ui/pages/artist_detail_page.dart';
import 'package:kgka_music_hl/ui/pages/player_page.dart';

import 'player_page_test.dart' show PreviewPlayer, PreviewAuth;

const singer = ArtistRef(id: '722869', name: '毛不易');
const playing = Song(
  id: 'playing',
  hash: 'playing',
  title: '播放中的歌曲',
  artist: '毛不易',
  artists: [singer],
);
Song track(String id) => Song(id: id, hash: id, title: id, artist: singer.name);

class ArtistApi extends MusicApi {
  ArtistApi(this.client) : super(client);
  final ApiClient client;
  final requests = <({String id, String sort, int page})>[];
  final searches = <String>[];
  List<ArtistRef> artists = [singer];
  bool failMetadata = false;
  Future<List<Song>> Function(String, int)? load;

  @override
  Future<List<ArtistRef>> searchArtists(String keywords) async {
    searches.add(keywords);
    return artists;
  }

  @override
  Future<ArtistDetail> artistDetail(String id) async {
    if (failMetadata) throw Exception('头像请求失败');
    return ArtistDetail(id: id, name: singer.name);
  }

  @override
  Future<List<ArtistAlbum>> artistAlbums(
    String id, {
    int page = 1,
    int pageSize = 30,
  }) async {
    if (failMetadata) throw Exception('专辑请求失败');
    return [];
  }

  @override
  Future<List<Song>> artistAudios(
    String id, {
    int page = 1,
    int pageSize = 30,
    String sort = 'hot',
  }) async {
    requests.add((id: id, sort: sort, page: page));
    return load == null ? [track('$sort-歌曲')] : await load!(sort, page);
  }
}

class ArtistPlayer extends PreviewPlayer {
  ArtistPlayer(this._api, this._song);
  final MusicApi _api;
  final Song _song;
  @override
  MusicApi get api => _api;
  @override
  Song get currentSong => _song;
}

Future<({ArtistApi api, ArtistPlayer player})> mountArtist(
  WidgetTester tester, {
  bool playerPage = false,
  Song song = playing,
  void Function(ArtistApi)? configure,
}) async {
  await tester.binding.setSurfaceSize(const Size(393, 852));
  final theme = ThemeController();
  final client = ApiClient();
  final api = ArtistApi(client);
  configure?.call(api);
  final player = ArtistPlayer(api, song);
  final auth = PreviewAuth();
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    player.dispose();
    auth.dispose();
    client.close();
    theme.dispose();
    await tester.binding.setSurfaceSize(null);
  });
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: playerPage
          ? PlayerPage(player: player, auth: auth, onClose: () {})
          : ArtistDetailPage(
              api: api,
              auth: auth,
              artist: singer,
              player: player,
            ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  return (api: api, player: player);
}

Future<void> flush(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
  await tester.pump();
}

void main() {
  test(
    'artist API parses author search and sends server sort and page',
    () async {
      final client = ApiClient(
        client: MockClient((request) async {
          if (request.url.path == '/search/author') {
            expect(request.url.queryParameters['keywords'], '毛不易');
            return http.Response(
              jsonEncode([
                {'AuthorId': 722869, 'AuthorName': '毛不易', 'Avatar': ''},
                {'AuthorId': 0, 'AuthorName': '无效条目'},
              ]),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          expect(request.url.path, '/artist/audios');
          expect(request.url.queryParameters['sort'], 'new');
          expect(request.url.queryParameters['page'], '2');
          expect(request.url.queryParameters['id'], '722869');
          return http.Response('[]', 200);
        }),
      );
      addTearDown(client.close);
      final api = MusicApi(client);
      final artists = await api.searchArtists('毛不易');
      expect(artists.single.id, '722869');
      expect(artists.single.name, '毛不易');
      await api.artistAudios(artists.single.id, sort: 'new', page: 2);
    },
  );

  testWidgets(
    'fixed player artist link opens songs from cover and lyric pages',
    (tester) async {
      final state = await mountArtist(tester, playerPage: true);
      final link = find.byKey(const ValueKey('player-artist-link'));
      final top = tester.getTopLeft(link);
      await tester.tap(link);
      await flush(tester);
      expect(find.byType(ArtistDetailPage), findsOneWidget);
      expect(find.text('hot-歌曲'), findsOneWidget);
      Navigator.of(tester.element(find.byType(ArtistDetailPage))).pop();
      await flush(tester);
      await tester.drag(find.byType(PageView), const Offset(-350, 0));
      await flush(tester);
      expect(
        tester.widget<PageView>(find.byType(PageView)).controller!.page,
        1,
      );
      expect(tester.getTopLeft(link), top);
      await tester.tap(link);
      await flush(tester);
      expect(find.byType(ArtistDetailPage), findsOneWidget);
      await tester.tap(find.text('最新'));
      await flush(tester);
      expect(find.text('new-歌曲'), findsOneWidget);
      expect(state.player.currentSong, playing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('duet selects a singer and resolves external IDs by exact name', (
    tester,
  ) async {
    final state = await mountArtist(
      tester,
      playerPage: true,
      song: const Song(
        id: 'netease-song',
        hash: 'ne-song',
        title: '合唱',
        artist: '毛不易 / 歌手乙',
        source: SongSource.netease,
        artists: [
          ArtistRef(id: 'netease-1', name: '毛不易'),
          ArtistRef(id: 'netease-2', name: '歌手乙'),
        ],
      ),
      configure: (api) =>
          api.artists = [const ArtistRef(id: 'wrong', name: '毛不易的翻唱'), singer],
    );
    await tester.tap(find.byKey(const ValueKey('player-artist-link')));
    await flush(tester);
    expect(find.text('歌手乙'), findsOneWidget);
    await tester.tap(find.text('毛不易').last);
    await flush(tester);
    expect(state.api.searches, ['毛不易']);
    expect(state.api.requests.single.id, singer.id);
    expect(find.text('hot-歌曲'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'metadata failures do not block songs and sorting can retry errors',
    (tester) async {
      var attempts = 0;
      await mountArtist(
        tester,
        configure: (api) {
          api.failMetadata = true;
          api.load = (sort, page) async {
            if (sort == 'new' && attempts++ == 0) throw Exception('暂时无法加载');
            return [track('$sort-歌曲')];
          };
        },
      );
      expect(find.text('hot-歌曲'), findsOneWidget);
      await tester.tap(find.text('最新'));
      await flush(tester);
      expect(find.text('重试'), findsOneWidget);
      await tester.tap(find.text('重试'));
      await flush(tester);
      expect(find.text('new-歌曲'), findsOneWidget);
      expect(find.text('hot-歌曲'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'late pagination cannot append hot songs after switching to newest',
    (tester) async {
      final oldPage = Completer<List<Song>>();
      final newPage = Completer<List<Song>>();
      final state = await mountArtist(
        tester,
        configure: (api) {
          api.load = (sort, page) async {
            if (page == 1) return List.generate(30, (i) => track('$sort-$i'));
            return sort == 'hot' ? oldPage.future : newPage.future;
          };
        },
      );
      final scroll = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await flush(tester);
      expect(state.api.requests.last, (id: singer.id, sort: 'hot', page: 2));
      scroll.jumpTo(0);
      await flush(tester);
      await tester.tap(find.text('最新'));
      await flush(tester);
      oldPage.complete([track('old-page-result')]);
      await flush(tester);
      expect(find.text('old-page-result'), findsNothing);
      expect(find.text('new-0'), findsOneWidget);
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await flush(tester);
      expect(state.api.requests.last, (id: singer.id, sort: 'new', page: 2));
      newPage.complete([track('new-29'), track('new-page-result')]);
      await flush(tester);
      scroll.jumpTo(0);
      await flush(tester);
      expect(find.text('歌曲 · 已加载 31 首'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
