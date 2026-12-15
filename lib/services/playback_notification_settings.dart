import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

class PlaybackNotificationSettings {
  static const _channel = MethodChannel('kgka_music_hl/playback_notification');

  /// Explicit user action only. Media sessions are exempt on standard Android,
  /// but the app/channel and lock-screen preferences remain system-controlled.
  static Future<void> open() async {
    if (!await Permission.notification.isGranted) {
      await Permission.notification.request();
    }
    await _channel.invokeMethod<void>('openSettings');
  }
}
