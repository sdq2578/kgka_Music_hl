import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:kgka_music_hl/controllers/player_controller.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/music_api.dart';
import 'package:kgka_music_hl/services/music_audio_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/fake_audio_player.dart';

Song _onlineSong(int id) => Song(
  id: 'song_$id',
  hash: 'hash_$id',
  title: 'Track $id',
  artist: 'Artist $id',
  duration: const Duration(minutes: 3),
  source: SongSource.kugou,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('10 rapid track switches keep only the 10th track and ignore stale failures', () async {
    final api = _ControlledMusicApi();
    final audio = _ControlledAudioPlayer();
    final handler = MusicAudioHandler(player: audio);
    final controller = PlayerController(api, handler);
    addTearDown(() async {
      controller.dispose();
      await handler.close();
    });

    final gates = <String, Completer<PlayUrl>>{};
    for (var i = 1; i <= 10; i++) {
      final c = Completer<PlayUrl>();
      gates['hash_$i'] = c;
      api.urlCompleters['hash_$i'] = c;
    }

    final futures = <Future<void>>[];
    for (var i = 1; i <= 10; i++) {
      futures.add(controller.playSong(_onlineSong(i)));
    }

    // Complete 10th track first
    gates['hash_10']!.complete(
      const PlayUrl(url: '/tmp/track10.mp3', hash: 'hash_10'),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));

    // Stale tracks 1..9 fail or complete late
    for (var i = 1; i <= 9; i++) {
      if (i.isEven) {
        gates['hash_$i']!.completeError(Exception('network timeout $i'));
      } else {
        gates['hash_$i']!.complete(
          PlayUrl(url: '/tmp/track$i.mp3', hash: 'hash_$i'),
        );
      }
    }
    await Future.wait(futures);

    expect(controller.currentSong?.hash, 'hash_10');
    expect(controller.errorMessage, isNull);
    expect(controller.isPreparing, isFalse);
    expect(audio.playing, isTrue);
  });

  test('bluetooth disconnect during async track load prevents auto-play', () async {
    final api = _ControlledMusicApi();
    final audio = _ControlledAudioPlayer();
    final handler = MusicAudioHandler(player: audio);
    final controller = PlayerController(api, handler);
    addTearDown(() async {
      controller.dispose();
      await handler.close();
    });

    final gate = Completer<PlayUrl>();
    api.urlCompleters['hash_1'] = gate;

    final loading = controller.playSong(_onlineSong(1));
    await Future<void>.delayed(Duration.zero);
    expect(controller.isPreparing, isTrue);

    // Simulate bluetooth disconnect while loading
    controller.routingGuard.markDeviceDisconnected();
    await controller.togglePlay(); // simulate immediate pause intent on disconnect

    gate.complete(const PlayUrl(url: '/tmp/track1.mp3', hash: 'hash_1'));
    await loading;

    expect(audio.playing, isFalse);
    expect(controller.isPreparing, isFalse);
  });

  test('manual pause during quality switch keeps playback paused', () async {
    final api = _ControlledMusicApi();
    final audio = _ControlledAudioPlayer();
    final handler = MusicAudioHandler(player: audio);
    final controller = PlayerController(api, handler);
    addTearDown(() async {
      controller.dispose();
      await handler.close();
    });

    api.urlCompleters['hash_1'] = Completer<PlayUrl>()
      ..complete(const PlayUrl(url: '/tmp/standard.mp3', hash: 'hash_1'));
    await controller.playSong(_onlineSong(1));
    expect(audio.playing, isTrue);

    final highGate = Completer<PlayUrl>();
    api.urlCompleters['hash_1'] = highGate;
    final switching = controller.setAudioQuality(
      AudioQuality.high,
      reloadCurrent: true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(controller.isPreparing, isTrue);

    // User manually pauses while quality is switching
    await controller.togglePlay();
    expect(audio.playing, isFalse);

    highGate.complete(const PlayUrl(url: '/tmp/high.mp3', hash: 'hash_1'));
    await switching;

    expect(audio.playing, isFalse);
    expect(controller.isPreparing, isFalse);
  });

  test('disconnect hold persisted before restart blocks startup auto-play', () async {
    SharedPreferences.setMockInitialValues({
      'player.disconnect_hold': true,
      'settings.auto_play_on_startup': true,
    });
    final api = _ControlledMusicApi();
    final audio = _ControlledAudioPlayer();
    final handler = MusicAudioHandler(player: audio);
    final controller = PlayerController(api, handler);
    addTearDown(() async {
      controller.dispose();
      await handler.close();
    });

    await Future<void>.delayed(const Duration(milliseconds: 20));
    controller.currentSong = const Song(
      id: '/tmp/local.mp3',
      hash: 'local_1',
      title: 'Local',
      artist: 'Artist',
      duration: Duration(minutes: 3),
      source: SongSource.local,
    );
    controller.queue = [controller.currentSong!];

    await controller.prepareRestoredSong(autoPlay: true);
    expect(audio.playing, isFalse);
    expect(controller.routingGuard.disconnectHold, isTrue);
  });

  test('switching from playing song to .mgg2 stops audio and blocks resume', () async {
    final api = _ControlledMusicApi();
    final audio = _ControlledAudioPlayer();
    final handler = MusicAudioHandler(player: audio);
    final controller = PlayerController(api, handler);
    addTearDown(() async {
      controller.dispose();
      await handler.close();
    });

    await controller.playSong(
      const Song(
        id: '/tmp/valid.mp3',
        hash: 'valid',
        title: 'Valid',
        artist: 'Artist',
        duration: Duration(minutes: 3),
        source: SongSource.local,
      ),
    );
    expect(audio.playing, isTrue);

    await controller.playSong(
      const Song(
        id: '/Music/林忆莲-词不达意[mqms2].mgg2',
        hash: 'mgg2',
        title: '词不达意',
        artist: '林忆莲',
        duration: Duration.zero,
        source: SongSource.local,
      ),
    );

    expect(audio.playing, isFalse);
    expect(controller.errorMessage, contains('QQ 音乐'));
    await handler.play();
    expect(audio.playing, isFalse);
  });

  test('bluetooth disconnect during active call keeps playback paused after hangup', () async {
    final api = _ControlledMusicApi();
    final audio = _ControlledAudioPlayer();
    final handler = MusicAudioHandler(player: audio);
    final controller = PlayerController(api, handler);
    addTearDown(() async {
      controller.dispose();
      await handler.close();
    });

    await controller.playSong(
      const Song(
        id: '/tmp/valid.mp3',
        hash: 'valid',
        title: 'Valid',
        artist: 'Artist',
        duration: Duration(minutes: 3),
        source: SongSource.local,
      ),
    );
    expect(audio.playing, isTrue);

    // Call begins
    controller.routingGuard.markInterruption(active: true);
    await handler.handleInterruption(
      AudioInterruptionEvent(true, AudioInterruptionType.pause),
      autoResume: true,
    );
    expect(audio.playing, isFalse);

    // Bluetooth disconnects during call
    controller.routingGuard.markDeviceDisconnected();
    await handler.pause(manual: false);

    // Call ends
    controller.routingGuard.markInterruption(active: false);
    await handler.handleInterruption(
      AudioInterruptionEvent(false, AudioInterruptionType.pause),
      autoResume: true,
    );
    expect(audio.playing, isFalse);
  });
}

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
  final _processingStateController = StreamController<ProcessingState>.broadcast();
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
