import '../models/music_models.dart';
import 'music_api.dart';
import 'playlist_song_matcher.dart';

class PlaylistImportProgress {
  const PlaylistImportProgress({
    this.processed = 0,
    this.added = 0,
    this.duplicates = 0,
    this.unmatched = const [],
    this.unmatchedTracks = const [],
    this.failed = const [],
  });

  final int processed;
  final int added;
  final int duplicates;
  final List<String> unmatched;
  final List<ExternalPlaylistTrack> unmatchedTracks;
  final List<String> failed;
}

class PlaylistImportService {
  PlaylistImportService(this._api);
  final MusicApi _api;

  Future<Song?> match(
    ExternalPlaylistTrack track, {
    bool Function()? shouldCancel,
  }) async {
    final matcher = PlaylistSongMatcher(track);
    Object? searchError;
    for (final query in matcher.queries) {
      if (shouldCancel?.call() ?? false) return null;
      List<Song> songs;
      try {
        songs = await _api
            .searchSongs(query, pageSize: 30)
            .timeout(const Duration(seconds: 20));
      } catch (error) {
        searchError = error;
        continue;
      }
      if (shouldCancel?.call() ?? false) return null;
      final song = matcher.match(songs);
      if (song != null) return song;
    }
    // A failed lookup must remain retryable, not be presented as no catalog match.
    if (searchError != null) throw searchError;
    return null;
  }

  Future<PlaylistImportProgress> import({
    required String listId,
    required List<ExternalPlaylistTrack> tracks,
    required Set<String> existingHashes,
    required void Function(PlaylistImportProgress) onProgress,
    required bool Function() shouldCancel,
  }) async {
    final hashes = existingHashes.map((hash) => hash.toLowerCase()).toSet();
    final unmatched = <String>[];
    final unmatchedTracks = <ExternalPlaylistTrack>[];
    final failed = <String>[];
    var processed = 0;
    var added = 0;
    var duplicates = 0;
    PlaylistImportProgress snapshot() => PlaylistImportProgress(
      processed: processed,
      added: added,
      duplicates: duplicates,
      unmatched: List.unmodifiable(unmatched),
      unmatchedTracks: List.unmodifiable(unmatchedTracks),
      failed: List.unmodifiable(failed),
    );
    for (final track in tracks) {
      if (shouldCancel()) break;
      try {
        final song = await match(track, shouldCancel: shouldCancel);
        if (shouldCancel()) break;
        if (song == null) {
          unmatched.add(track.displayName);
          unmatchedTracks.add(track);
        } else if (hashes.contains(song.hash.toLowerCase())) {
          duplicates++;
        } else {
          // Do not time out a write: its outcome would be unknown, and a retry
          // could add it twice. Stop requests take effect after it finishes.
          await _api.addSongsToPlaylist(listId, [song]);
          hashes.add(song.hash.toLowerCase());
          added++;
        }
      } catch (_) {
        failed.add(track.displayName);
      }
      processed++;
      onProgress(snapshot());
    }
    return snapshot();
  }
}
