// ignore_for_file: experimental_member_use

import 'package:audio_session/audio_session.dart';

/// 播放暂停的明确归因，用于判断设备重连、应用返回或启动时是否允许自动续播。
enum PlaybackPauseReason {
  /// 无暂停归因（正在播放或新起播）。
  none,

  /// 用户手动暂停（界面按钮、锁屏控制等），最高优先级，禁止任何自动续播。
  manual,

  /// 蓝牙或有线耳机断开触发的暂停，禁止断开后意外外放。
  deviceDisconnected,

  /// 系统音频打断（来电、导航、其他应用占用焦点等）。
  interruption,

  /// 正常播完或定时停止。
  completed,
}

/// 路由与续播策略守卫：集中管理暂停归因、外部媒体设备识别与续播准入条件。
class PlaybackRoutingGuard {
  PlaybackPauseReason pauseReason = PlaybackPauseReason.none;
  bool disconnectHold = false;
  bool inInterruption = false;

  /// 判断设备是否为可用于音乐自动续播的外部媒体输出设备。
  ///
  /// 明确排除 [AudioDeviceType.bluetoothSco]（纯蓝牙通话通道）以及内置扬声器/听筒，
  /// 避免车机仅连接通话通道时误触发媒体自动播放。
  // ignore: experimental_member_use
  static bool isMediaOutputDevice(AudioDevice device) {
    // ignore: experimental_member_use
    switch (device.type) {
      // ignore: experimental_member_use
      case AudioDeviceType.bluetoothA2dp:
      // ignore: experimental_member_use
      case AudioDeviceType.bluetoothLe:
      // ignore: experimental_member_use
      case AudioDeviceType.wiredHeadset:
      // ignore: experimental_member_use
      case AudioDeviceType.wiredHeadphones:
      // ignore: experimental_member_use
      case AudioDeviceType.carAudio:
      // ignore: experimental_member_use
      case AudioDeviceType.usbAudio:
        return true;
      default:
        return false;
    }
  }

  /// 用户主动起播或恢复播放时调用，清除所有暂停和断连挂起标记。
  void markUserPlayback() {
    pauseReason = PlaybackPauseReason.none;
    disconnectHold = false;
    inInterruption = false;
  }

  /// 用户显式暂停（含界面暂停、锁屏暂停），拥有最高优先级。
  void markManualPause() {
    pauseReason = PlaybackPauseReason.manual;
    disconnectHold = false;
    inInterruption = false;
  }

  /// 蓝牙或有线输出断开（becomingNoisy）。
  void markDeviceDisconnected() {
    // 若用户本来就是手动暂停，保留 manual 归因，避免重连后误以为是断连恢复而自动外放；
    // 但仍设置 disconnectHold 防止冷启动意外自动外放。
    if (pauseReason != PlaybackPauseReason.manual) {
      pauseReason = PlaybackPauseReason.deviceDisconnected;
    }
    disconnectHold = true;
    inInterruption = false;
  }

  /// 系统音频打断开始/结束。
  void markInterruption({required bool active}) {
    inInterruption = active;
    if (active &&
        pauseReason != PlaybackPauseReason.manual &&
        pauseReason != PlaybackPauseReason.deviceDisconnected) {
      pauseReason = PlaybackPauseReason.interruption;
    } else if (!active && pauseReason == PlaybackPauseReason.interruption) {
      pauseReason = PlaybackPauseReason.none;
    }
  }

  void markCompleted() {
    pauseReason = PlaybackPauseReason.completed;
    inInterruption = false;
  }

  /// 判断外部媒体设备连接时是否允许自动播放。
  bool canAutoPlayOnDeviceConnected({
    required bool autoPlaySettingEnabled,
    required bool hasCurrentSong,
    required bool isPlaying,
    required Set<AudioDevice> addedDevices,
  }) {
    if (!autoPlaySettingEnabled || !hasCurrentSong || isPlaying) return false;
    if (inInterruption) return false;
    if (pauseReason == PlaybackPauseReason.manual) return false;
    return addedDevices.any(isMediaOutputDevice);
  }

  /// 判断 App 启动恢复队列时是否允许自动外放。
  bool canAutoPlayOnStartup({required bool autoPlaySettingEnabled}) {
    if (!autoPlaySettingEnabled) return false;
    if (disconnectHold) return false;
    if (pauseReason == PlaybackPauseReason.manual ||
        pauseReason == PlaybackPauseReason.deviceDisconnected) {
      return false;
    }
    return true;
  }
}
