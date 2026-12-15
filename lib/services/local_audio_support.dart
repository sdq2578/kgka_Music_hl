import '../models/music_models.dart';

/// Known proprietary formats are not playable by the app's audio decoder.
/// This is deliberately not an allowlist: a missing duration or an unfamiliar
/// extension alone does not prove that an otherwise valid recording is broken.
class UnsupportedLocalAudio implements Exception {
  const UnsupportedLocalAudio(this.path, this.extension, this.provider);

  final String path;
  final String extension;
  final String provider;

  String get fileName => path.replaceAll('\\', '/').split('/').last;
  String get message =>
      '.$extension 是$provider的加密格式，KA Music 暂不支持。'
      '请使用$provider播放，或换用普通 MP3、FLAC 等音频文件；修改后缀无效。';

  @override
  String toString() => message;
}

UnsupportedLocalAudio? unsupportedLocalAudio(String path) {
  final name = path.replaceAll('\\', '/').split('/').last;
  final dot = name.lastIndexOf('.');
  if (dot < 0) return null;
  final extension = name.substring(dot + 1).toLowerCase();
  final String provider;
  if (RegExp(
    r'^(mgg[0-9l]*|mflac[0-9l]*|mmp4|qmc([0-9]+|flac|ogg)?|bkc(mp3|flac))$',
  ).hasMatch(extension)) {
    provider = 'QQ 音乐';
  } else if (const {'kgm', 'kgma', 'kgg', 'vpr'}.contains(extension)) {
    provider = '酷狗音乐';
  } else if (extension == 'ncm') {
    provider = '网易云音乐';
  } else if (extension == 'kwm') {
    provider = '酷我音乐';
  } else {
    return null;
  }
  return UnsupportedLocalAudio(path, extension, provider);
}

String localPlaybackError(Object error) {
  if (error is UnsupportedLocalAudio) return error.message;
  return '无法读取这首本地音频。请检查音频访问权限、文件是否已移动或损坏，'
      '以及文件是否为受支持的普通音频格式。';
}

class LocalMusicScanResult {
  LocalMusicScanResult.fromRows(List<dynamic> rows) {
    final seen = <String>{};
    for (final item in rows) {
      if (item is! Map) continue;
      final path = item['filePath'] as String? ?? '';
      if (path.isEmpty || !seen.add(path)) continue;
      final issue = unsupportedLocalAudio(path);
      if (issue != null) {
        skipped.add(issue);
        continue;
      }
      final durationMs = (item['duration'] as num?)?.toInt();
      songs.add(
        Song(
          id: path,
          hash: path,
          title: item['title'] as String? ?? '未知歌曲',
          artist: item['artist'] as String? ?? '未知艺人',
          coverUrl: item['albumArtUri'] as String?,
          duration: durationMs != null
              ? Duration(milliseconds: durationMs)
              : null,
          source: SongSource.local,
        ),
      );
    }
  }

  final List<Song> songs = [];
  final List<UnsupportedLocalAudio> skipped = [];
}
