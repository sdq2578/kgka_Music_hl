import 'package:flutter/material.dart';

import '../../controllers/player_controller.dart';

/// Kept outside the scrolling lyrics so playback remains within reach.
class LyricPlaybackBar extends StatelessWidget {
  const LyricPlaybackBar({super.key, required this.player, this.leading});

  final PlayerController player;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(
          children: [
            ?leading,
            const Spacer(),
            IconButton(
              tooltip: '上一首',
              color: Colors.white70,
              iconSize: 28,
              onPressed: player.previous,
              icon: const Icon(Icons.skip_previous_rounded),
            ),
            IconButton(
              tooltip: '下一首',
              color: Colors.white70,
              iconSize: 28,
              onPressed: player.next,
              icon: const Icon(Icons.skip_next_rounded),
            ),
            const SizedBox(width: 12),
            SizedBox.square(
              dimension: 56,
              child: IconButton.filled(
                tooltip: player.isPlaying ? '暂停' : '播放',
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF29221C),
                ),
                iconSize: 34,
                onPressed: player.togglePlay,
                icon: Icon(
                  player.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
