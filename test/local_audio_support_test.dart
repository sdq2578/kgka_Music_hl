import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/local_audio_support.dart';
import 'package:kgka_music_hl/services/music_audio_handler.dart';

import 'fixtures/fake_audio_player.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'recognizes the reported MGG2 filename and explains the restriction',
    () {
      final issue = unsupportedLocalAudio('/Music/林忆莲-词不达意[mqms2].mgg2')!;
      expect(issue.fileName, '林忆莲-词不达意[mqms2].mgg2');
      expect(issue.provider, 'QQ 音乐');
      expect(issue.message, contains('修改后缀无效'));
      expect(localPlaybackError(issue), issue.message);
    },
  );

  test('recognizes proprietary suffixes case-insensitively', () {
    for (final extension in [
      'MGG2',
      'mgg1',
      'mggl',
      'mflac0',
      'mflac',
      'qmc0',
      'qmcflac',
      'qmcogg',
      'kgm',
      'kgma',
      'vpr',
      'ncm',
      'kwm',
    ]) {
      expect(
        unsupportedLocalAudio('C:\\Music\\song.$extension'),
        isNotNull,
        reason: extension,
      );
    }
  });

  test(
    'does not reject ordinary audio, names containing mgg2, or unknown suffixes',
    () {
      for (final path in [
        '/Music/林忆莲.mp3',
        '/Music/song.flac',
        '/Music/song.mgg2.ogg',
        '/mgg2/MGG2.wav',
        '/Music/song.opus',
        '/Music/song.m4a',
        '/Music/song.weird',
        '/Music/untitled',
      ]) {
        expect(unsupportedLocalAudio(path), isNull, reason: path);
      }
    },
  );

  test(
    'scan separates encrypted files but keeps ordinary files with missing metadata',
    () {
      final result = LocalMusicScanResult.fromRows([
        {'filePath': '/Music/林忆莲-词不达意[mqms2].mgg2', 'duration': 0},
        {'filePath': '/Music/林忆莲-词不达意[mqms2].mgg2', 'duration': 0},
        {
          'filePath': '/Music/unknown.mp3',
          'artist': '<unknown>',
          'duration': 0,
        },
        {'filePath': '/Music/valid.flac', 'duration': 123000},
        {'filePath': ''},
        null,
      ]);
      expect(result.skipped, hasLength(1));
      expect(result.songs.map((s) => s.id), [
        '/Music/unknown.mp3',
        '/Music/valid.flac',
      ]);
      expect(result.songs.first.duration, Duration.zero);
      expect(result.songs.last.duration, const Duration(seconds: 123));
    },
  );

  const valid = Song(
    id: '/Music/song.mp3',
    hash: '/Music/song.mp3',
    title: '测试',
    artist: '测试',
    source: SongSource.local,
  );
  const encrypted = Song(
    id: '/Music/song.mgg2',
    hash: '/Music/song.mgg2',
    title: '加密文件',
    artist: '<unknown>',
    source: SongSource.local,
  );

  test(
    'an old queued MGG2 stops previous audio and cannot resume it via system play',
    () async {
      final audio = FakeAudioPlayer();
      final handler = MusicAudioHandler(player: audio);
      addTearDown(handler.close);
      await handler.loadSong(
        song: valid,
        url: valid.id,
        queueSongs: [valid],
        queueIndex: 0,
      );
      await handler.play();
      expect(audio.playing, isTrue);
      await expectLater(
        handler.loadSong(
          song: encrypted,
          url: encrypted.id,
          queueSongs: [valid, encrypted],
          queueIndex: 1,
        ),
        throwsA(isA<UnsupportedLocalAudio>()),
      );
      expect(
        audio.loads,
        1,
        reason: 'do not send encrypted bytes to the decoder',
      );
      expect(audio.playing, isFalse);
      await handler.play();
      expect(
        audio.plays,
        1,
        reason: 'do not resume the previous source under the new title',
      );
      await handler.loadSong(
        song: valid,
        url: valid.id,
        queueSongs: [valid],
        queueIndex: 0,
      );
      await handler.play();
      expect(audio.playing, isTrue, reason: 'next valid song must still work');
    },
  );

  test(
    'ordinary decoder failures can recover after reloading a valid file',
    () async {
      final audio = FakeAudioPlayer()..failLoad = true;
      final handler = MusicAudioHandler(player: audio);
      addTearDown(handler.close);
      await expectLater(
        handler.loadSong(
          song: valid,
          url: valid.id,
          queueSongs: [valid],
          queueIndex: 0,
        ),
        throwsA(isA<PlayerException>()),
      );
      await handler.play();
      expect(audio.plays, 0);
      audio.failLoad = false;
      await handler.loadSong(
        song: valid,
        url: valid.id,
        queueSongs: [valid],
        queueIndex: 0,
      );
      await handler.play();
      expect(audio.plays, 1);
    },
  );
}
