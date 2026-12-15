import 'package:flutter/material.dart';

import '../../controllers/auth_controller.dart';
import '../../models/music_models.dart';
import 'artwork.dart';

/// Both library rows and playlist headers share the same account-scoped cover.
class PlaylistArtwork extends StatefulWidget {
  const PlaylistArtwork({
    super.key,
    required this.auth,
    required this.playlist,
    required this.size,
    this.borderRadius = 8,
  });
  final AuthController auth;
  final PlaylistSummary playlist;
  final double size;
  final double borderRadius;

  @override
  State<PlaylistArtwork> createState() => _PlaylistArtworkState();
}

class _PlaylistArtworkState extends State<PlaylistArtwork> {
  String _identity = '';
  Future<String?>? _cover;
  PlaylistSummary get _playlist =>
      widget.auth.findUserPlaylist(widget.playlist) ?? widget.playlist;

  @override
  void initState() {
    super.initState();
    widget.auth.addListener(_changed);
    _resolve();
  }

  void _resolve() {
    final playlist = _playlist;
    final account = widget.auth.session?.userId ?? '';
    final identity =
        '$account:${playlist.id}:${playlist.songCount}:${playlist.coverUrl}:${widget.auth.playlistCoverRevision}';
    if (identity == _identity) return;
    _identity = identity;
    _cover = widget.auth.playlistCovers.resolve(account, playlist);
  }

  void _changed() {
    if (mounted) setState(_resolve);
  }

  @override
  void didUpdateWidget(PlaylistArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.auth != widget.auth) {
      oldWidget.auth.removeListener(_changed);
      widget.auth.addListener(_changed);
    }
    _resolve();
  }

  @override
  void dispose() {
    widget.auth.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    key: ValueKey(_identity),
    future: _cover,
    initialData: _playlist.coverUrl,
    builder: (context, snapshot) => Artwork(
      url: snapshot.data,
      size: widget.size,
      borderRadius: widget.borderRadius,
    ),
  );
}
