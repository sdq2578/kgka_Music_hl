import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/playlist_export.dart';

void main() {
  test('playlistExportFileName sanitizes illegal chars and trims length', () {
    expect(playlistExportFileName(''), '歌单.txt');
    expect(playlistExportFileName('  ...  '), '歌单.txt');
    expect(playlistExportFileName('a/b:c*d?e"f<g>h|i'), '歌单 - a_b_c_d_e_f_g_h_i.txt');
    final longName = '歌' * 80;
    final result = playlistExportFileName(longName);
    expect(result, startsWith('歌单 - '));
    expect(result, endsWith('.txt'));
    expect(result.runes.length, lessThanOrEqualTo(70));
  });

  test('encodePlaylistExport formats header, order, escaped fields and durations', () {
    const songs = [
      Song(
        id: '1',
        hash: 'h1',
        title: 'Track\tOne',
        artist: 'Artist\nA\\B',
        duration: Duration(minutes: 3, seconds: 5),
        source: SongSource.kugou,
      ),
      Song(
        id: '2',
        hash: 'h2',
        title: 'Long Song',
        artist: 'Artist B',
        duration: Duration(hours: 1, minutes: 2, seconds: 3, milliseconds: 45),
        source: SongSource.kugou,
      ),
      Song(
        id: '3',
        hash: 'h3',
        title: 'Unknown Duration',
        artist: 'Artist C',
        duration: Duration.zero,
        source: SongSource.local,
      ),
    ];

    final decoded = utf8.decode(encodePlaylistExport(songs));
    final lines = decoded.split('\r\n');
    expect(lines[0], '序号\t歌名\t歌手\t时长');
    expect(lines[1], r'1	Track\tOne	Artist\nA\\B	03:05');
    expect(lines[2], '2\tLong Song\tArtist B\t1:02:03.045');
    expect(lines[3], '3\tUnknown Duration\tArtist C\t00:00');
  });
}
