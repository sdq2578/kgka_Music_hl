import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/music_audio_handler.dart';
import 'package:kgka_music_hl/services/playback_app_return.dart';

import 'fixtures/fake_audio_player.dart';

const _song = Song(
  id: '/music/test.wav',
  hash: 'test',
  title: '测试曲',
  artist: '测试歌手',
  source: SongSource.local,
);

class _GatedAudioPlayer extends FakeAudioPlayer {
  Completer<void>? volumeChanged;
  Future<void>? volumeGate;

  @override
  Future<void> setVolume(double value) async {
    await super.setVolume(value);
    volumeChanged?.complete();
    await volumeGate;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _GatedAudioPlayer audio;
  late MusicAudioHandler handler;

  Future<void> load() => handler.loadSong(
    song: _song,
    url: _song.id,
    queueSongs: [_song],
    queueIndex: 0,
  );
  setUp(() async {
    audio = _GatedAudioPlayer();
    handler = MusicAudioHandler(player: audio);
    await load();
  });
  tearDown(() => handler.close());

  Future<void> interrupt({
    AudioInterruptionType type = AudioInterruptionType.unknown,
    bool auto = true,
  }) => handler.handleInterruption(
    AudioInterruptionEvent(true, type),
    autoResume: auto,
  );

  Future<void> returnToApp({bool allowed = true, bool auto = true}) {
    handler.setAppForeground(true);
    return handler.resumeOnAppReturn(
      autoResume: auto,
      canResume: () async => allowed,
    );
  }

  Future<void> leaveWhilePlaying() async {
    await handler.play();
    await handler.seek(const Duration(seconds: 24));
    handler.setAppForeground(false);
    await interrupt();
  }

  test(
    'permanent loss waits for intentional return and retains position',
    () async {
      await leaveWhilePlaying();
      await handler.handleInterruption(
        AudioInterruptionEvent(false, AudioInterruptionType.pause),
        autoResume: true,
      );
      expect(audio.playing, isFalse); // pausing a video alone does not resume
      await returnToApp();
      expect(audio.playing, isTrue);
      expect(audio.position, const Duration(seconds: 24));
      await returnToApp();
      expect(audio.plays, 2); // no repeated play/focus requests
    },
  );

  test(
    'transient loss can resume on return without a focus-gain event',
    () async {
      await handler.play();
      handler.setAppForeground(false);
      await interrupt(type: AudioInterruptionType.pause);
      await returnToApp();
      expect(audio.playing, isTrue);
      await handler.handleInterruption(
        AudioInterruptionEvent(false, AudioInterruptionType.pause),
        autoResume: true,
      );
      expect(audio.plays, 2);
    },
  );

  test(
    'repeated losses preserve return intent but not transient gain intent',
    () async {
      await handler.play();
      handler.setAppForeground(false);
      await interrupt(type: AudioInterruptionType.pause);
      await interrupt();
      await interrupt();
      await returnToApp();
      expect(audio.plays, 2);
    },
  );

  test('cold start and already paused music do not auto play', () async {
    await returnToApp();
    handler.setAppForeground(false);
    await interrupt();
    await returnToApp();
    expect(audio.plays, 0);
  });

  test(
    'uninterrupted background playback is not restarted on return',
    () async {
      await handler.play();
      handler.setAppForeground(false);
      await returnToApp();
      expect(audio.plays, 1);
    },
  );

  test(
    'manual pause or headphone disconnection cancels return intent',
    () async {
      await leaveWhilePlaying();
      await handler.pause(); // shared noisy / explicit pause path
      await returnToApp();
      expect(audio.plays, 1);
      expect(audio.playing, isFalse);
    },
  );

  test('stop and track replacement cancel return intent', () async {
    await leaveWhilePlaying();
    await handler.stop();
    await returnToApp();
    expect(audio.plays, 1);
    await load();
    await leaveWhilePlaying();
    await load();
    await returnToApp();
    expect(audio.plays, 2);
    expect(audio.playing, isFalse);
  });

  test(
    'skip commands cancel pending return before asynchronous loading',
    () async {
      await leaveWhilePlaying();
      await handler.skipToNext();
      await returnToApp();
      expect(audio.plays, 1);
      await leaveWhilePlaying();
      await handler.skipToPrevious();
      await returnToApp();
      expect(audio.plays, 2);
    },
  );

  test(
    'disabled setting is respected both at interruption and return',
    () async {
      await handler.play();
      handler.setAppForeground(false);
      await interrupt(auto: false);
      await returnToApp();
      expect(audio.plays, 1);
      await leaveWhilePlaying();
      await returnToApp(auto: false);
      await returnToApp();
      expect(audio.plays, 2);
    },
  );

  test(
    'unlock, notification drawer and active call rejection consume stale intent',
    () async {
      await leaveWhilePlaying();
      await returnToApp(allowed: false);
      handler.setAppForeground(false);
      await returnToApp(); // a later unrelated app trip must not resume old music
      expect(audio.plays, 1);
    },
  );

  test('manual pause during native checks wins', () async {
    await leaveWhilePlaying();
    final check = Completer<bool>();
    handler.setAppForeground(true);
    final returning = handler.resumeOnAppReturn(
      autoResume: true,
      canResume: () => check.future,
    );
    await handler.pause();
    check.complete(true);
    await returning;
    expect(audio.plays, 1);
  });

  test(
    'new interruption during native checks wins, next return may resume',
    () async {
      await leaveWhilePlaying();
      final check = Completer<bool>();
      handler.setAppForeground(true);
      final returning = handler.resumeOnAppReturn(
        autoResume: true,
        canResume: () => check.future,
      );
      await interrupt();
      check.complete(true);
      await returning;
      expect(audio.plays, 1);
      handler.setAppForeground(false);
      await returnToApp();
      expect(audio.plays, 2);
    },
  );

  test('leaving again during native checks cancels that return', () async {
    await leaveWhilePlaying();
    final check = Completer<bool>();
    handler.setAppForeground(true);
    final returning = handler.resumeOnAppReturn(
      autoResume: true,
      canResume: () => check.future,
    );
    handler.setAppForeground(false);
    check.complete(true);
    await returning;
    expect(audio.plays, 1);
  });

  test(
    'native check failure does not play or retain a stale return intent',
    () async {
      await leaveWhilePlaying();
      handler.setAppForeground(true);
      await handler.resumeOnAppReturn(
        autoResume: true,
        canResume: () async => throw PlatformException(code: 'unavailable'),
      );
      await returnToApp();
      expect(audio.plays, 1);
    },
  );

  test('completed track is not automatically replayed on return', () async {
    await leaveWhilePlaying();
    audio.processingState = ProcessingState.completed;
    await returnToApp();
    expect(audio.plays, 1);
  });

  test(
    'leaving during volume restoration cancels foreground fallback play',
    () async {
      audio.volume = .8;
      await handler.play();
      await interrupt(type: AudioInterruptionType.duck);
      handler.setAppForeground(false);
      await interrupt();
      final gate = Completer<void>();
      audio.volumeChanged = Completer<void>();
      audio.volumeGate = gate.future;
      final returning = returnToApp();
      await audio.volumeChanged!.future;
      handler.setAppForeground(false);
      gate.complete();
      await returning;
      expect(audio.volume, .8);
      expect(audio.plays, 1);
      expect(audio.playing, isFalse);
    },
  );

  const channel = MethodChannel('kgka_music_hl/playback_app_return');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  test(
    'native bridge returns only explicit true, handles missing/rejected checks',
    () async {
      expect(await PlaybackAppReturn.consume(), isFalse);
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'consumeReturn');
        return true;
      });
      expect(await PlaybackAppReturn.consume(), isTrue);
      messenger.setMockMethodCallHandler(channel, (_) async => null);
      expect(await PlaybackAppReturn.consume(), isFalse);
      messenger.setMockMethodCallHandler(channel, (_) async {
        throw PlatformException(code: 'unavailable');
      });
      expect(await PlaybackAppReturn.consume(), isFalse);
    },
  );
}
