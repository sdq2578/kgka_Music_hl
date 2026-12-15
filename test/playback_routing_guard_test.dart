// ignore_for_file: experimental_member_use

import 'package:audio_session/audio_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kgka_music_hl/services/playback_routing_guard.dart';

AudioDevice _device(AudioDeviceType type, {String id = '1', String name = 'dev'}) {
  return AudioDevice(
    id: id,
    name: name,
    isInput: false,
    isOutput: true,
    type: type,
  );
}

void main() {
  group('PlaybackRoutingGuard', () {
    test('excludes bluetoothSco and built-in speaker from media auto-play', () {
      expect(
        PlaybackRoutingGuard.isMediaOutputDevice(
          _device(AudioDeviceType.bluetoothSco),
        ),
        isFalse,
      );
      expect(
        PlaybackRoutingGuard.isMediaOutputDevice(
          _device(AudioDeviceType.builtInSpeaker),
        ),
        isFalse,
      );
      expect(
        PlaybackRoutingGuard.isMediaOutputDevice(
          _device(AudioDeviceType.bluetoothA2dp),
        ),
        isTrue,
      );
      expect(
        PlaybackRoutingGuard.isMediaOutputDevice(
          _device(AudioDeviceType.carAudio),
        ),
        isTrue,
      );
    });

    test('manual pause has highest priority and blocks reconnect auto-play', () {
      final guard = PlaybackRoutingGuard();
      guard.markUserPlayback();
      guard.markManualPause();

      expect(guard.pauseReason, PlaybackPauseReason.manual);
      expect(
        guard.canAutoPlayOnDeviceConnected(
          autoPlaySettingEnabled: true,
          hasCurrentSong: true,
          isPlaying: false,
          addedDevices: {_device(AudioDeviceType.bluetoothA2dp)},
        ),
        isFalse,
      );
      expect(
        guard.canAutoPlayOnStartup(autoPlaySettingEnabled: true),
        isFalse,
      );
    });

    test('disconnect sets hold to prevent unsolicited startup playback', () {
      final guard = PlaybackRoutingGuard();
      guard.markUserPlayback();
      guard.markDeviceDisconnected();

      expect(guard.pauseReason, PlaybackPauseReason.deviceDisconnected);
      expect(guard.disconnectHold, isTrue);
      expect(
        guard.canAutoPlayOnStartup(autoPlaySettingEnabled: true),
        isFalse,
      );

      // Reconnecting media device when setting is on is allowed only if not manually paused
      expect(
        guard.canAutoPlayOnDeviceConnected(
          autoPlaySettingEnabled: true,
          hasCurrentSong: true,
          isPlaying: false,
          addedDevices: {_device(AudioDeviceType.carAudio)},
        ),
        isTrue,
      );

      // Reconnecting SCO call channel alone never auto-plays
      expect(
        guard.canAutoPlayOnDeviceConnected(
          autoPlaySettingEnabled: true,
          hasCurrentSong: true,
          isPlaying: false,
          addedDevices: {_device(AudioDeviceType.bluetoothSco)},
        ),
        isFalse,
      );
    });

    test('active call/interruption blocks auto-play on device reconnect', () {
      final guard = PlaybackRoutingGuard();
      guard.markUserPlayback();
      guard.markInterruption(active: true);

      expect(
        guard.canAutoPlayOnDeviceConnected(
          autoPlaySettingEnabled: true,
          hasCurrentSong: true,
          isPlaying: false,
          addedDevices: {_device(AudioDeviceType.bluetoothA2dp)},
        ),
        isFalse,
      );

      // If bluetooth disconnects during call, ending call does not clear deviceDisconnected
      guard.markDeviceDisconnected();
      guard.markInterruption(active: false);
      expect(guard.pauseReason, PlaybackPauseReason.deviceDisconnected);
      expect(guard.disconnectHold, isTrue);
    });
  });
}
