import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kgka_music_hl/controllers/theme_controller.dart';
import 'package:kgka_music_hl/controllers/home_feed_controller.dart';
import 'package:kgka_music_hl/core/api_client.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/cache_service.dart';
import 'package:kgka_music_hl/ui/app_theme.dart';
import 'package:kgka_music_hl/ui/pages/home_page.dart';
import 'package:kgka_music_hl/ui/widgets/audio_effects_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'artist_page_test.dart' as artist;
import 'enhancements_test.dart' as fixtures;

const captureKey = ValueKey('ui-preview');

class LateFeedApi extends fixtures.FeedApi {
  LateFeedApi(super.client);
  @override
  Future<List<Song>> topSongs({int type = 21608, int page = 1}) async => [
    fixtures.track('early1'),
    fixtures.track('early2'),
  ];
}

Widget preview(Widget child, {double scale = 1}) => RepaintBoundary(
  key: captureKey,
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light().copyWith(
      scaffoldBackgroundColor: Colors.transparent,
      textTheme: AppTheme.light().textTheme.apply(fontFamily: 'UiPreview'),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          textStyle: const TextStyle(
            fontFamily: 'UiPreview',
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(scale),
        padding: const EdgeInsets.only(top: 24, bottom: 24),
      ),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Color(0xffeee4bd),
              Color(0xff8a936c),
              Color(0xff303942),
              Color(0xffe4c2a9),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: child!,
      ),
    ),
    home: child,
  ),
);

Future<void> capture(WidgetTester tester, String name) async {
  const directory = String.fromEnvironment('UI_PREVIEW_DIRECTORY');
  if (directory.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(captureKey),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await Directory(directory).create(recursive: true);
    await File('$directory/$name.png').writeAsBytes(data!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  setUpAll(() async {
    const directory = String.fromEnvironment('UI_PREVIEW_DIRECTORY');
    if (directory.isEmpty) return;
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final item in {
      'UiPreview': 'C:/Windows/Fonts/msyh.ttc',
      'MaterialIcons':
          'K:/.tools/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    }.entries) {
      final loader = FontLoader(item.key);
      loader.addFont(
        File(
          item.value,
        ).readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
      );
      await loader.load();
    }
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'late recommendation modules fill an initially short batch to fifteen',
    () async {
      final client = ApiClient();
      final api = LateFeedApi(client);
      final daily = Completer<DailyRecommend>();
      api.loadDaily = () => daily.future;
      final feed = HomeFeedController(api, CacheService());
      addTearDown(feed.dispose);
      addTearDown(client.close);
      final loading = feed.setAccount(null);
      await fixtures.flush();
      expect(feed.batch, hasLength(2));
      daily.complete(fixtures.daily('late', 30));
      await loading;
      expect(feed.batch, hasLength(15));
      expect(feed.batch.map((s) => s.hash).toSet(), hasLength(15));
    },
  );

  testWidgets(
    'artist sort preserves viewport while waiting, after success and rapid switches',
    (tester) async {
      final newest = Completer<List<Song>>();
      final hotAgain = Completer<List<Song>>();
      var hotCalls = 0;
      await artist.mountArtist(
        tester,
        configure: (api) {
          api.load = (sort, page) async {
            if (sort == 'new') return newest.future;
            if (hotCalls++ > 0) return hotAgain.future;
            return List.generate(30, (i) => artist.track('hot-$i'));
          };
        },
      );
      final scroll = tester
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!;
      final target = tester.getTopLeft(find.text('最新')).dy - 140;
      expect(target, greaterThan(0));
      scroll.jumpTo(target);
      await tester.pump();
      final offset = scroll.offset;
      final buttonY = tester.getTopLeft(find.text('最新')).dy;
      await tester.tap(find.text('最新'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(scroll.offset, closeTo(offset, 1));
      expect(tester.getTopLeft(find.text('最新')).dy, closeTo(buttonY, 1));
      newest.complete(List.generate(30, (i) => artist.track('new-$i')));
      await artist.flush(tester);
      expect(scroll.offset, closeTo(offset, 1));
      expect(find.text('new-0'), findsOneWidget);
      await tester.tap(find.text('热门'));
      await tester.pump();
      expect(scroll.offset, closeTo(offset, 1));
      await tester.tap(find.text('最新'));
      await artist.flush(tester);
      hotAgain.complete([artist.track('stale-hot')]);
      await artist.flush(tester);
      expect(scroll.offset, closeTo(offset, 1));
      expect(find.text('stale-hot'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'preset entry and fixed footer stay reachable without touching bands',
    (tester) async {
      final player = fixtures.EffectPlayer();
      addTearDown(player.dispose);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final original = List<int>.of(player.equalizerLevels);
      for (final size in [
        const Size(393, 852),
        const Size(360, 700),
        const Size(852, 393),
      ]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(
          preview(
            AudioEffectsPage(player: player),
            scale: size.width == 360 ? 1.3 : 1,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('equalizer-preset-selector')).hitTestable(),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('equalizer-presets-footer')).hitTestable(),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('equalizer-reset')).hitTestable(),
          findsOneWidget,
        );
        final resetRect = tester.getRect(
          find.byKey(const ValueKey('equalizer-reset')),
        );
        expect(resetRect.bottom, lessThanOrEqualTo(size.height - 24));
        if (size.width == 393) await capture(tester, 'equalizer-portrait');
        if (size.width == 852) await capture(tester, 'equalizer-landscape');
        await tester.tap(
          find.byKey(const ValueKey('equalizer-preset-selector')),
        );
        await tester.pumpAndSettle();
        expect(find.text('音乐风格'), findsOneWidget);
        Navigator.of(tester.element(find.text('音乐风格'))).pop();
        await tester.pumpAndSettle();
        expect(player.equalizerLevels, original);
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'home refreshes one module and exposes a fifteen-song feature card',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(393, 852));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final theme = ThemeController();
      final client = ApiClient();
      final api = fixtures.FeedApi(client);
      final cache = CacheService();
      final auth = fixtures.FeedAuth(api, cache);
      final player = fixtures.FeedPlayer();
      final downloads = fixtures.FeedDownloads();
      final local = fixtures.FeedLocal();
      await tester.pumpWidget(
        preview(
          Scaffold(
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
      auth.activate('A');
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final refresh = find.byKey(const ValueKey('home-refresh-playlists'));
      await tester.ensureVisible(refresh);
      await tester.pumpAndSettle();
      expect(find.textContaining('已更新'), findsNothing);
      expect(find.text('15 首 · 点击播放'), findsOneWidget);
      expect(find.text('为你推荐'), findsOneWidget);
      final before = tester.getRect(refresh);
      final pending = Completer<List<PlaylistSummary>>();
      api.loadPlaylists = () => pending.future;
      await tester.tap(refresh);
      await tester.pump();
      expect(api.playlistCalls, 2);
      expect(
        find.descendant(
          of: refresh,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(tester.getRect(refresh), before);
      pending.complete([]);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      tester
          .widget<CustomScrollView>(find.byType(CustomScrollView).first)
          .controller!
          .jumpTo(0);
      await tester.pumpAndSettle();
      await capture(tester, 'home-refresh');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
      player.dispose();
      auth.dispose();
      downloads.dispose();
      local.dispose();
      theme.dispose();
      client.close();
    },
  );
}
