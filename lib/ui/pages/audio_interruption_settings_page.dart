import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import '../design_tokens.dart';
import 'package:flutter/services.dart';

import '../../controllers/player_controller.dart';
import '../../services/playback_notification_settings.dart';
import '../widgets/toast.dart';

class AudioInterruptionSettingsPage extends StatelessWidget {
  const AudioInterruptionSettingsPage({super.key, required this.player});

  final PlayerController player;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: colorScheme.brightness == Brightness.dark
            ? Brightness.light
            : Brightness.dark,
        statusBarBrightness: colorScheme.brightness == Brightness.dark
            ? Brightness.dark
            : Brightness.light,
      ),
      child: Scaffold(
        appBar: AppBar(title: const Text('后台播放与锁屏')),
        body: AnimatedBuilder(
          animation: player,
          builder: (context, _) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                // Info banner
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer.withValues(alpha: .35),
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 20,
                        color: colorScheme.primary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '当你在听歌时，其他 App（如短视频、游戏）可能会抢占音频焦点导致音乐暂停。'
                          '你可以在下方调整打断行为。',
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                                height: 1.5,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                // Settings card
                Material(
                  color: colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      SwitchListTile(
                        value: player.audioInterruptionEnabled,
                        onChanged: (value) =>
                            player.setAudioInterruptionEnabled(value),
                        secondary: Icon(
                          Icons.block_rounded,
                          color: colorScheme.primary,
                        ),
                        title: const Text('短暂提示音时暂停音乐'),
                        subtitle: const Text('关闭后短暂提示音只降低音量；其他应用独占音频时仍会暂停'),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                        ),
                      ),
                      Divider(
                        height: 1,
                        indent: 58,
                        color: colorScheme.outlineVariant.withValues(alpha: .4),
                      ),
                      SwitchListTile(
                        value: player.autoResumeAfterInterruption,
                        onChanged: player.setAutoResumeAfterInterruption,
                        secondary: Icon(
                          Icons.play_circle_outline_rounded,
                          color: colorScheme.primary,
                        ),
                        title: const Text('自动恢复播放'),
                        subtitle: const Text(
                          '临时打断结束或返回 KA Music 时续播；手动暂停、拔出耳机后不自动播放',
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (!kIsWeb &&
                    defaultTargetPlatform == TargetPlatform.android) ...[
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        SwitchListTile(
                          value: player.fiveButtonControls,
                          onChanged: player.setFiveButtonControls,
                          title: const Text('锁屏五键布局'),
                          subtitle: const Text('两侧增加后退和前进 10 秒。实际位置由系统决定。'),
                        ),
                        ExcludeSemantics(
                          child: Container(
                            margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(
                              color: colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(AppRadius.lg),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                if (player.fiveButtonControls)
                                  const Icon(Icons.replay_10_rounded, size: 22),
                                const Icon(Icons.skip_previous_rounded),
                                Icon(
                                  player.isPlaying
                                      ? Icons.pause_circle_filled_rounded
                                      : Icons.play_circle_fill_rounded,
                                  size: 34,
                                  color: colorScheme.primary,
                                ),
                                const Icon(Icons.skip_next_rounded),
                                if (player.fiveButtonControls)
                                  const Icon(
                                    Icons.forward_10_rounded,
                                    size: 22,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.lock_outline_rounded),
                      title: const Text('系统通知与锁屏权限'),
                      subtitle: const Text(
                        '在系统中允许 KA Music 通知及锁屏显示，可查看歌曲、暂停和切歌',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () async {
                        try {
                          await PlaybackNotificationSettings.open();
                        } catch (_) {
                          Toast.error('请在手机设置 → 应用 → KA Music → 通知中调整');
                        }
                      },
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                // Compatibility notice
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: colorScheme.tertiaryContainer.withValues(alpha: .3),
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.phonelink_setup_rounded,
                        size: 20,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '在视频应用里暂停视频，不一定会恢复音乐。返回 KA Music 后，'
                          '如果之前是被其他应用打断、没有手动暂停，会尝试续播一次。'
                          '仅亮屏解锁、下拉通知栏或通话中不会触发返回续播。'
                          '锁屏卡片的样式和可见性由手机系统管理。',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                                height: 1.5,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
