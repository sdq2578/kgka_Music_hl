import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:kgka_music_hl/controllers/player_controller.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/music_api.dart';
import 'package:kgka_music_hl/services/music_audio_handler.dart';
import 'package:kgka_music_hl/ui/widgets/lyric_offset_sheet.dart';
import 'package:kgka_music_hl/ui/widgets/lyric_playback_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/fake_audio_player.dart';

Song _song(String id) => Song(
  id: id,
  hash: 'hash_$id',
  title: 'Song $id',
  artist: 'Artist $id',
  duration: const Duration(minutes: 3),
  source: SongSource.kugou,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('per-song lyric offset is isolated, clamped to ±5s, and persisted', () async {
    final api = _StubMusicApi();
    final audio = _StubAudioPlayer();
    final handler = MusicAudioHandler(player: audio);
    final controller = PlayerController(api, handler);
    await controller.settingsRestored;

    final songA = _song('a');
    final songB = _song('b');
    await controller.playSong(songA);
    await controller.setLyricOffsetMs(2500);
    expect(controller.lyricOffsetMs, 2500);

    // Clamping beyond ±5000ms
    await controller.setLyricOffsetMs(9000);
    expect(controller.lyricOffsetMs, 5000);
    await controller.setLyricOffsetMs(-9000);
    expect(controller.lyricOffsetMs, -5000);
    await controller.setLyricOffsetMs(2500);

    // Switching to song B resets effective offset to 0 without losing song A's offset
    await controller.playSong(songB);
    expect(controller.lyricOffsetMs, 0);
    await controller.adjustLyricOffsetMs(-1000);
    expect(controller.lyricOffsetMs, -1000);

    await controller.playSong(songA);
    expect(controller.lyricOffsetMs, 2500);

    // Persists across PlayerController restart
    controller.dispose();
    final restarted = PlayerController(api, handler);
    await restarted.settingsRestored;
    restarted.currentSong = songA;
    expect(restarted.lyricOffsetMs, 2500);
    restarted.currentSong = songB;
    expect(restarted.lyricOffsetMs, -1000);
    restarted.dispose();
    await handler.close();
  });

  test('lyricPosition clamps to zero, updates activeLyricIndex, and compensates seek', () async {
    final api = _StubMusicApi();
    final audio = _StubAudioPlayer();
    final handler = MusicAudioHandler(player: audio);
    final controller = PlayerController(api, handler);
    addTearDown(() async {
      controller.dispose();
      await handler.close();
    });
    await controller.settingsRestored;

    await controller.playSong(_song('sync'));
    controller.lyrics = const [
      LyricLine(time: Duration(seconds: 0), text: 'line 0'),
      LyricLine(time: Duration(seconds: 5), text: 'line 1'),
      LyricLine(time: Duration(seconds: 10), text: 'line 2'),
    ];
    controller.duration = const Duration(minutes: 3);
    await controller.seek(const Duration(seconds: 7));
    expect(controller.activeLyricIndex, 1);

    // Positive offset delays lyrics: 7s - 3s = 4s => still line 0
    await controller.setLyricOffsetMs(3000);
    expect(controller.lyricPosition, const Duration(seconds: 4));
    expect(controller.activeLyricIndex, 0);

    // Very large delay at early position clamps to zero instead of negative
    await controller.seek(const Duration(seconds: 1));
    await controller.setLyricOffsetMs(5000);
    expect(controller.lyricPosition, Duration.zero);

    // Tapping line 2 (10s) with +2s delay seeks actual audio to 12s
    await controller.setLyricOffsetMs(2000);
    await controller.seekToLyricTime(const Duration(seconds: 10));
    expect(audio.position, const Duration(seconds: 12));
  });

  testWidgets('LyricPlaybackBar opens offset sheet and updates badge', (tester) async {
    final api = _StubMusicApi();
    final audio = _StubAudioPlayer();
    final handler = MusicAudioHandler(player: audio);
    final controller = PlayerController(api, handler);
    await controller.settingsRestored;
    await controller.playSong(_song('ui'));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: LyricPlaybackBar(player: controller),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.timer_outlined));
    await tester.pumpAndSettle();

    expect(find.text('歌词快慢调整'), findsOneWidget);
    await tester.tap(find.text('+1s'));
    await tester.pumpAndSettle();
    expect(controller.lyricOffsetMs, 1000);
    expect(formatLyricOffsetLabel(controller.lyricOffsetMs), '延后 1.0s');
    expect(find.text('+1.0s'), findsOneWidget);

    await tester.tap(find.text('重置'));
    await tester.pumpAndSettle();
    expect(controller.lyricOffsetMs, 0);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
}

class _StubMusicApi extends Fake implements MusicApi {
  @override
  Future<PlayUrl> songUrl(
    Song song, {
    AudioQuality quality = AudioQuality.standard,
    bool hashOnly = false,
  }) async => PlayUrl(url: '/tmp/${song.hash}.mp3', hash: song.hash);

  @override
  Future<SongClimax?> songClimax(String hash) async => null;

  @override
  Future<List<LyricLine>> lyrics(Song song) async => const [];
}

class _StubAudioPlayer extends FakeAudioPlayer {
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
