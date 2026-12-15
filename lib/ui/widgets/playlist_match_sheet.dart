import 'package:flutter/material.dart';

import '../../models/music_models.dart';
import '../../services/music_api.dart';

String importTrackDetails(String artist, Duration? duration, String? album) {
  final seconds = duration?.inSeconds;
  return [
    artist,
    if (seconds != null && seconds > 0)
      '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}',
    if (album?.isNotEmpty ?? false) album!,
  ].where((part) => part.isNotEmpty).join(' · ');
}

/// Selecting a result returns it to the importer; this sheet never writes.
class PlaylistMatchSheet extends StatefulWidget {
  const PlaylistMatchSheet({super.key, required this.api, required this.track});
  final MusicApi api;
  final ExternalPlaylistTrack track;

  @override
  State<PlaylistMatchSheet> createState() => _PlaylistMatchSheetState();
}

class _PlaylistMatchSheetState extends State<PlaylistMatchSheet> {
  late final TextEditingController _query;
  List<Song> _songs = [];
  bool _loading = false;
  String? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _query = TextEditingController(
      text: widget.track.originalTitle ?? widget.track.title,
    );
    _search();
  }

  @override
  void dispose() {
    _request++;
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _query.text.trim();
    if (query.isEmpty) return;
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
      _songs = [];
    });
    try {
      final songs = await widget.api
          .searchSongs(query, pageSize: 30)
          .timeout(const Duration(seconds: 20));
      if (!mounted || request != _request) return;
      final hashes = <String>{};
      setState(
        () => _songs = songs
            .where(
              (song) =>
                  song.source == SongSource.kugou &&
                  song.hash.isNotEmpty &&
                  hashes.add(song.hash.toLowerCase()),
            )
            .toList(),
      );
    } catch (_) {
      if (mounted && request == _request) {
        setState(() => _error = '搜索失败，请检查网络后重试。');
      }
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _select(Song song) async {
    final track = widget.track;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认歌曲版本'),
        content: SingleChildScrollView(
          child: Text(
            '原歌单：${track.title}\n'
            '${importTrackDetails(track.artist, track.duration, track.albumName)}\n\n'
            '将添加：${song.title}\n'
            '${importTrackDetails(song.artist, song.duration, song.albumName)}',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('返回选择'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认添加'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) Navigator.pop(context, song);
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track;
    final availableHeight =
        (MediaQuery.sizeOf(context).height * 0.85 -
                MediaQuery.viewInsetsOf(context).bottom)
            .clamp(160.0, double.infinity);
    final compact = availableHeight < 380;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          12 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SizedBox(
          height: availableHeight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!compact) ...[
                Text('选择匹配歌曲', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                Text(track.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                Text(
                  importTrackDetails(
                    track.artist,
                    track.duration,
                    track.albumName,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: _query,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  labelText: '搜索酷狗歌曲（可修改歌名或歌手）',
                  suffixIcon: IconButton(
                    tooltip: '搜索',
                    onPressed: _search,
                    icon: const Icon(Icons.search),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (!compact) const Text('请核对歌手、版本和时长后选择。'),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                    ? Center(child: Text(_error!))
                    : _songs.isEmpty
                    ? const Center(child: Text('没有搜索结果，请尝试其他歌名或歌手。'))
                    : ListView.builder(
                        itemCount: _songs.length,
                        itemBuilder: (context, index) {
                          final song = _songs[index];
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(song.title),
                            subtitle: Text(
                              importTrackDetails(
                                song.artist,
                                song.duration,
                                song.albumName,
                              ),
                            ),
                            trailing: const Icon(Icons.add_circle_outline),
                            onTap: () => _select(song),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
