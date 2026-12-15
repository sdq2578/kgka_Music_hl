// ignore_for_file: experimental_member_use

import 'dart:async';
import 'dart:convert';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:kgka_music_hl/controllers/player_controller.dart';
import 'package:kgka_music_hl/controllers/theme_controller.dart';
import 'package:kgka_music_hl/core/api_client.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/cache_service.dart';
import 'package:kgka_music_hl/services/music_api.dart';
import 'package:kgka_music_hl/services/music_audio_handler.dart';
import 'package:kgka_music_hl/services/playback_notification_settings.dart';
import 'package:kgka_music_hl/services/playback_routing_guard.dart';
import 'package:kgka_music_hl/ui/app_theme.dart';
import 'package:kgka_music_hl/ui/pages/audio_interruption_settings_page.dart';
import 'package:kgka_music_hl/ui/pages/home_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'enhancements_test.dart' as fx;
import 'fixtures/fake_audio_player.dart';
import 'home_navigation_test.dart' as nav;

class _FmApi extends _ControlledMusicApi {
  final fm = Completer<List<Song>>();

  @override
  Future<List<Song>> personalFm({
    String? hash,
    String? songId,
    int? playtime,
    bool isOverplay = false,
  }) => fm.future;
}

AudioDevice _device(bool isOutput) => AudioDevice(
  id: '1',
  name: 'd',
  type: isOutput ? AudioDeviceType.bluetoothA2dp : AudioDeviceType.usbAudio,
  isInput: !isOutput,
  isOutput: isOutput,
);

bool _connected(PlaybackRoutingGuard g, bool output) =>
    g.canAutoPlayOnDeviceConnected(
      autoPlaySettingEnabled: true,
      hasCurrentSong: true,
      isPlaying: false,
      addedDevices: {_device(output)},
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'home recommendation auto-start must respect persisted disconnect',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'player.disconnect_hold': true,
        'settings.auto_play_on_startup': true,
      });
      final api = _ControlledMusicApi();
      final audio = _ControlledAudioPlayer();
      final handler = MusicAudioHandler(player: audio);
      final controller = PlayerController(api, handler);
      final theme = ThemeController();
      final client = ApiClient();
      final feedApi = nav.NavigationApi(client);
      final cache = CacheService();
      final auth = fx.FeedAuth(feedApi, cache)..activate('A');
      final downloads = fx.FeedDownloads();
      final local = fx.FeedLocal();
      await tester.pump();
      await controller.settingsRestored;
      expect(controller.routingGuard.disconnectHold, isTrue);
      expect(controller.autoPlayOnStartupEnabled, isTrue);
      await tester.binding.setSurfaceSize(const Size(393, 852));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: HomePage(
              api: feedApi,
              auth: auth,
              player: controller,
              cache: cache,
              theme: theme,
              downloads: downloads,
              localMusic: local,
            ),
          ),
        ),
      );
      await nav.flush(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      for (final dispose in [
        controller.dispose,
        theme.dispose,
        client.close,
        auth.dispose,
        downloads.dispose,
        local.dispose,
      ]) {
        dispose();
      }
      await tester.pump(const Duration(seconds: 3));
      await tester.binding.setSurfaceSize(null);
      expect(audio.plays, 0);
    },
  );

  test('reconnection before call end must stay blocked', () {
    final g = PlaybackRoutingGuard()
      ..markInterruption(active: true)
      ..markDeviceDisconnected();
    expect(_connected(g, true), false);
    expect(g.inInterruption, isTrue);
  });

  test('input only USB must not trigger resume', () {
    final g = PlaybackRoutingGuard()..markDeviceDisconnected();
    expect(_connected(g, false), false);
  });

  for (final overlap in [false, true]) {
    test(
      overlap
          ? 'automatic next still works after quality change overtakes track load'
          : 'control - quality changed after track ready can auto advance',
      () async {
        final api = _ControlledMusicApi();
        final audio = _ControlledAudioPlayer();
        final handler = MusicAudioHandler(player: audio);
        final c = PlayerController(api, handler);
        addTearDown(() async {
          c.dispose();
          await handler.close();
        });
        await c.settingsRestored;
        final songs = [_onlineSong(1), _onlineSong(2), _onlineSong(3)];
        await c.playSong(songs.first, queue: songs);
        audio._playerStateController.add(
          PlayerState(true, ProcessingState.ready),
        );
        await fx.flush();
        expect(c.isPlaying, isTrue);

        final old = Completer<PlayUrl>();
        api.urlCompleters['hash_2'] = old;
        final change = c.next();
        await fx.flush();
        expect(c.isPreparing, isTrue);
        if (!overlap) {
          old.complete(const PlayUrl(url: '/tmp/old.mp3', hash: 'hash_2'));
          await change;
        }
        final quality = c.audioQuality == AudioQuality.high
            ? AudioQuality.standard
            : AudioQuality.high;
        api.urlCompleters['hash_2'] = Completer<PlayUrl>()
          ..complete(const PlayUrl(url: '/tmp/quality.mp3', hash: 'hash_2'));
        await c.setAudioQuality(quality, reloadCurrent: true);
        if (overlap) {
          old.complete(const PlayUrl(url: '/tmp/old.mp3', hash: 'hash_2'));
          await change;
        }
        expect(audio.playing, isTrue);
        expect(c.isPreparing, isFalse);
        expect(c.currentSong?.hash, 'hash_2');
        audio.processingState = ProcessingState.completed;
        audio._processingStateController.add(ProcessingState.completed);
        await Future<void>.delayed(const Duration(milliseconds: 180));
        expect(c.currentSong?.hash, 'hash_3');
      },
    );
  }

  const titles = {
    'FM': 'pausing via media session during FM fetch must persist',
    'DUCK': 'active navigation duck must remain across song changes',
    'URL': 'song URL failure should not play old audio with new title',
    'URL_CALL': 'source resolving after call begins must not start playback',
  };

  for (final scenario in ['FM', 'DUCK', 'URL', 'URL_CALL']) {
    test(titles[scenario]!, () async {
      final api = _FmApi();
      final audio = _ControlledAudioPlayer()..volume = .8;
      final handler = MusicAudioHandler(player: audio);
      final c = PlayerController(api, handler);
      addTearDown(() async {
        c.dispose();
        await handler.close();
      });
      await c.settingsRestored;

      if (scenario == 'FM') {
        expect(await c.startPersonalFm(initialSongs: [_onlineSong(1)]), true);
        final next = c.next();
        await fx.flush();
        await handler.pause();
        expect(audio.playing, false);
        expect(c.routingGuard.pauseReason, PlaybackPauseReason.manual);
        api.fm.complete([_onlineSong(2)]);
        await next;
        expect(audio.playing, false);
        return;
      }

      await c.playSong(_onlineSong(1));
      expect(audio.playing, true);
      if (scenario == 'DUCK') {
        await handler.handleInterruption(
          AudioInterruptionEvent(true, AudioInterruptionType.duck),
          autoResume: true,
        );
        expect(audio.volume, closeTo(.2, .001));
        await c.playSong(_onlineSong(2));
        expect(audio.volume, closeTo(.2, .001));
        return;
      }

      final pending = Completer<PlayUrl>();
      api.urlCompleters['hash_2'] = pending;
      final change = c.playSong(_onlineSong(2));
      if (scenario == 'URL') {
        pending.complete(const PlayUrl(url: '', hash: 'hash_2'));
        await change;
        expect(c.errorMessage, isNotNull);
        expect(audio.playing && audio.volume > 0, false);
        return;
      }

      c.routingGuard.markInterruption(active: true);
      await handler.handleInterruption(
        AudioInterruptionEvent(true, AudioInterruptionType.pause),
        autoResume: true,
      );
      expect(audio.playing, false);
      pending.complete(const PlayUrl(url: '/tmp/two.mp3', hash: 'hash_2'));
      await change;
      expect(audio.playing, false);
    });
  }

  testWidgets(
    'Android lock screen layout follows device preference until changed',
    (tester) async {
      const channel = MethodChannel('kgka_music_hl/playback_notification');
      final messenger = tester.binding.defaultBinaryMessenger;
      var lookups = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'preferFiveButtons');
        lookups++;
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final deviceDefault =
          await PlaybackNotificationSettings.preferFiveButtons();
      Future<PlayerController> createPlayer() async {
        final session = _TestSession();
        final handler = MusicAudioHandler(player: _EventPlayer())
          ..setFiveButtonControls(deviceDefault);
        final player = PlayerController(
          _FmApi(),
          handler,
          audioSession: session,
        );
        addTearDown(() async {
          player.dispose();
          await session.close();
        });
        await tester.pump();
        await player.settingsRestored;
        return player;
      }

      final player = await createPlayer();
      expect(player.fiveButtonControls, isTrue);
      expect(lookups, 1);
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(home: AudioInterruptionSettingsPage(player: player)),
      );
      final label = find.text('锁屏五键布局');
      await tester.scrollUntilVisible(label, 200);
      await tester.ensureVisible(label);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.replay_10_rounded), findsOneWidget);
      expect(find.byIcon(Icons.forward_10_rounded), findsOneWidget);
      expect(
        tester.getCenter(find.byIcon(Icons.play_circle_fill_rounded)).dx,
        closeTo(160, 1),
      );
      await tester.tap(label);
      await tester.pumpAndSettle();
      expect(player.fiveButtonControls, isFalse);
      expect(find.byIcon(Icons.forward_10_rounded), findsNothing);
      expect((await createPlayer()).fiveButtonControls, isFalse);
      expect(lookups, 1);
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  group('Playback event sequences', () {
    late _TestSession session;
    late _FmApi api;
    late _EventPlayer audio;
    late MusicAudioHandler handler;
    late PlayerController player;
    final songs = [_onlineSong(1), _onlineSong(2)];
    final headset = _device(true);
    const channel = MethodChannel('kgka_music_hl/playback_app_return');

    void scenario(String name, WidgetTesterCallback body) {
      testWidgets(name, (tester) async {
        session = _TestSession();
        api = _FmApi();
        audio = _EventPlayer()..volume = .8;
        handler = MusicAudioHandler(player: audio);
        player = PlayerController(api, handler, audioSession: session);
        final messenger = tester.binding.defaultBinaryMessenger;
        try {
          await tester.pump();
          await player.settingsRestored;
          expect(session.devices.hasListener, isTrue);
          await body(tester);
        } finally {
          messenger.setMockMethodCallHandler(channel, null);
          player.dispose();
          await session.close();
          await tester.pump();
        }
      });
    }

    Future<void> start(WidgetTester tester) async {
      session.updateDevices({headset});
      await tester.pump();
      await player.playSong(songs.first, queue: songs);
      await tester.pump();
      expect(player.isPlaying, isTrue);
    }

    Future<void> completeTrack(WidgetTester tester) async {
      audio.processingState = ProcessingState.completed;
      audio.emit();
      await tester.pump();
      // Windows waits 100 ms before touching the next audio source.
      await tester.pump(const Duration(milliseconds: 150));
    }

    test(
      'cache round trip preserves the track source independently of its ID',
      () {
        for (final source in SongSource.values) {
          final song = Song(
            id: '123',
            hash: 'opaque',
            title: 'Track',
            artist: 'Artist',
            source: source,
          );
          expect(Song.fromCache(song.toCache()).source, source);
        }
      },
    );

    scenario('old mixed queue restores local and NetEase tracks on startup', (
      tester,
    ) async {
      const path = '/storage/emulated/0/Music/example.wav';
      final queue = [
        {'id': path, 'hash': path},
        {'id': '123', 'hash': 'ne_123'},
        {'id': '124', 'hash': 'ne_123'},
        {'id': '125', 'hash': 'ne_125', 'isCloudDrive': true},
        {'id': '126', 'hash': 'ordinary', 'source': 'unknown'},
        {'id': r'D:\Music\local.wav', 'hash': r'D:\Music\local.wav'},
      ];
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('playback.current_song', jsonEncode(queue.first));
      await prefs.setString('playback.queue', jsonEncode(queue));
      await player.restoreQueueState();
      expect(player.currentSong?.source, SongSource.local);
      expect(player.queue.map((song) => song.source), [
        SongSource.local,
        SongSource.netease,
        SongSource.kugou,
        SongSource.kugou,
        SongSource.kugou,
        SongSource.local,
      ]);
      await player.prepareRestoredSong(autoPlay: true);
      await tester.pump();
      expect(audio.playing, isTrue);
      expect(handler.mediaItem.value?.id, path);
    });

    for (final mode in ['stable', 'disappeared', 'stale snapshot', 'manual']) {
      scenario('device reconnect: $mode', (tester) async {
        await start(tester);
        await player.setAutoPlayOnDeviceConnected(true);
        if (mode == 'manual') await handler.pause();
        session.noisy.add(null);
        session.updateDevices({});
        await tester.pump();
        expect(player.isPlaying, isFalse);
        expect(player.routingGuard.disconnectHold, isTrue);
        session.updateDevices({headset});
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 30));
        if (mode == 'disappeared') session.updateDevices({});
        if (mode == 'stale snapshot') session.current = {};
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        final stable = mode == 'stable';
        expect(audio.playing, stable);
        expect(player.routingGuard.disconnectHold, !stable);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('player.disconnect_hold') ?? false, !stable);
      });
    }

    scenario('last output disappears without a second noisy event', (
      tester,
    ) async {
      await start(tester);
      session.updateDevices({});
      await tester.pump();
      expect(audio.playing, isFalse);
      expect(player.routingGuard.disconnectHold, isTrue);
    });

    scenario('manual pause wins during device recheck', (tester) async {
      await start(tester);
      await player.setAutoPlayOnDeviceConnected(true);
      session.noisy.add(null);
      session.updateDevices({});
      await tester.pump();
      session.deviceQuery = Completer<Set<AudioDevice>>();
      session.updateDevices({headset});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 510));
      await handler.pause();
      session.deviceQuery!.complete({headset});
      await tester.pump();
      expect(audio.playing, isFalse);
      expect(player.routingGuard.pauseReason, PlaybackPauseReason.manual);
      expect(player.routingGuard.disconnectHold, isTrue);
    });

    for (final mode in ['normal', 'manual', 'unplug', 'call', 'single loop']) {
      scenario('completed event after $mode', (tester) async {
        await start(tester);
        if (mode == 'single loop') {
          player.playbackMode = PlaybackMode.singleLoop;
        }
        if (mode == 'manual' || mode == 'single loop') await handler.pause();
        if (mode == 'unplug') session.noisy.add(null);
        if (mode == 'call') session.focus(true, AudioInterruptionType.pause);
        await tester.pump();
        expect(player.isPlaying, mode == 'normal');
        await completeTrack(tester);
        expect(audio.playing, mode == 'normal');
        expect(player.currentSong, mode == 'normal' ? songs.last : songs.first);
        if (mode == 'unplug') {
          expect(player.routingGuard.disconnectHold, isTrue);
        }
        if (mode == 'call') expect(player.routingGuard.inInterruption, isTrue);
      });
    }

    for (final ongoing in [true, false]) {
      scenario('startup during active interruption: $ongoing', (tester) async {
        await player.setAutoPlayOnStartupEnabled(true);
        session.focus(true, AudioInterruptionType.pause);
        await tester.pump();
        if (!ongoing) session.focus(false, AudioInterruptionType.pause);
        await tester.pump();
        await player.playStartupRecommendation(songs);
        expect(audio.playing, !ongoing);
        expect(player.routingGuard.inInterruption, ongoing);
      });
    }

    for (final loading in [true, false]) {
      scenario('navigation duck while loading: $loading', (tester) async {
        await player.setAudioInterruptionEnabled(false);
        final gate = Completer<PlayUrl>();
        api.urlCompleters['hash_1'] = gate;
        final change = player.playSong(songs.first);
        const url = PlayUrl(url: '/tmp/track1.mp3', hash: 'hash_1');
        if (!loading) {
          gate.complete(url);
          await change;
        }
        session.focus(true, AudioInterruptionType.duck);
        await tester.pump();
        if (!loading) expect(audio.volume, closeTo(.2, .001));
        session.focus(false, AudioInterruptionType.duck);
        await tester.pump();
        if (loading) {
          gate.complete(url);
          await change;
        }
        expect(audio.playing, isTrue);
        expect(audio.volume, closeTo(.8, .001));
        expect(player.routingGuard.inInterruption, isFalse);
      });
    }

    scenario('a pending song starts ducked until navigation ends', (
      tester,
    ) async {
      final gate = Completer<PlayUrl>();
      api.urlCompleters['hash_1'] = gate;
      final load = player.playSong(songs.first);
      session.focus(true, AudioInterruptionType.duck);
      await tester.pump();
      gate.complete(const PlayUrl(url: '/tmp/track1.mp3', hash: 'hash_1'));
      await load;
      expect(audio.playing, isTrue);
      expect(audio.volume, closeTo(.2, .001));
      session.focus(false, AudioInterruptionType.duck);
      await tester.pump();
      expect(audio.volume, closeTo(.8, .001));
    });

    scenario('duck end cannot clear a call', (tester) async {
      await start(tester);
      session.focus(true, AudioInterruptionType.pause);
      session.focus(true, AudioInterruptionType.duck);
      session.focus(false, AudioInterruptionType.duck);
      await tester.pump();
      expect(player.routingGuard.inInterruption, isTrue);
      expect(audio.playing, isFalse);
    });

    for (final interrupted in [false, true]) {
      scenario('FM fills queue after external return: $interrupted', (
        tester,
      ) async {
        expect(
          await player.startPersonalFm(initialSongs: [songs.first]),
          isTrue,
        );
        await tester.pump();
        if (interrupted) {
          tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            channel,
            (call) async => call.method == 'consumeReturn',
          );
          player.setAppForeground(false);
          session.focus(true, AudioInterruptionType.unknown);
          await tester.pump();
          expect(audio.playing, isFalse);
          player.setAppForeground(true);
          await tester.pump();
          expect(audio.playing, isTrue);
        }
        api.fm.complete([songs.last]);
        await completeTrack(tester);
        expect(player.currentSong, songs.last);
        expect(player.routingGuard.inInterruption, isFalse);
      });
    }

    scenario('blocked return keeps the interruption active', (tester) async {
      await start(tester);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async => false,
      );
      player.setAppForeground(false);
      session.focus(true, AudioInterruptionType.unknown);
      await tester.pump();
      player.setAppForeground(true);
      await tester.pump();
      expect(audio.playing, isFalse);
      expect(player.routingGuard.inInterruption, isTrue);
    });

    scenario('lock screen pause then play waits for the new track', (
      tester,
    ) async {
      await start(tester);
      final gate = Completer<PlayUrl>();
      api.urlCompleters['hash_2'] = gate;
      final next = player.next();
      await handler.pause();
      await handler.play();
      expect(audio.playing, isFalse);
      gate.complete(const PlayUrl(url: '/tmp/track2.mp3', hash: 'hash_2'));
      await next;
      expect(audio.playing, isTrue);
      expect(handler.mediaItem.value?.title, songs.last.title);
    });

    scenario('media play retries only the failed song', (tester) async {
      await start(tester);
      api.urlCompleters['hash_2'] = Completer<PlayUrl>()
        ..complete(const PlayUrl(url: '', hash: 'hash_2'));
      await player.next();
      expect(audio.playing, isFalse);
      expect(player.errorMessage, isNotNull);
      expect(handler.mediaItem.value?.title, songs.last.title);
      expect(handler.sourceReady, isFalse);
      await handler.play();
      expect(audio.plays, 1);
      expect(audio.playing, isFalse);
      api.urlCompleters.clear();
      await handler.play();
      expect(audio.loads, 2);
      expect(audio.playing, isTrue);
      expect(handler.mediaItem.value?.title, songs.last.title);
      expect(player.currentSong, songs.last);
    });
  });
}

class _TestSession extends Fake implements AudioSession {
  final interruptions = StreamController<AudioInterruptionEvent>.broadcast();
  final noisy = StreamController<void>.broadcast();
  final devices = StreamController<Set<AudioDevice>>.broadcast();
  Set<AudioDevice> current = {};
  Completer<Set<AudioDevice>>? deviceQuery;

  @override
  Future<void> configure(AudioSessionConfiguration configuration) async {}

  @override
  Future<Set<AudioDevice>> getDevices({
    bool includeInputs = true,
    bool includeOutputs = true,
  }) async => deviceQuery == null ? current : await deviceQuery!.future;

  @override
  Stream<Set<AudioDevice>> get devicesStream => devices.stream;
  @override
  Stream<AudioInterruptionEvent> get interruptionEventStream =>
      interruptions.stream;
  @override
  Stream<void> get becomingNoisyEventStream => noisy.stream;

  void focus(bool begin, AudioInterruptionType type) =>
      interruptions.add(AudioInterruptionEvent(begin, type));

  void updateDevices(Set<AudioDevice> snapshot) {
    current = snapshot;
    devices.add(snapshot);
  }

  Future<void> close() async {
    await interruptions.close();
    await devices.close();
    await noisy.close();
  }
}

class _EventPlayer extends _ControlledAudioPlayer {
  @override
  void emit({bool? reportedPlaying}) {
    super.emit(reportedPlaying: reportedPlaying);
    _playerStateController.add(PlayerState(playing, processingState));
    _processingStateController.add(processingState);
  }
}

Song _onlineSong(int id) => Song(
  id: 'song_$id',
  hash: 'hash_$id',
  title: 'Track $id',
  artist: 'Artist $id',
  duration: const Duration(minutes: 3),
  source: SongSource.kugou,
);

class _ControlledMusicApi extends Fake implements MusicApi {
  final Map<String, Completer<PlayUrl>> urlCompleters = {};

  @override
  Future<PlayUrl> songUrl(
    Song song, {
    AudioQuality quality = AudioQuality.standard,
    bool hashOnly = false,
  }) {
    final completer = urlCompleters[song.hash];
    if (completer != null) return completer.future;
    return Future.value(PlayUrl(url: '/tmp/${song.hash}.mp3', hash: song.hash));
  }

  @override
  Future<SongClimax?> songClimax(String hash) async => null;

  @override
  Future<List<LyricLine>> lyrics(Song song) async => const [];

  @override
  Future<List<Song>> searchSongs(
    String keyword, {
    int page = 1,
    int pageSize = 30,
  }) async => const [];
}

class _ControlledAudioPlayer extends FakeAudioPlayer {
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration?>.broadcast();
  final _playingController = StreamController<bool>.broadcast();
  final _playerStateController = StreamController<PlayerState>.broadcast();
  final _processingStateController =
      StreamController<ProcessingState>.broadcast();
  final _sessionIdController = StreamController<int?>.broadcast();

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<Duration?> get durationStream => _durationController.stream;

  @override
  Stream<bool> get playingStream => _playingController.stream;

  @override
  Stream<PlayerState> get playerStateStream => _playerStateController.stream;

  @override
  Stream<ProcessingState> get processingStateStream =>
      _processingStateController.stream;

  @override
  Stream<int?> get androidAudioSessionIdStream => _sessionIdController.stream;

  @override
  int? get androidAudioSessionId => null;

  @override
  Future<Duration?> setUrl(
    String url, {
    Map<String, String>? headers,
    Duration? initialPosition,
    bool preload = true,
    dynamic tag,
  }) async {
    loads++;
    if (failLoad) throw PlayerException(0, 'Unable to read', 0);
    processingState = ProcessingState.ready;
    emit();
    return duration;
  }

  @override
  Future<void> setSpeed(double speed) async {
    this.speed = speed;
  }

  @override
  Future<void> dispose() async {
    await _positionController.close();
    await _durationController.close();
    await _playingController.close();
    await _playerStateController.close();
    await _processingStateController.close();
    await _sessionIdController.close();
    await super.dispose();
  }
}
