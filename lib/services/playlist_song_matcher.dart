import '../models/music_models.dart';
import 'local_song_matcher.dart';

/// Cross-platform playlist matching. Lyric matching keeps its stricter policy.
class PlaylistSongMatcher {
  const PlaylistSongMatcher(this.track);
  final ExternalPlaylistTrack track;

  List<String> get queries {
    final artist = track.artist.replaceAll(RegExp(r'\s*[/、&;；]\s*'), ' ');
    return {
      [artist, track.title].where((s) => s.trim().isNotEmpty).join(' ').trim(),
      track.title.trim(),
      if (track.originalTitle != null) track.originalTitle!.trim(),
    }.where((s) => s.isNotEmpty).toList();
  }

  Song? match(List<Song> songs) {
    final identity = LocalSongIdentity(
      track.title,
      track.artist,
      track.duration,
    );
    if (track.artist.isEmpty && track.duration == null) {
      // Older NetEase parser responses only contain titles.
      for (final song in songs) {
        if (song.source == SongSource.kugou &&
            song.hash.isNotEmpty &&
            song.title.trim().toLowerCase() ==
                track.title.trim().toLowerCase()) {
          return song;
        }
      }
      return null;
    }
    final exact = identity.matchCandidates(songs);
    if (exact.isNotEmpty) return exact.first;

    // Translations in brackets can differ across catalogs (e.g. 重启/Reset).
    // Only allow this with the same album, singer, base title and <=3s duration.
    // A marked recording version must always match in full.
    final base = _baseTitle(track.title);
    final album = _normalize(track.albumName ?? '');
    if (album.isEmpty || track.artist.isEmpty || _hasVersion(track.title)) {
      return null;
    }
    final equivalent = <Song>[];
    for (final song in songs) {
      if (_hasVersion(song.title) ||
          _baseTitle(song.title) != base ||
          _normalize(song.albumName ?? '') != album ||
          track.duration == null ||
          song.duration == null ||
          track.duration! <= Duration.zero ||
          song.duration! <= Duration.zero ||
          (track.duration! - song.duration!).inMilliseconds.abs() > 3000) {
        continue;
      }
      // Reuse singer/source validation without losing the original result.
      if (LocalSongIdentity(
        song.title,
        track.artist,
        track.duration,
      ).matchCandidates([song]).isNotEmpty) {
        equivalent.add(song);
      }
    }
    equivalent.sort(
      (a, b) => (track.duration! - a.duration!).abs().compareTo(
        (track.duration! - b.duration!).abs(),
      ),
    );
    return equivalent.isEmpty ? null : equivalent.first;
  }

  static final _version = RegExp(
    r'live|remix|\bdj\b|acoustic|instrumental|karaoke|demo|cover|'
    r'version|ver\.|edit|mix|remaster|sped|slowed|speed|explicit|'
    r'tv\s*size|现场|演唱会|伴奏|翻唱|改编|片段|铃声|串烧|剪辑|'
    r'加速|降速|变速|纯音|不插电|重制|重录|清唱|合唱|独唱|版|典藏|'
    r'国语|粤语|日语|英语|韩语|mandarin|cantonese|japanese|english|korean',
    caseSensitive: false,
  );
  static bool _hasVersion(String title) => _version.hasMatch(title);
  static String _baseTitle(String title) => _normalize(
    title.replaceAll(RegExp(r'\([^)]*\)|（[^）]*）|\[[^\]]*\]|【[^】]*】'), ''),
  );
  static String _normalize(String text) => text.toLowerCase().replaceAll(
    RegExp(r'''[\s\-_.·,，。:：'"“”‘’!！?？()（）\[\]【】]'''),
    '',
  );
}
