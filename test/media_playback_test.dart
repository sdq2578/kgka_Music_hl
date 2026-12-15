import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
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
}
