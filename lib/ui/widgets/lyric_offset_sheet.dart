import 'package:flutter/material.dart';

import '../../controllers/player_controller.dart';

/// 格式化歌词偏移文案，供按钮角标与弹层标题复用。
String formatLyricOffsetLabel(int offsetMs) {
  if (offsetMs == 0) return '默认 0.0s';
  final seconds = (offsetMs.abs() / 1000).toStringAsFixed(1);
  return offsetMs > 0 ? '延后 ${seconds}s' : '提前 ${seconds}s';
}

/// 格式化紧凑角标文案，如 `+1.5s` / `-0.5s`。
String formatLyricOffsetBadge(int offsetMs) {
  final seconds = (offsetMs.abs() / 1000).toStringAsFixed(1);
  return offsetMs > 0 ? '+${seconds}s' : '-${seconds}s';
}

/// 弹出当前歌曲的歌词快慢调整面板（±5.0 秒，按单曲独立记忆）。
Future<void> showLyricOffsetSheet(
  BuildContext context, {
  required PlayerController player,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF1F1E24),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (context) => _LyricOffsetSheet(player: player),
  );
}

class _LyricOffsetSheet extends StatelessWidget {
  const _LyricOffsetSheet({required this.player});

  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    final maxMs = PlayerController.maxLyricOffsetMs;
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final offsetMs = player.lyricOffsetMs;
        final songTitle = player.currentSong?.title ?? '当前歌曲';
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.timer_outlined,
                      color: Colors.white,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '歌词快慢调整',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                    Text(
                      formatLyricOffsetLabel(offsetMs),
                      style: const TextStyle(
                        color: Color(0xFF8AB4F8),
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '《$songTitle》· 仅对当前歌曲生效并自动记忆（负值提前，正值延后）',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Text(
                      '-5s',
                      style: TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                    Expanded(
                      child: Slider(
                        min: -maxMs.toDouble(),
                        max: maxMs.toDouble(),
                        divisions: (maxMs * 2) ~/ 100,
                        value: offsetMs.toDouble().clamp(
                          -maxMs.toDouble(),
                          maxMs.toDouble(),
                        ),
                        label: formatLyricOffsetLabel(offsetMs),
                        onChanged: (value) {
                          final rounded = (value / 100).round() * 100;
                          player.setLyricOffsetMs(rounded);
                        },
                      ),
                    ),
                    const Text(
                      '+5s',
                      style: TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _StepChip(
                      label: '-1s',
                      onTap: () => player.adjustLyricOffsetMs(-1000),
                    ),
                    _StepChip(
                      label: '-0.5s',
                      onTap: () => player.adjustLyricOffsetMs(-500),
                    ),
                    _StepChip(
                      label: '重置',
                      highlighted: offsetMs != 0,
                      onTap: () => player.setLyricOffsetMs(0),
                    ),
                    _StepChip(
                      label: '+0.5s',
                      onTap: () => player.adjustLyricOffsetMs(500),
                    ),
                    _StepChip(
                      label: '+1s',
                      onTap: () => player.adjustLyricOffsetMs(1000),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StepChip extends StatelessWidget {
  const _StepChip({
    required this.label,
    required this.onTap,
    this.highlighted = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return ActionChip(
      label: Text(label),
      onPressed: onTap,
      backgroundColor: highlighted
          ? const Color(0xFF8AB4F8).withValues(alpha: 0.22)
          : Colors.white.withValues(alpha: 0.1),
      labelStyle: TextStyle(
        color: highlighted ? const Color(0xFF8AB4F8) : Colors.white,
        fontWeight: FontWeight.w500,
      ),
      side: BorderSide(
        color: highlighted
            ? const Color(0xFF8AB4F8).withValues(alpha: 0.5)
            : Colors.white24,
      ),
    );
  }
}
