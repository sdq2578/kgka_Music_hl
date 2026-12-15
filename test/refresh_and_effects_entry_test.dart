import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kgka_music_hl/controllers/home_feed_controller.dart';
import 'package:kgka_music_hl/controllers/theme_controller.dart';
import 'package:kgka_music_hl/core/api_client.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/cache_service.dart';
import 'package:kgka_music_hl/ui/app_theme.dart';
import 'package:kgka_music_hl/ui/pages/home_page.dart';
import 'package:kgka_music_hl/ui/widgets/app_background.dart';
import 'package:kgka_music_hl/ui/widgets/audio_effects_sheet.dart';
import 'package:kgka_music_hl/ui/widgets/toast.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'enhancements_test.dart' as fixtures;

Future<void> flushFrames(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'daily refresh distinguishes songs, metadata, failure and empty data',
    () async {
      final client = ApiClient();
      final api = fixtures.FeedApi(client);
      final feed = HomeFeedController(api, CacheService());
      addTearDown(client.close);
      addTearDown(feed.dispose);
      await feed.setAccount('A');
      final originalBatch = feed.batch.map((song) => song.hash).toList();
      api.loadDaily = () async => DailyRecommend(
        title: 'new date',
        subtitle: 'new description',
        songs: fixtures.daily('A').songs,
      );
      expect(
        await feed.refreshModule(HomeModule.daily),
        HomeRefreshResult.unchanged,
      );
      expect(api.dailyCalls, 2);
      api.loadDaily = () async => DailyRecommend(
        title: '每日推荐',
        songs: fixtures.daily('A').songs.reversed.toList(),
      );
      expect(
        await feed.refreshModule(HomeModule.daily),
        HomeRefreshResult.updated,
      );
      expect(feed.batch.map((song) => song.hash), originalBatch);
      final successfulData = feed.payload['daily'];
      api.loadDaily = () async => throw StateError('offline');
      expect(
        await feed.refreshModule(HomeModule.daily),
        HomeRefreshResult.failed,
      );
      expect(feed.states[HomeModule.daily]!.failed, isTrue);
      expect(feed.payload['daily'], successfulData);
      api.loadDaily = () async => fixtures.daily('B', 0);
      expect(
        await feed.refreshModule(HomeModule.daily),
        HomeRefreshResult.updated,
      );
      expect(feed.states[HomeModule.daily]!.failed, isFalse);
      expect((feed.payload['daily'] as Map)['songs'], isEmpty);
    },
  );

  test(
    'superseded refreshes do not report success or replace current data',
    () async {
      final client = ApiClient();
      final api = fixtures.FeedApi(client);
      final feed = HomeFeedController(api, CacheService());
      addTearDown(client.close);
      addTearDown(feed.dispose);
      await feed.setAccount('A');
      final pending = Completer<DailyRecommend>();
      api.loadDaily = () => pending.future;
      final first = feed.refreshModule(HomeModule.daily);
      api.loadDaily = () async => fixtures.daily('new');
      expect(
        await feed.refreshModule(HomeModule.daily),
        HomeRefreshResult.updated,
      );
      pending.complete(fixtures.daily('old'));
      expect(await first, HomeRefreshResult.superseded);
      expect(feed.candidates.first.hash, 'new0');

      final accountPending = Completer<DailyRecommend>();
      api.loadDaily = () => accountPending.future;
      final oldAccount = feed.refreshModule(HomeModule.daily);
      api.loadDaily = () async => fixtures.daily('B');
      await feed.setAccount('B');
      accountPending.complete(fixtures.daily('A'));
      expect(await oldAccount, HomeRefreshResult.superseded);
      expect(feed.candidates.first.hash, 'B0');
    },
  );

  testWidgets(
    'only playlist and guess-you-like refresh buttons remain with result feedback',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(393, 852));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final theme = ThemeController();
      final client = ApiClient();
      final api = fixtures.FeedApi(client);
      api.loadFm = () async => fixtures.daily('fm', 12).songs;
      final cache = CacheService();
      final auth = fixtures.FeedAuth(api, cache);
      final player = fixtures.FeedPlayer();
      final downloads = fixtures.FeedDownloads();
      final local = fixtures.FeedLocal();
      addTearDown(theme.dispose);
      addTearDown(client.close);
      addTearDown(auth.dispose);
      addTearDown(player.dispose);
      addTearDown(downloads.dispose);
      addTearDown(local.dispose);
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: Toast.navigatorKey,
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
      auth.activate('A');
      await flushFrames(tester);
      final button = find.byKey(const ValueKey('home-refresh-fm'));
      expect(
        find.byKey(const ValueKey('home-refresh-playlists')),
        findsOneWidget,
      );
      for (final module in HomeModule.values.where(
        (m) => m != HomeModule.fm && m != HomeModule.playlists,
      )) {
        expect(
          find.byKey(ValueKey('home-refresh-${module.name}')),
          findsNothing,
        );
      }
      expect(find.text('私人 FM'), findsNothing);
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await flushFrames(tester);
      expect(find.text('猜你喜欢暂无新内容'), findsOneWidget);
      expect(api.dailyCalls, 1);

      api.loadFm = () async => fixtures.daily('new', 12).songs;
      await tester.tap(button);
      await flushFrames(tester);
      expect(find.text('猜你喜欢已更新 12 首歌曲'), findsOneWidget);

      api.loadFm = () async => throw StateError('offline');
      await tester.tap(button);
      await flushFrames(tester);
      expect(find.text('猜你喜欢刷新失败，请稍后重试'), findsOneWidget);
      api.loadFm = () async => [];
      await tester.tap(button);
      await flushFrames(tester);
      expect(find.text('暂时没有猜你喜欢歌曲，请稍后再试'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'effects entry covers the player immediately and retains custom background',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(393, 852));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final backgroundPath = File('lib/assets/logo.png').absolute.path;
      SharedPreferences.setMockInitialValues({
        'theme.bg_enabled': true,
        'theme.bg_image_path': backgroundPath,
        'theme.bg_opacity': 0.5,
      });
      final theme = ThemeController();
      await theme.load();
      final player = fixtures.EffectPlayer();
      addTearDown(theme.dispose);
      addTearDown(player.dispose);
      final levels = List<int>.of(player.equalizerLevels);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(transparentBackground: true),
          builder: (context, child) =>
              AppBackground(themeController: theme, child: child!),
          home: Scaffold(
            backgroundColor: Colors.red,
            body: Builder(
              builder: (context) => Column(
                children: [
                  const Text('underlying player cover and lyrics'),
                  TextButton(
                    onPressed: () =>
                        showAudioEffectsSheet(context: context, player: player),
                    child: const Text('open effects'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (var attempt = 0; attempt < 2; attempt++) {
        await tester.tap(find.text('open effects'));
        // Inspect the first painted frame, not just the settled destination.
        await tester.pump();
        expect(find.text('自定义音效'), findsOneWidget);
        expect(find.text('underlying player cover and lyrics'), findsNothing);
        expect(
          find.byKey(const ValueKey('equalizer-preset-selector')).hitTestable(),
          findsOneWidget,
        );
        final background = find
            .ancestor(
              of: find.byType(AudioEffectsPage),
              matching: find.byType(AppBackground),
            )
            .first;
        expect(
          find.descendant(
            of: background,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Image &&
                  widget.image is FileImage &&
                  (widget.image as FileImage).file.path == backgroundPath,
            ),
          ),
          findsOneWidget,
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('underlying player cover and lyrics'), findsNothing);
        await tester.tap(find.byTooltip('关闭'));
        await tester.pumpAndSettle();
        expect(find.text('underlying player cover and lyrics'), findsOneWidget);
        expect(player.equalizerLevels, levels);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
