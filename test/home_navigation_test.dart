import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kgka_music_hl/controllers/theme_controller.dart';
import 'package:kgka_music_hl/core/api_client.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/cache_service.dart';
import 'package:kgka_music_hl/ui/app_theme.dart';
import 'package:kgka_music_hl/ui/pages/album_shop_page.dart';
import 'package:kgka_music_hl/ui/pages/home_page.dart';
import 'package:kgka_music_hl/ui/pages/player_page.dart';
import 'package:kgka_music_hl/ui/pages/playlist_detail_page.dart';
import 'package:kgka_music_hl/ui/widgets/app_background.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'enhancements_test.dart' as fixtures;

class NavigationPlayer extends fixtures.FeedPlayer {
  Song selected = fixtures.track('before');
  @override
  Song get currentSong => selected;
  List<Song> _queue = [];
  @override
  List<Song> get queue => _queue;
  @override
  set queue(List<Song> value) => _queue = value;
  @override
  bool isPersonalFmActive = false;
  Completer<void>? buffering;
  int starts = 0;
  int fmStarts = 0;
  @override
  Future<void> playSong(
    Song song, {
    List<Song>? queue,
    bool preservePersonalFmSession = false,
  }) async {
    starts++;
    selected = song;
    this.queue = List.of(queue ?? [song]);
    isPersonalFmActive = preservePersonalFmSession;
    isPlaying = true;
    notifyListeners();
    await buffering?.future;
  }

  @override
  Future<bool> startPersonalFm({List<Song>? initialSongs}) async {
    fmStarts++;
    await playSong(
      initialSongs!.first,
      queue: initialSongs,
      preservePersonalFmSession: true,
    );
    return true;
  }
}

class NavigationApi extends fixtures.FeedApi {
  NavigationApi(super.client) {
    loadDaily = () async => fixtures.daily('daily', 45);
    loadFm = () async => fixtures.daily('fm', 12).songs;
  }
  @override
  Future<List<RecommendedSongCard>> recommendedSongCards() async => [
    for (var i = 1; i <= 6; i++)
      RecommendedSongCard(
        cardId: i,
        title: '推荐维度$i',
        songs: [fixtures.track('card$i')],
      ),
  ];
}

Future<void> flush(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> mountHome(WidgetTester tester, NavigationPlayer player) async {
  final theme = ThemeController();
  final client = ApiClient();
  final api = NavigationApi(client);
  final cache = CacheService();
  final auth = fixtures.FeedAuth(api, cache)..activate('A');
  final downloads = fixtures.FeedDownloads();
  final local = fixtures.FeedLocal();
  for (final dispose in [
    theme.dispose,
    client.close,
    auth.dispose,
    downloads.dispose,
    local.dispose,
    player.dispose,
  ]) {
    addTearDown(dispose);
  }
  await tester.binding.setSurfaceSize(const Size(393, 852));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: HomePage(
          api: api,
          auth: auth,
          player: player,
          cache: cache,
          theme: theme,
          downloads: downloads,
          localMusic: local,
        ),
      ),
    ),
  );
  await flush(tester);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'feature shelf replaces inline batch and six cards immediately follow daily songs',
    (tester) async {
      final player = NavigationPlayer();
      await mountHome(tester, player);
      expect(find.text('为你推荐'), findsOneWidget);
      expect(find.text('15 首 · 点击播放'), findsOneWidget);
      expect(find.text('新碟上架'), findsNothing);
      final fm = tester.getRect(find.byKey(const ValueKey('home-personal-fm')));
      final batch = tester.getRect(find.byKey(const ValueKey('home-for-you')));
      expect(fm.top, batch.top);
      expect(fm.right, lessThan(batch.left));
      final dailyY = tester.getTopLeft(find.text('母带音质·精选')).dy;
      final cardsY = tester.getTopLeft(find.text('推荐歌曲')).dy;
      final playlistsY = tester.getTopLeft(find.text('推荐歌单')).dy;
      expect(dailyY, greaterThan(batch.bottom));
      expect(dailyY - batch.bottom, lessThan(60));
      expect(cardsY, greaterThan(dailyY));
      expect(cardsY, lessThan(playlistsY));
      // Nested refresh action must not accidentally trigger the surrounding card.
      await tester.tap(find.byKey(const ValueKey('home-change-batch')));
      await flush(tester);
      expect(player.starts, 0);
      expect(find.byType(PlayerPage), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets(
    'for-you opens player before audio finishes loading with all fifteen songs',
    (tester) async {
      final player = NavigationPlayer()..buffering = Completer<void>();
      await mountHome(tester, player);
      await tester.tap(find.text('为你推荐'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(PlayerPage), findsOneWidget);
      expect(player.buffering!.isCompleted, isFalse);
      expect(player.queue, hasLength(15));
      expect(player.queue.map((s) => s.hash).toSet(), hasLength(15));
      expect(player.currentSong, player.queue.first);
      expect(player.starts, 1);
      player.buffering!.complete();
      await flush(tester);
      Navigator.of(tester.element(find.byType(PlayerPage))).pop();
      await flush(tester);
      await tester.tap(find.text('为你推荐'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(PlayerPage), findsOneWidget);
      expect(
        player.starts,
        1,
      ); // Returning to the same batch does not restart it.
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets(
    'guess-you-like opens immediately, keeps twelve songs and never pauses on reentry',
    (tester) async {
      final player = NavigationPlayer()..buffering = Completer<void>();
      await mountHome(tester, player);
      await tester.tap(find.text('猜你喜欢'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(PlayerPage), findsOneWidget);
      expect(player.buffering!.isCompleted, isFalse);
      expect(player.queue, hasLength(12));
      expect(player.isPersonalFmActive, isTrue);
      player.buffering!.complete();
      await flush(tester);
      Navigator.of(tester.element(find.byType(PlayerPage))).pop();
      await flush(tester);
      await tester.tap(find.text('猜你喜欢'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(PlayerPage), findsOneWidget);
      expect(player.isPlaying, isTrue);
      expect(player.fmStarts, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets(
    'wallpaper remains painted on first push and pop frames of playlist and album routes',
    (tester) async {
      final temp = await tester.runAsync(() async {
        final directory = await Directory.systemTemp.createTemp(
          'ka-wallpaper-test-',
        );
        final file = File('${directory.path}/wallpaper.png');
        // A solid blue PNG keeps pixel comparisons independent of real artwork.
        await file.writeAsBytes(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGNQnPYZAAKGAau/g5UFAAAAAElFTkSuQmCC',
          ),
        );
        return file;
      });
      addTearDown(() async {
        await temp!.delete();
        await temp.parent.delete();
      });
      SharedPreferences.setMockInitialValues({
        'theme.bg_enabled': true,
        'theme.bg_image_path': temp!.path,
        'theme.bg_opacity': .8,
      });
      final theme = ThemeController();
      await theme.load();
      final player = NavigationPlayer();
      final client = ApiClient();
      final api = NavigationApi(client);
      final auth = fixtures.FeedAuth(api, CacheService())..activate('A');
      for (final dispose in [
        theme.dispose,
        player.dispose,
        client.close,
        auth.dispose,
      ]) {
        addTearDown(dispose);
      }
      final navigator = GlobalKey<NavigatorState>();
      final boundary = GlobalKey();
      // Start file IO in the real async zone before any widget resolves this
      // provider; a pending decode started in fake time cannot finish there.
      await tester.runAsync(() async {
        final ready = Completer<void>();
        final stream = FileImage(temp).resolve(ImageConfiguration.empty);
        final listener = ImageStreamListener(
          (_, _) => ready.complete(),
          onError: (Object error, StackTrace? stack) =>
              ready.completeError(error, stack),
        );
        stream.addListener(listener);
        await ready.future.timeout(const Duration(seconds: 3));
        stream.removeListener(listener);
      });
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: MaterialApp(
            navigatorKey: navigator,
            theme: AppTheme.light(
              transparentBackground: true,
            ).copyWith(platform: TargetPlatform.android),
            builder: (context, child) =>
                AppBackground(themeController: theme, child: child!),
            home: const Scaffold(body: Center(child: Text('Home'))),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<int?> pixel() => tester.runAsync(() async {
        final render =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await render.toImage(pixelRatio: 1);
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        final color = bytes!.getUint32((10 * image.width + 10) * 4);
        image.dispose();
        return color;
      });
      final before = await pixel();
      expect(before, isNot(0xffffffff));
      for (final page in [
        PlaylistDetailPage(
          api: api,
          auth: auth,
          player: player,
          playlist: const PlaylistSummary(id: 'card1', title: '推荐卡片'),
          initialSongs: fixtures.daily('card', 12).songs,
          readOnly: true,
        ),
        PlaylistDetailPage(
          api: api,
          auth: auth,
          player: player,
          playlist: const PlaylistSummary(id: 'mine', title: '我的歌单'),
          initialSongs: fixtures.daily('mine', 12).songs,
        ),
        AlbumShopPage(
          api: api,
          auth: auth,
          player: player,
          initialAlbums: const [],
        ),
      ]) {
        unawaited(
          navigator.currentState!.push<void>(
            MaterialPageRoute(builder: (_) => page),
          ),
        );
        await tester.pump();
        expect(await pixel(), before);
        await tester.pump(const Duration(milliseconds: 100));
        expect(await pixel(), before);
        navigator.currentState!.pop();
        await tester.pump();
        expect(await pixel(), before);
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
