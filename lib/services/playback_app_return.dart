import 'package:flutter/services.dart';

/// Android verifies an intentional app switch, an unlocked foreground window,
/// and normal audio mode (no active call). No timer polls or steals audio focus.
class PlaybackAppReturn {
  static const _channel = MethodChannel('kgka_music_hl/playback_app_return');

  static Future<bool> consume() async {
    try {
      return await _channel.invokeMethod<bool>('consumeReturn') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
