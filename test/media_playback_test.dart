import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/music_audio_handler.dart';
import 'fixtures/fake_audio_player.dart';

const song = Song(
  id: '/music/test.wav',
  hash: 'test',
  title: '测试曲',
  artist: '测试歌手',
  source: SongSource.local,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeAudioPlayer audio;
  late MusicAudioHandler handler;
  setUp(() async {
    audio = FakeAudioPlayer();
    handler = MusicAudioHandler(player: audio);
    await handler.loadSong(
      song: song,
      url: song.id,
      queueSongs: [song],
      queueIndex: 0,
    );
  });
  tearDown(() => handler.close());
  Future<void> event(
    bool begin,
    AudioInterruptionType type, {
    bool auto = true,
  }) => handler.handleInterruption(
    AudioInterruptionEvent(begin, type),
    autoResume: auto,
  );

  test(
    'five native controls center the same transport keys without restarting',
    () async {
      await handler.play();
      await handler.seek(const Duration(seconds: 27));
      final loads = audio.loads;
      final plays = audio.plays;
      handler.setFiveButtonControls(true);
      final state = handler.playbackState.value;
      expect(state.controls.map((c) => c.action), [
        MediaAction.rewind,
        MediaAction.skipToPrevious,
        MediaAction.playPause,
        MediaAction.skipToNext,
        MediaAction.fastForward,
      ]);
      expect(state.androidCompactActionIndices, [1, 2, 3]);
      expect(state.controls[2].label, '暂停');
      expect(state.controls[2].androidIcon, 'drawable/ic_media_pause_circle');
      expect(audio.playing, isTrue);
      expect(audio.position, const Duration(seconds: 27));
      expect(audio.loads, loads);
      expect(audio.plays, plays);
      await handler.click();
      final paused = handler.playbackState.value;
      expect(paused.controls[2].label, '播放');
      expect(paused.controls[2].androidIcon, 'drawable/ic_media_play_circle');
      expect(paused.playing, isFalse);
      handler.setFiveButtonControls(false);
      final standard = handler.playbackState.value;
      expect(standard.androidCompactActionIndices, [0, 1, 2]);
      expect(standard.controls.map((c) => c.action), [
        MediaAction.skipToPrevious,
        MediaAction.playPause,
        MediaAction.skipToNext,
      ]);
      expect(audio.playing, isFalse);
      expect(audio.position, const Duration(seconds: 27));
    },
  );

  test(
    'lock screen rewind and forward use ten seconds and respect track limits',
    () async {
      handler.setFiveButtonControls(true);
      await handler.seek(const Duration(seconds: 3));
      await handler.rewind();
      expect(audio.position, Duration.zero);
      await handler.fastForward();
      expect(audio.position, const Duration(seconds: 10));
      await handler.seek(const Duration(seconds: 56));
      await handler.fastForward();
      expect(audio.position, audio.duration);
      await handler.rewind();
      expect(audio.position, const Duration(seconds: 50));
      expect(audio.playing, isFalse);
      await handler.invalidateSource();
      await handler.rewind();
      expect(audio.position, const Duration(seconds: 50));
    },
  );

  test(
    'media session uses atomic playing state even while derived getter is stale',
    () async {
      expect(audio.playing, isFalse);
      audio.emit(reportedPlaying: true);
      expect(handler.playbackState.value.playing, isTrue);
      expect(
        handler.playbackState.value.controls[1].action,
        MediaAction.playPause,
      );
      audio.playing = true;
      audio.emit(reportedPlaying: false);
      expect(handler.playbackState.value.playing, isFalse);
      expect(
        handler.playbackState.value.controls[1].androidIcon,
        MediaControl.play.androidIcon,
      );
      expect(
        handler.playbackState.value.systemActions,
        containsAll([
          MediaAction.skipToNext,
          MediaAction.skipToPrevious,
          MediaAction.seek,
        ]),
      );
    },
  );

  test(
    'standard media toggle pauses and resumes at the same position',
    () async {
      await handler.play();
      await handler.seek(const Duration(seconds: 17));
      await handler.click();
      expect(audio.playing, false);
      expect(
        handler.playbackState.value.controls[1].action,
        MediaAction.playPause,
      );
      await handler.click();
      expect(audio.playing, true);
      expect(audio.position, const Duration(seconds: 17));
      await handler.pause();
      expect(audio.playing, false);
      await handler.play();
      expect(audio.playing, true);
    },
  );

  test(
    'metadata retains decoded duration during lyric updates and seek updates position',
    () async {
      expect(handler.mediaItem.value!.duration, const Duration(seconds: 60));
      handler.updateLyricMetadata(lyricText: '一句歌词');
      expect(handler.mediaItem.value!.title, song.title);
      expect(handler.mediaItem.value!.duration, const Duration(seconds: 60));
      await handler.seek(const Duration(seconds: 20));
      expect(
        handler.playbackState.value.updatePosition,
        const Duration(seconds: 20),
      );
    },
  );

  test(
    'temporary interruption resumes once, without needing app foreground',
    () async {
      await handler.play();
      await event(true, AudioInterruptionType.pause);
      await event(
        true,
        AudioInterruptionType.pause,
      ); // repeated loss keeps intent
      expect(audio.playing, isFalse);
      await event(false, AudioInterruptionType.pause);
      expect(audio.playing, isTrue);
      await event(false, AudioInterruptionType.pause);
      expect(audio.plays, 2);
    },
  );

  test(
    'already paused playback and unpaired focus gain do not start music',
    () async {
      await event(false, AudioInterruptionType.pause);
      await event(true, AudioInterruptionType.pause);
      await event(false, AudioInterruptionType.pause);
      expect(audio.plays, 0);
    },
  );

  test('explicit pause from lock screen cancels pending auto resume', () async {
    await handler.play();
    await event(true, AudioInterruptionType.pause);
    await handler.pause(); // also used for unplugged headphones and sleep timer
    await event(false, AudioInterruptionType.pause);
    expect(audio.playing, isFalse);
    expect(audio.plays, 1);
  });

  test(
    'stop and track replacement cancel interrupted playback intent',
    () async {
      await handler.play();
      await event(true, AudioInterruptionType.pause);
      await handler.stop();
      await event(false, AudioInterruptionType.pause);
      expect(audio.plays, 1);
      await handler.loadSong(
        song: song,
        url: song.id,
        queueSongs: [song],
        queueIndex: 0,
      );
      await handler.play();
      await event(true, AudioInterruptionType.pause);
      await handler.loadSong(
        song: song,
        url: song.id,
        queueSongs: [song],
        queueIndex: 0,
      );
      await event(false, AudioInterruptionType.pause);
      expect(audio.plays, 2);
    },
  );

  test(
    'permanent or unknown interruption never resumes on focus gain alone',
    () async {
      await handler.play();
      await event(true, AudioInterruptionType.pause);
      await event(true, AudioInterruptionType.unknown);
      await event(false, AudioInterruptionType.pause);
      expect(audio.playing, isFalse);
      await handler.play();
      expect(audio.playing, isTrue);
    },
  );

  test('auto resume setting off is respected at beginning and end', () async {
    await handler.play();
    await event(true, AudioInterruptionType.pause, auto: false);
    await event(false, AudioInterruptionType.pause);
    expect(audio.playing, isFalse);
    await handler.play();
    await event(true, AudioInterruptionType.pause);
    await event(false, AudioInterruptionType.pause, auto: false);
    await event(false, AudioInterruptionType.pause);
    expect(audio.playing, isFalse);
  });

  test(
    'duck preserves original volume without amplifying duplicate end events',
    () async {
      audio.volume = .6;
      await handler.play();
      await event(true, AudioInterruptionType.duck);
      await event(true, AudioInterruptionType.duck);
      expect(audio.volume, closeTo(.15, .001));
      expect(audio.playing, isTrue);
      await event(false, AudioInterruptionType.duck);
      await event(false, AudioInterruptionType.duck);
      expect(audio.volume, .6);
    },
  );

  test('new focus loss while resuming cancels the old gain request', () async {
    await handler.play();
    await event(true, AudioInterruptionType.pause);
    final resume = event(false, AudioInterruptionType.pause);
    await event(true, AudioInterruptionType.pause);
    await resume;
    expect(audio.playing, isFalse);
    await event(false, AudioInterruptionType.pause);
    expect(audio.playing, isTrue);
  });

  test('pause during asynchronous resume wins over focus gain', () async {
    await handler.play();
    await event(true, AudioInterruptionType.pause);
    final resume = event(false, AudioInterruptionType.pause);
    await handler.pause();
    await resume;
    expect(audio.playing, isFalse);
  });

  test(
    'notification transport calls same next/previous queue and play controls',
    () async {
      var next = 0;
      var previous = 0;
      handler.attachTransportControls(
        onNext: () async {
          next++;
        },
        onPrevious: () async {
          previous++;
        },
      );
      await handler.skipToNext();
      await handler.skipToPrevious();
      await handler.play();
      expect(handler.playbackState.value.playing, isTrue);
      await handler.pause();
      expect(handler.playbackState.value.playing, isFalse);
      expect(next, 1);
      expect(previous, 1);
    },
  );

  test(
    'track switch mutes temporarily without pausing and restores actual volume',
    () async {
      final spy = _TrackSwitchSpyPlayer()..volume = 0.65;
      final trackHandler = MusicAudioHandler(player: spy);
      addTearDown(trackHandler.close);

      await trackHandler.loadSong(
        song: const Song(
          id: '/tmp/a.mp3',
          hash: 'a',
          title: 'A',
          artist: 'Artist',
          duration: Duration(minutes: 3),
          source: SongSource.local,
        ),
        url: '/tmp/a.mp3',
        queueSongs: const [],
        queueIndex: 0,
      );
      await trackHandler.play();
      spy.actions.clear();

      await trackHandler.loadSong(
        song: const Song(
          id: '/tmp/b.mp3',
          hash: 'b',
          title: 'B',
          artist: 'Artist',
          duration: Duration(minutes: 3),
          source: SongSource.local,
        ),
        url: '/tmp/b.mp3',
        queueSongs: const [],
        queueIndex: 0,
      );

      expect(spy.actions, contains('setVolume:0.0'));
      expect(spy.actions, isNot(contains('pause')));
      expect(spy.volume, closeTo(0.65, 0.001));
    },
  );

  test(
    'duck interruption during track switch preserves original volume after duck ends',
    () async {
      final spy = _TrackSwitchSpyPlayer()..volume = 0.8;
      final trackHandler = MusicAudioHandler(player: spy);
      addTearDown(trackHandler.close);
      final gate = Completer<void>();
      spy.loadGate = gate;

      final loading = trackHandler.loadSong(
        song: const Song(
          id: '/tmp/a.mp3',
          hash: 'a',
          title: 'A',
          artist: 'Artist',
          duration: Duration(minutes: 3),
          source: SongSource.local,
        ),
        url: '/tmp/a.mp3',
        queueSongs: const [],
        queueIndex: 0,
      );
      await Future<void>.delayed(Duration.zero);

      await trackHandler.handleInterruption(
        AudioInterruptionEvent(true, AudioInterruptionType.duck),
        autoResume: true,
      );
      gate.complete();
      await loading;
      expect(spy.volume, closeTo(0.2, 0.001));

      await trackHandler.handleInterruption(
        AudioInterruptionEvent(false, AudioInterruptionType.duck),
        autoResume: true,
      );
      expect(spy.volume, closeTo(0.8, 0.001));
    },
  );

  test(
    'stale loadSong failure does not stop or mute newer track',
    () async {
      final spy = _TrackSwitchSpyPlayer()..volume = 0.7;
      final trackHandler = MusicAudioHandler(player: spy);
      addTearDown(trackHandler.close);

      final firstGate = Completer<void>();
      spy.nextGate = firstGate;
      spy.failNextLoad = true;
      final firstLoad = trackHandler.loadSong(
        song: const Song(
          id: '/tmp/first.mp3',
          hash: 'first',
          title: 'First',
          artist: 'Artist',
          duration: Duration(minutes: 3),
          source: SongSource.local,
        ),
        url: '/tmp/first.mp3',
        queueSongs: const [],
        queueIndex: 0,
      );
      await Future<void>.delayed(Duration.zero);

      spy.nextGate = null;
      spy.failNextLoad = false;
      await trackHandler.loadSong(
        song: const Song(
          id: '/tmp/second.mp3',
          hash: 'second',
          title: 'Second',
          artist: 'Artist',
          duration: Duration(minutes: 3),
          source: SongSource.local,
        ),
        url: '/tmp/second.mp3',
        queueSongs: const [],
        queueIndex: 0,
      );
      await trackHandler.play();
      spy.actions.clear();

      firstGate.complete();
      await firstLoad;

      expect(spy.playing, isTrue);
      expect(spy.actions, isNot(contains('stop')));
      expect(spy.volume, closeTo(0.7, 0.001));
    },
  );
}

class _TrackSwitchSpyPlayer extends FakeAudioPlayer {
  final List<String> actions = [];
  Completer<void>? loadGate;
  Completer<void>? nextGate;
  bool failNextLoad = false;

  @override
  Future<void> pause() async {
    actions.add('pause');
    await super.pause();
  }

  @override
  Future<void> stop() async {
    actions.add('stop');
    await super.stop();
  }

  @override
  Future<void> setVolume(double value) async {
    actions.add('setVolume:$value');
    await super.setVolume(value);
  }

  @override
  Future<Duration?> setAudioSource(
    AudioSource source, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    final gate = nextGate ?? loadGate;
    final shouldFail = failNextLoad;
    nextGate = null;
    failNextLoad = false;
    if (gate != null) {
      await gate.future;
    }
    if (shouldFail) {
      throw PlayerException(0, 'stale load failed', 0);
    }
    return super.setAudioSource(
      source,
      preload: preload,
      initialIndex: initialIndex,
      initialPosition: initialPosition,
    );
  }
}
