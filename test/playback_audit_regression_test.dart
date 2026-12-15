// ignore_for_file: experimental_member_use

import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:kgka_music_hl/controllers/player_controller.dart';
import 'package:kgka_music_hl/controllers/theme_controller.dart';
import 'package:kgka_music_hl/core/api_client.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/cache_service.dart';
import 'package:kgka_music_hl/services/music_api.dart';
import 'package:kgka_music_hl/services/music_audio_handler.dart';
import 'package:kgka_music_hl/services/playback_routing_guard.dart';
import 'package:kgka_music_hl/ui/app_theme.dart';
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
