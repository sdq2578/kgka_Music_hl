import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kgka_music_hl/config/app_config.dart';
import 'package:kgka_music_hl/controllers/auth_controller.dart';
import 'package:kgka_music_hl/controllers/theme_controller.dart';
import 'package:kgka_music_hl/core/api_client.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/app_update_service.dart';
import 'package:kgka_music_hl/services/cache_service.dart';
import 'package:kgka_music_hl/services/music_api.dart';
import 'package:kgka_music_hl/services/playlist_cover_service.dart';
import 'package:kgka_music_hl/ui/pages/about_page.dart';
import 'package:kgka_music_hl/ui/pages/playlist_detail_page.dart';
import 'enhancements_test.dart' as fixtures;
import 'home_navigation_test.dart' show NavigationPlayer;

const liked = PlaylistSummary(
  id: 'liked',
  title: '我喜欢',
  songCount: 0,
  isDefault: 2,
  type: 0,
  listId: '1',
);

class LibraryApi extends MusicApi {
  LibraryApi(super.client);
  final songs = <Song>[];
  Completer<void>? pendingAdd;
  bool failAdd = false;
  int adds = 0;
  final pages = <int>[];
  Completer<SongPage>? firstPage;
  @override
  Future<void> addToPlaylist(String id, Song song) async {
    adds++;
    await pendingAdd?.future;
    if (failAdd) throw StateError('offline');
    songs.add(song);
  }

  @override
  Future<void> removeFromPlaylist(String id, Song song) async =>
      songs.removeWhere((s) => s.hash == song.hash);
  @override
  Future<List<Song>> playlistSongs(
    String id, {
    bool fetchAll = false,
    int page = 1,
    int pageSize = 300,
  }) async => List.of(songs);
  @override
  Future<PlaylistSummary> playlistInfo(String id) async =>
      liked.withSongCount(songs.length);
  @override
  Future<SongPage> playlistSongPage(
    String id, {
    int page = 1,
    int pageSize = 50,
  }) async {
    pages.add(page);
    if (page == 1 && firstPage != null) return firstPage!.future;
    return SongPage(songs: [], rawItemCount: 0);
  }

  @override
  Future<List<PlaylistSummary>> similarPlaylists(String id) async => [];
  @override
  Future<String?> latestPlaylistCover(String id) async =>
      'https://cover.test/automatic.jpg';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ApiClient client;
  late LibraryApi api;
  late CacheService cache;
  late AuthController auth;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    client = ApiClient();
    api = LibraryApi(client);
    cache = CacheService();
    auth = AuthController(api, cache)
      ..session = const LoginSession(userId: 'A', token: 'token')
      ..isRestoring = false
      ..playlists = [liked];
  });
  tearDown(() {
    auth.dispose();
    client.close();
  });

  test(
    'like and unlike publish counts and persist summaries immediately',
    () async {
      final counts = <int>[];
      auth.addListener(() => counts.add(auth.likedCount));
      final song = fixtures.track('A');
      await auth.toggleLike(song);
      expect(auth.likedCount, 1);
      expect(counts, contains(1));
      final stored = await cache.read(
        'cache_user_playlists_A',
        decode: (json) => json,
      );
      expect((stored!.data['playlists'] as List).single['songCount'], 1);
      await auth.toggleLike(song);
      expect(auth.likedCount, 0);
      expect(auth.isLiked(song), false);
    },
  );
  test(
    'repeated tap shares one mutation; failures do not change count',
    () async {
      api.pendingAdd = Completer<void>();
      final song = fixtures.track('A');
      final first = auth.toggleLike(song);
      await auth.toggleLike(song);
      expect(api.adds, 1);
      api.pendingAdd!.complete();
      await first;
      expect(auth.likedCount, 1);
      api.failAdd = true;
      await expectLater(auth.toggleLike(fixtures.track('B')), throwsStateError);
      expect(auth.likedCount, 1);
    },
  );
  test(
    'add to favorite sheet uses same count update and skips existing song',
    () async {
      final song = fixtures.track('A');
      await auth.addSongToPlaylist(liked, song);
      await auth.addSongToPlaylist(liked, song);
      expect(auth.likedCount, 1);
      expect(api.adds, 1);
      await auth.removeSongFromPlaylist(liked, song);
      expect(auth.likedCount, 0);
    },
  );
  test('late mutation cannot alter a different account', () async {
    api.pendingAdd = Completer<void>();
    final request = auth.toggleLike(fixtures.track('A'));
    auth.session = const LoginSession(userId: 'B', token: 'token');
    api.pendingAdd!.complete();
    await request;
    expect(auth.likedCount, 0);
    expect(auth.isLiked(fixtures.track('A')), false);
  });

  test(
    'custom cover survives restart and cache invalidation; reset leaves original intact',
    () async {
      final directory = await Directory.systemTemp.createTemp('ka-cover-test-');
      addTearDown(() => directory.delete(recursive: true));
      final original = await File(
        '${directory.path}/source.png',
      ).writeAsBytes([1, 2, 3]);
      final owned = Directory('${directory.path}/owned');
      PlaylistCoverService service() =>
          PlaylistCoverService(api, cache, coverDirectory: () async => owned);
      final covers = service();
      await covers.setCustomCover('A', liked.id, original.path);
      final custom = await covers.resolve('A', liked);
      expect(custom, startsWith('file:'));
      expect(await File.fromUri(Uri.parse(custom!)).readAsBytes(), [1, 2, 3]);
      await covers.invalidate('A', liked.id);
      expect(await service().resolve('A', liked.withSongCount(10)), custom);
      expect(
        await covers.resolve('B', liked.withSongCount(10)),
        'https://cover.test/automatic.jpg',
      );
      await covers.setCustomCover('A', liked.id, null);
      expect(
        await service().resolve('A', liked.withSongCount(10)),
        'https://cover.test/automatic.jpg',
      );
      expect(await original.exists(), true);
      expect(await File.fromUri(Uri.parse(custom)).exists(), false);
    },
  );

  testWidgets(
    'cached playlist never requests page one twice during auto-locate',
    (tester) async {
      final theme = ThemeController();
      addTearDown(theme.dispose);
      final player = NavigationPlayer();
      addTearDown(player.dispose);
      final a = fixtures.track('A'), b = fixtures.track('B');
      player.selected = b;
      player.queue = [a, b];
      api.songs.addAll([a, b]);
      auth.playlists = [liked.withSongCount(2)];
      await cache.write('cache_playlist_liked', {
        'info': liked.withSongCount(2).toCache(),
        'songs': [a.toCache()],
      });
      api.firstPage = Completer<SongPage>();
      await tester.pumpWidget(
        MaterialApp(
          home: PlaylistDetailPage(
            api: api,
            auth: auth,
            player: player,
            playlist: liked.withSongCount(2),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(api.pages, [1]);
      api.firstPage!.complete(SongPage(songs: [a, b, a, b], rawItemCount: 4));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(api.pages, [1]);
      expect(find.text(a.title), findsOneWidget);
      expect(find.text(b.title), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  test(
    'changelog keeps four-part versions and only our iteration history',
    () async {
      final versions = ChangelogVersion.parse(
        await File('update.md').readAsString(),
      );
      expect(versions.first.version, 'v${AppConfig.appVersion}');
      expect(versions.first.date, '2026-10-15');
      expect(versions.any((v) => v.version == 'v3.1.0'), false);
    },
  );
  test(
    'updates only accept newer stable ARM64 releases from our repository',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      var tag = 'v3.1.0.12';
      var status = 200;
      final httpClient = MockClient((request) async {
        expect(
          request.url.path,
          '/repos/${AppConfig.repository}/releases/latest',
        );
        return http.Response(
          jsonEncode({
            'tag_name': tag,
            'assets': [
              {
                'name': 'app-arm64.apk',
                'browser_download_url':
                    '${AppConfig.repositoryUrl}/releases/download/$tag/app-arm64.apk',
              },
            ],
          }),
          status,
        );
      });
      addTearDown(httpClient.close);
      final service = AppUpdateService(api, client: httpClient);
      expect((await service.checkForUpdate())?.versionName, '3.1.0.12');
      tag = 'v3.1.0.9';
      expect(await service.checkForUpdate(), null);
      tag = 'v3.1.0.12-beta';
      expect(await service.checkForUpdate(), null);
      status = 404;
      expect(await service.checkForUpdate(), null);
      status = 503;
      await expectLater(service.checkForUpdate(), throwsStateError);
    },
  );
}
