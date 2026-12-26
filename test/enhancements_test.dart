import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kgka_music_hl/controllers/aggregate_search_controller.dart';
import 'package:kgka_music_hl/controllers/auth_controller.dart';
import 'package:kgka_music_hl/controllers/download_controller.dart';
import 'package:kgka_music_hl/controllers/local_music_controller.dart';
import 'package:kgka_music_hl/controllers/home_feed_controller.dart';
import 'package:kgka_music_hl/controllers/player_controller.dart';
import 'package:kgka_music_hl/controllers/theme_controller.dart';
import 'package:kgka_music_hl/core/api_client.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/audio_effect_presets.dart';
import 'package:kgka_music_hl/services/audio_effects_service.dart';
import 'package:kgka_music_hl/services/cache_service.dart';
import 'package:kgka_music_hl/services/membership_summary.dart';
import 'package:kgka_music_hl/services/music_api.dart';
import 'package:kgka_music_hl/ui/pages/search_page.dart';
import 'package:kgka_music_hl/ui/pages/home_page.dart';
import 'package:kgka_music_hl/ui/pages/vip_info_page.dart';
import 'package:kgka_music_hl/ui/widgets/audio_effects_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'player_page_test.dart' show PreviewAuth, PreviewPlayer;

Song track(String id, [SongSource source = SongSource.kugou]) =>
    Song(id: id, hash: id, title: '歌曲$id', artist: '测试歌手', source: source);
DailyRecommend daily(String prefix, [int count = 18]) => DailyRecommend(
  title: '每日推荐',
  songs: List.generate(count, (i) => track('$prefix$i')),
);
Future<void> flush() async {
  for (var i = 0; i < 8; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

class FeedApi extends MusicApi {
  FeedApi(super.client);
  int dailyCalls = 0;
  int playlistCalls = 0;
  Future<List<PlaylistSummary>> Function()? loadPlaylists;
  Future<List<Song>> Function() loadFm = () async => [];
  Future<DailyRecommend> Function() loadDaily = () async => daily('A');
  bool failPlaylists = false;
  @override
  Future<DailyRecommend> dailyRecommend() {
    dailyCalls++;
    return loadDaily();
  }

  @override
  Future<List<FmStation>> fmRecommendedStations() async => [];
  @override
  Future<List<FmClassGroup>> fmClassGroups() async => [];
  @override
  Future<Map<String, FmImage>> fmImages(List<String> ids) async => {};
  @override
  Future<List<PlaylistSummary>> recommendedPlaylists({
    int categoryId = 0,
    int page = 1,
  }) async {
    playlistCalls++;
    if (failPlaylists) throw StateError('offline');
    if (loadPlaylists != null) return loadPlaylists!();
    return const [];
  }

  @override
  Future<List<AlbumShopItem>> albumShop({
    int page = 1,
    int pageSize = 20,
  }) async => [];
  @override
  Future<List<Song>> topSongs({int type = 21608, int page = 1}) async => [];
  @override
  Future<List<TopAlbumItem>> topAlbums({
    int page = 1,
    int pageSize = 30,
  }) async => [];
  @override
  Future<List<RecommendedSongCard>> recommendedSongCards() async => [];
  @override
  Future<List<Song>> personalFm({
    String? hash,
    String? songId,
    int? playtime,
    bool isOverplay = false,
  }) => loadFm();
}

class FeedAuth extends AuthController {
  FeedAuth(super.api, super.cache);
  void activate(String id) {
    session = LoginSession(userId: id, token: id);
    isRestoring = false;
    notifyListeners();
  }
}

class FeedPlayer extends PreviewPlayer {
  @override
  bool get isPersonalFmActive => false;
  @override
  bool get isLoadingPersonalFm => false;
  @override
  bool get autoPlayOnStartupEnabled => false;
  @override
  Future<void> get settingsRestored => Future.value();
  @override
  DownloadController? get downloadController => null;
}

class FeedDownloads extends ChangeNotifier implements DownloadController {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FeedLocal extends ChangeNotifier implements LocalMusicController {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class SearchApi extends MusicApi {
  SearchApi(super.client);
  late Future<List<Song>> Function(String, int) kugou;
  late Future<List<Song>> Function(String, int) netease;
  @override
  Future<List<Song>> searchSongs(
    String keywords, {
    int page = 1,
    int pageSize = 30,
  }) => kugou(keywords, page);
  @override
  Future<List<Song>> searchNetEaseSongs(
    String keywords, {
    int limit = 30,
    int offset = 0,
  }) => netease(keywords, offset);
  @override
  Future<List<SearchHotCategory>> searchHotKeywords() async => [];
  @override
  Future<List<String>> searchSuggest(String keywords) async => [];
}

class EffectPlayer extends ChangeNotifier implements PlayerController {
  @override
  bool equalizerEnabled = true;
  @override
  bool get isAudioEffectsSupported => true;
  @override
  String? get audioEffectsMessage => null;
  @override
  double equalizerIntensity = 1;
  @override
  AudioEffectPreset? selectedAudioPreset = audioEffectPresets.first;
  @override
  String get equalizerPresetName => selectedAudioPreset!.name;
  @override
  List<int> get equalizerLevels => selectedAudioPreset!.levels;
  @override
  EqualizerConfig get equalizerConfig =>
      EqualizerConfig.fallback(equalizerLevels);
  @override
  Future<void> applyEqualizerPreset(AudioEffectPreset preset) async {
    selectedAudioPreset = preset;
    notifyListeners();
  }

  @override
  Future<void> setEqualizerIntensity(
    double value, {
    bool persist = true,
  }) async {
    equalizerIntensity = value;
    notifyListeners();
  }

  @override
  Future<void> setEqualizerEnabled(bool value) async {
    equalizerEnabled = value;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'authenticated session without user ID never writes to guest cache',
    () async {
      final client = ApiClient();
      addTearDown(client.close);
      final api = FeedApi(client);
      final cache = CacheService();
      final feed = HomeFeedController(api, cache);
      addTearDown(feed.dispose);
      await feed.setAccount(null, authenticated: true);
      expect(feed.candidates, isNotEmpty);
      await flush();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys().where((k) => k.startsWith('cache_home')), isEmpty);
      api.loadDaily = () async => throw StateError('offline');
      await feed.setAccount(null);
      expect(feed.candidates, isEmpty);
    },
  );

  testWidgets(
    'home refreshes after restoration and again after same-account login',
    (tester) async {
      final client = ApiClient();
      final api = FeedApi(client);
      final cache = CacheService();
      final auth = FeedAuth(api, cache);
      final player = FeedPlayer();
      final downloads = FeedDownloads();
      final local = FeedLocal();
      final theme = ThemeController();
      await tester.pumpWidget(
        MaterialApp(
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
      expect(api.dailyCalls, 0);
      auth.activate('A');
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(api.dailyCalls, 1);
      expect(find.byKey(const ValueKey('home-change-batch')), findsOneWidget);
      auth.activate('A');
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(api.dailyCalls, 2);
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

  testWidgets(
    'VIP benefit survives welfare failure and does not invent expiry or claim status',
    (tester) async {
      final client = ApiClient(
        client: MockClient(
          (request) async => http.Response(
            jsonEncode(
              request.url.path == '/user/vip/detail'
                  ? {
                      'is_vip': 0,
                      'busi_vip': [
                        {'is_vip': 1, 'busi_type': 'concept'},
                      ],
                    }
                  : {'code': 401},
            ),
            200,
          ),
        ),
      );
      final api = MusicApi(client);
      final auth = AuthController(api, CacheService())
        ..session = const LoginSession(userId: '1', token: 'test')
        ..isRestoring = false;
      await tester.pumpWidget(
        MaterialApp(
          home: VipInfoPage(api: api, auth: auth),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('当前有会员权益'), findsOneWidget);
      expect(find.text('酷狗概念版会员'), findsOneWidget);
      expect(find.textContaining('有效期：平台未提供'), findsOneWidget);
      expect(find.text('今日领取状态未查询到'), findsOneWidget);
      expect(find.text('暂未开通 VIP'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      auth.dispose();
      client.close();
    },
  );

  test(
    'home modules publish independently and a failure retains account cache',
    () async {
      final client = ApiClient();
      addTearDown(client.close);
      final api = FeedApi(client);
      final feed = HomeFeedController(api, CacheService(), random: Random(2));
      addTearDown(feed.dispose);
      final pending = Completer<DailyRecommend>();
      api.loadDaily = () => pending.future;
      api.failPlaylists = true;
      final loading = feed.setAccount('A');
      await flush();
      expect(feed.states.containsKey(HomeModule.topSongs), isTrue);
      expect(feed.states[HomeModule.daily]!.loading, isTrue);
      expect(feed.states[HomeModule.playlists]!.failed, isTrue);
      pending.complete(daily('A'));
      await loading;
      api.loadDaily = () async => throw StateError('offline');
      await feed.refreshModule(HomeModule.daily);
      expect(feed.states[HomeModule.daily]!.failed, isTrue);
      expect(feed.candidates.first.hash, 'A0');
      final restored = HomeFeedController(api, CacheService());
      addTearDown(restored.dispose);
      await restored.setAccount('A');
      expect(restored.candidates.first.hash, 'A0');
      expect(restored.states[HomeModule.daily]!.cached, isTrue);
      await restored.setAccount('B');
      expect(restored.candidates, isEmpty);
    },
  );

  test(
    'account switch and same-account refresh discard old responses',
    () async {
      final client = ApiClient();
      addTearDown(client.close);
      final api = FeedApi(client);
      final feed = HomeFeedController(api, CacheService());
      addTearDown(feed.dispose);
      final old = Completer<DailyRecommend>();
      api.loadDaily = () => old.future;
      final a = feed.setAccount('A');
      await flush();
      api.loadDaily = () async => daily('B');
      await feed.setAccount('B');
      old.complete(daily('A'));
      await a;
      expect(feed.candidates.every((s) => s.hash.startsWith('B')), isTrue);
      expect(
        await CacheService().read(
          'cache_home_v2_user_A_daily',
          decode: (j) => j,
        ),
        isNull,
      );
      final stale = Completer<DailyRecommend>();
      api.loadDaily = () => stale.future;
      final refresh = feed.refreshModule(HomeModule.daily);
      api.loadDaily = () async => daily('new');
      await feed.refreshModule(HomeModule.daily);
      stale.complete(daily('old'));
      await refresh;
      expect(feed.candidates.first.hash, 'new0');
    },
  );

  test(
    'shuffle exhausts unseen candidates first, preserves daily and reports scarcity',
    () async {
      final client = ApiClient();
      addTearDown(client.close);
      final api = FeedApi(client);
      final feed = HomeFeedController(api, CacheService(), random: Random(3));
      addTearDown(feed.dispose);
      api.loadDaily = () async => daily('A', 45);
      await feed.setAccount(null);
      expect(feed.batch, hasLength(15));
      expect(feed.batch.map((s) => s.hash).toSet(), hasLength(15));
      final first = feed.batch.map((s) => s.hash).toSet();
      await feed.nextBatch();
      expect(feed.batch.any((s) => first.contains(s.hash)), isFalse);
      final shown = {...first, ...feed.batch.map((s) => s.hash)};
      await feed.nextBatch();
      expect(feed.batch.any((s) => shown.contains(s.hash)), isFalse);
      expect(feed.batch, hasLength(15));
      expect((feed.payload['daily'] as Map)['songs'], hasLength(45));
      api.loadDaily = () async => daily('small', 2);
      await feed.setAccount('small');
      await feed.nextBatch();
      expect(feed.batch, hasLength(2));
      expect(feed.batchMessage, contains('包含已展示'));
    },
  );

  test(
    'aggregate search publishes one source while the other fails, retries without duplicates',
    () async {
      final client = ApiClient();
      addTearDown(client.close);
      final api = SearchApi(client);
      final wait = Completer<List<Song>>();
      api.kugou = (_, page) async => List.generate(30, (i) => track('$i'));
      api.netease = (_, offset) => wait.future;
      final search = AggregateSearchController(api);
      addTearDown(search.dispose);
      final loading = search.search('song');
      await flush();
      expect(search.songs, hasLength(30));
      expect(search.loading, isTrue);
      wait.completeError(StateError('unavailable'));
      await loading;
      expect(search.sources[SongSource.netease]!.failed, isTrue);
      api.netease = (_, offset) async => [track('0', SongSource.netease)];
      await search.retry(SongSource.netease);
      expect(search.songs, hasLength(31));
      expect(search.songs[1].source, SongSource.netease);
      await search.retry(SongSource.kugou);
      expect(search.sources[SongSource.kugou]!.songs, hasLength(30));
      expect(search.sources[SongSource.kugou]!.hasMore, isFalse);
    },
  );

  test(
    'aggregate new query rejects stale result and empty is distinct from failure',
    () async {
      final client = ApiClient();
      addTearDown(client.close);
      final old = Completer<List<Song>>();
      final api = SearchApi(client);
      api.kugou = (q, _) => q == 'old' ? old.future : Future.value([]);
      api.netease = (_, _) async => [];
      final search = AggregateSearchController(api);
      addTearDown(search.dispose);
      final request = search.search('old');
      await flush();
      await search.search('new');
      old.complete([track('old')]);
      await request;
      expect(search.songs, isEmpty);
      expect(search.failed, isFalse);
      expect(search.sources.values.every((s) => !s.hasMore), isTrue);
    },
  );

  test(
    'business errors with HTTP 200 and HTML cannot become empty searches',
    () async {
      for (final body in [
        jsonEncode({'code': 503, 'data': []}),
        '<html>gateway</html>',
        jsonEncode({'status': 0, 'data': []}),
      ]) {
        final client = ApiClient(
          client: MockClient((_) async => http.Response(body, 200)),
        );
        await expectLater(
          MusicApi(client).searchSongs('test'),
          throwsA(isA<ApiException>()),
        );
        client.close();
      }
      final client = ApiClient(
        client: MockClient((_) async => http.Response('[]', 200)),
      );
      expect(await MusicApi(client).searchSongs('empty'), isEmpty);
      client.close();
    },
  );

  test(
    'external requests and stale account responses cannot replace auth session',
    () async {
      final old = Completer<http.Response>();
      final client = ApiClient(client: MockClient((_) => old.future));
      final api = MusicApi(client);
      api.setSession(
        const LoginSession(userId: 'A', token: 'A', sessionId: 'session-A'),
      );
      final request = client.get('/example');
      api.setSession(
        const LoginSession(userId: 'B', token: 'B', sessionId: 'session-B'),
      );
      old.complete(
        http.Response('{}', 200, headers: {'x-kg-session-id': 'stale'}),
      );
      await request;
      expect(client.sessionId, 'session-B');
      client.close();
      final external = ApiClient(
        client: MockClient(
          (_) async => http.Response(
            '{}',
            200,
            headers: {'x-kg-session-id': 'external'},
          ),
        ),
      )..sessionId = 'main';
      await external.getRawVerified(Uri.parse('https://example.com'));
      expect(external.sessionId, 'main');
      external.close();
    },
  );

  test(
    'membership keeps concept benefits independent and handles unknown/expired dates',
    () {
      const concept = BusiVipInfo(
        isVip: true,
        busiType: 'concept',
        vipEndTime: '2099-01-01',
      );
      expect(
        hasMembership(const UserVipInfo(isVip: 0, busiVip: [concept])),
        isTrue,
      );
      expect(membershipName(concept), '酷狗概念版会员');
      expect(membershipValidity(null), contains('平台未提供'));
      expect(membershipActive(true, '2020-01-01'), isFalse);
      expect(
        membershipActive(true, '2026-10-12', now: DateTime(2026, 10, 12, 12)),
        isTrue,
      );
      expect(membershipExpiry('1900000000'), membershipExpiry('1900000000000'));
    },
  );

  test(
    '16 described presets, scene dynamics and actual-frequency interpolation',
    () {
      expect(audioEffectPresets, hasLength(16));
      expect(audioEffectPresets.map((p) => p.name).toSet(), hasLength(16));
      expect(
        audioEffectPresets.where((p) => p.group == AudioPresetGroup.scene),
        hasLength(6),
      );
      expect(
        audioEffectPresets.every(
          (p) =>
              p.levels.length == 10 &&
              p.effect.isNotEmpty &&
              p.useCase.isNotEmpty,
        ),
        isTrue,
      );
      expect(
        audioEffectPresets.firstWhere((p) => p.name == '夜间轻听').dynamics,
        'night',
      );
      expect(mapEqualizerGains([0, 400], [100, 400], [100, 200, 400]), [
        0,
        200,
        400,
      ]);
      expect(mapEqualizerGains([0, 400], [100, 400], [200], intensity: .5), [
        100,
      ]);
      expect(mapEqualizerGains([0, 400], [100, 400], [200], intensity: 0), [0]);
      expect(mapEqualizerGains([0, 400], [100, 400], [800], max: 300), [300]);
    },
  );

  testWidgets(
    'preset UI separates scenes and retains descriptions/intensity at narrow and landscape sizes',
    (tester) async {
      final player = EffectPlayer();
      addTearDown(player.dispose);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.binding.setSurfaceSize(const Size(393, 852));
      await tester.pumpWidget(
        MaterialApp(home: AudioEffectsPage(player: player)),
      );
      expect(
        find.byKey(const ValueKey('equalizer-presets-footer')).hitTestable(),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('equalizer-reset')).hitTestable(),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('equalizer-preset-selector')));
      await tester.pumpAndSettle();
      expect(find.text('音乐风格'), findsOneWidget);
      await tester.tap(find.text('使用场景'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('夜间轻听'));
      await tester.tap(find.text('夜间轻听'));
      await tester.pumpAndSettle();
      expect(player.selectedAudioPreset!.dynamics, 'night');
      expect(find.textContaining('安静段太轻'), findsOneWidget);
      expect(find.text('强度 100%'), findsOneWidget);
      await tester.binding.setSurfaceSize(const Size(852, 393));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('equalizer-presets-footer')).hitTestable(),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('equalizer-reset')).hitTestable(),
        findsOneWidget,
      );
      await tester.tap(find.text('预设'));
      await tester.pumpAndSettle();
      expect(find.text('音乐风格'), findsOneWidget);
      Navigator.of(tester.element(find.text('音乐风格'))).pop();
      await tester.pumpAndSettle();
      expect(player.selectedAudioPreset!.name, '夜间轻听');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'search shows only failed source status and preserves successful results',
    (tester) async {
      ThemeController();
      final client = ApiClient();
      final api = SearchApi(client);
      api.kugou = (_, _) async => [track('example')];
      api.netease = (_, _) async => throw StateError('offline');
      final player = PreviewPlayer();
      final auth = PreviewAuth();
      await tester.pumpWidget(
        MaterialApp(
          home: SearchPage(api: api, auth: auth, player: player),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'example');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.textContaining('酷狗：1 首'), findsNothing);
      expect(find.textContaining('网易云接口暂不可用'), findsOneWidget);
      expect(find.text('歌曲example'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      player.dispose();
      auth.dispose();
      client.close();
    },
  );
}
