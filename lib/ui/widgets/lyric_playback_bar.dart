import 'package:flutter/material.dart';

import '../../controllers/player_controller.dart';
import 'lyric_offset_sheet.dart';

/// Kept outside the scrolling lyrics so playback remains within reach.
class LyricPlaybackBar extends StatelessWidget {
  const LyricPlaybackBar({super.key, required this.player, this.leading});

  final PlayerController player;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final offsetMs = player.lyricOffsetMs;
        final hasSong = player.currentSong != null;
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              ?leading,
              if (leading != null) const SizedBox(width: 6),
              if (hasSong)
                InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => showLyricOffsetSheet(context, player: player),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: offsetMs != 0
                          ? const Color(0xFF8AB4F8).withValues(alpha: 0.24)
                          : Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: offsetMs != 0
                            ? const Color(0xFF8AB4F8).withValues(alpha: 0.6)
                            : Colors.white24,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.timer_outlined,
                          size: 16,
                          color: offsetMs != 0
                              ? const Color(0xFF8AB4F8)
                              : Colors.white70,
                        ),
                        if (offsetMs != 0) ...[
                          const SizedBox(width: 4),
                          Text(
                            formatLyricOffsetBadge(offsetMs),
                            style: const TextStyle(
                              color: Color(0xFF8AB4F8),
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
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
        );
      },
    );
  }
}
