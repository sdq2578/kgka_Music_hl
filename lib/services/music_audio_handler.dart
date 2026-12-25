import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';

import '../models/music_models.dart';
import 'local_audio_support.dart';

class MusicAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  static const serviceConfig = AudioServiceConfig(
    androidNotificationChannelId: 'kgka_music_hl.playback',
    androidNotificationChannelName: 'KA Music 播放控制',
    androidNotificationIcon: 'drawable/ic_stat_music',
    androidStopForegroundOnPause: false,
  );

  MusicAudioHandler({AudioPlayer? player})
    : audioPlayer = player ?? AudioPlayer(handleInterruptions: false) {
    // just_audio 0.10 emits playing and playback events together here. Reading
    // its separately derived `playing` getter from playbackEventStream can
    // publish the previous state and leave Android's media session inactive.
    _playerSub = audioPlayer.playerEventStream.listen((event) {
      _lastEvent = event;
      playbackState.add(_playbackStateForEvent(event));
      if (_sourceReady) _updateDuration(event.playbackEvent.duration);
    });
    _speedSub = audioPlayer.speedStream.listen((_) {
      final event = _lastEvent;
      if (event != null) playbackState.add(_playbackStateForEvent(event));
    });
  }

  final AudioPlayer audioPlayer;
  bool _fiveButtonControls = false;
  bool get fiveButtonControls => _fiveButtonControls;

  void setFiveButtonControls(bool enabled) {
    if (enabled == _fiveButtonControls) return;
    _fiveButtonControls = enabled;
    final state = playbackState.value;
    if (state.processingState == AudioProcessingState.idle) return;
    playbackState.add(
      state.copyWith(
        controls: _controls(state.playing),
        androidCompactActionIndices: _compactIndices,
        updatePosition: audioPlayer.position,
      ),
    );
  }

  bool _sourceReady = false;
  bool get sourceReady => _sourceReady;
  late final StreamSubscription<PlayerEvent> _playerSub;
  late final StreamSubscription<double> _speedSub;
  PlayerEvent? _lastEvent;
  bool _resumeAfterInterruption = false;
  bool _resumeOnAppReturn = false;
  bool _appForeground = true;
  int _foregroundGeneration = 0;
  double? _volumeBeforeDuck;
  double? _volumeBeforeTrackSwitch;
  int _transportGeneration = 0;
  int _loadGeneration = 0;

  void cancelInterruptionResume() {
    _resumeAfterInterruption = false;
    _resumeOnAppReturn = false;
    _transportGeneration++;
  }

  void setAppForeground(bool foreground) {
    if (_appForeground == foreground) return;
    _appForeground = foreground;
    _foregroundGeneration++;
  }

  /// A permanent loss never resumes on focus gain. An intentional return from
  /// another app may resume the interrupted track once, after native checks.
  /// Consume the native return marker even without pending playback, so a later
  /// unlock/dialog cannot reuse it. Manual transport always invalidates this.
  Future<void> resumeOnAppReturn({
    required bool autoResume,
    required Future<bool> Function() canResume,
    void Function()? onResumed,
  }) async {
    final generation = _transportGeneration;
    final foregroundGeneration = _foregroundGeneration;
    var allowed = false;
    try {
      allowed = await canResume();
    } catch (_) {
      // Missing platform support must never turn into unsolicited playback.
    }
    if (generation != _transportGeneration ||
        foregroundGeneration != _foregroundGeneration ||
        !_appForeground) {
      return;
    }
    final resume = allowed && autoResume && _resumeOnAppReturn;
    _resumeOnAppReturn = false;
    if (resume &&
        _sourceReady &&
        !audioPlayer.playing &&
        audioPlayer.processingState != ProcessingState.completed) {
      await _play(
        restoreDuck: true,
        onStarted: onResumed,
        stillAllowed: () =>
            _appForeground && _foregroundGeneration == foregroundGeneration,
      );
    }
  }

  /// Focus gain resumes transient interruptions only. Separately remember
  /// interrupted playback for a verified return to the app, even after LOSS.
  Future<void> handleInterruption(
    AudioInterruptionEvent event, {
    required bool autoResume,
  }) async {
    if (event.begin) {
      if (event.type != AudioInterruptionType.duck) {
        _transportGeneration++;
        if (!autoResume) cancelInterruptionResume();
        _resumeOnAppReturn =
            autoResume &&
            (_resumeOnAppReturn ||
                _resumeAfterInterruption ||
                (_sourceReady && audioPlayer.playing));
      }
      switch (event.type) {
        case AudioInterruptionType.duck:
          if (_volumeBeforeDuck == null) {
            final baseVolume = _volumeBeforeTrackSwitch ?? audioPlayer.volume;
            _volumeBeforeDuck = baseVolume;
            if (_volumeBeforeTrackSwitch == null) {
              await audioPlayer.setVolume(baseVolume * .25);
            }
          }
        case AudioInterruptionType.pause:
          _resumeAfterInterruption =
              autoResume &&
              (_resumeAfterInterruption ||
                  (_sourceReady && audioPlayer.playing));
          await audioPlayer.pause();
        case AudioInterruptionType.unknown:
          _resumeAfterInterruption = false;
          await audioPlayer.pause();
      }
      return;
    }
    final resume =
        event.type == AudioInterruptionType.pause &&
        autoResume &&
        _resumeAfterInterruption &&
        _sourceReady;
    // A duck-end event must not consume an outstanding pause interruption.
    if (event.type != AudioInterruptionType.duck && !resume) {
      _resumeAfterInterruption = false;
    }
    final generation = _transportGeneration;
    await _restoreDuckVolume();
    if (resume && generation == _transportGeneration) await _play();
  }

  Future<void> _restoreDuckVolume() async {
    final volume = _volumeBeforeDuck;
    _volumeBeforeDuck = null;
    // 音源还没准备好时保持静音，交由切歌完成时恢复原始音量。
    if (volume != null && _volumeBeforeTrackSwitch == null) {
      await audioPlayer.setVolume(volume);
    }
  }

  void _updateDuration(Duration? duration) {
    final item = mediaItem.value;
    if (item != null &&
        duration != null &&
        duration > Duration.zero &&
        item.duration != duration) {
      mediaItem.add(item.copyWith(duration: duration));
    }
  }

  Future<void> Function()? _onNext;
  Future<void> Function()? _onPrevious;
  Future<void> Function()? _onManualPlay;
  void Function()? _onManualPause;
  int _queueIndex = 0;
  Song? _currentSong;

  void attachTransportControls({
    required Future<void> Function() onNext,
    required Future<void> Function() onPrevious,
    Future<void> Function()? onManualPlay,
    void Function()? onManualPause,
  }) {
    _onNext = onNext;
    _onPrevious = onPrevious;
    _onManualPlay = onManualPlay;
    _onManualPause = onManualPause;
  }

  void detachTransportControls() {
    _onNext = null;
    _onPrevious = null;
    _onManualPlay = null;
    _onManualPause = null;
  }

  Future<void> _restoreTrackSwitchVolume() async {
    final targetVolume = _volumeBeforeTrackSwitch;
    _volumeBeforeTrackSwitch = null;
    if (targetVolume == null) return;
    if (_volumeBeforeDuck != null) {
      // 切歌期间若发生了导航降音，保留降音状态并把目标音量写入 _volumeBeforeDuck
      _volumeBeforeDuck = targetVolume;
      await audioPlayer.setVolume(targetVolume * .25);
    } else {
      await audioPlayer.setVolume(targetVolume);
    }
  }

  Future<void> loadSong({
    required Song song,
    required String url,
    required List<Song> queueSongs,
    required int queueIndex,
  }) async {
    final loadGeneration = ++_loadGeneration;
    cancelInterruptionResume();
    if (loadGeneration != _loadGeneration) return;

    _currentSong = song;
    _queueIndex = queueIndex < 0 ? 0 : queueIndex;
    final currentItem = _mediaItemFor(song);
    final items = queueSongs.map(_mediaItemFor).toList(growable: false);

    if (items.isNotEmpty) {
      queue.add(items);
    }
    mediaItem.add(currentItem);
    _sourceReady = false;

    final isNetwork = url.startsWith('http://') || url.startsWith('https://');
    if (!isNetwork) {
      final issue = unsupportedLocalAudio(url);
      if (issue != null) {
        await audioPlayer.pause();
        await audioPlayer.stop();
        await _restoreTrackSwitchVolume();
        throw issue;
      }
    }

    // 记录切歌前的实际音量并在加载新音源期间临时静音，避免切歌前先 pause() 导致熄屏丢焦点
    _volumeBeforeTrackSwitch ??= _volumeBeforeDuck ?? audioPlayer.volume;
    if (audioPlayer.volume != 0) {
      await audioPlayer.setVolume(0);
    }
    if (loadGeneration != _loadGeneration) return;

    try {
      if (isNetwork) {
        await audioPlayer.setUrl(url);
      } else {
        await audioPlayer.setAudioSource(AudioSource.file(url));
      }
      if (loadGeneration != _loadGeneration) return;
      _sourceReady = true;
      _updateDuration(audioPlayer.duration);
      await _restoreTrackSwitchVolume();
    } catch (_) {
      if (loadGeneration != _loadGeneration) return;
      await _restoreTrackSwitchVolume();
      await audioPlayer.stop();
      rethrow;
    }
  }

  @override
  Future<void> updateQueue(List<MediaItem> queue) async {
    this.queue.add(queue);
  }

  Future<void> setSongQueue({
    required List<Song> queueSongs,
    required int queueIndex,
    Song? currentSong,
  }) async {
    if (currentSong != null) _currentSong = currentSong;
    _queueIndex = queueIndex < 0 ? 0 : queueIndex;
    queue.add(queueSongs.map(_mediaItemFor).toList(growable: false));
    if (currentSong != null) {
      mediaItem.add(_mediaItemFor(currentSong));
    }
  }

  /// 更新当前播放歌曲的 MediaSession Metadata，写入歌词字段。
  ///
  /// 大多数车机系统不会直接读 AVRCP 里的歌词，但通过 media_item extras
  /// 写入 `lyric / currentLyric` 字段后，SuperLyric 模块或第三方车载 App 可从
  /// MediaSession 元数据里取出歌词并展示。
  ///
  /// 当 [lyricText] 为 `null` 时表示清空歌词（暂停/切歌前）。
  void updateLyricMetadata({
    String? lyricText,
    String? translationText,
    String? romanizationText,
  }) {
    final song = _currentSong;
    if (song == null) return;
    final Map<String, dynamic> extras = {
      'hash': song.hash,
      'songId': song.id,
      // 蓝牙标题可被逐行歌词替换。通知中心重新绑定时仍能读到曲名。
      'kaTrackTitle': song.title,
      'lyric': ?lyricText,
      'currentLyric': ?lyricText,
      'translationLyric': ?translationText,
      'romanLyric': ?romanizationText,
    };
    final updated = (mediaItem.value ?? _mediaItemFor(song)).copyWith(
      extras: extras,
    );
    mediaItem.add(updated);
  }

  @override
  Future<void> play() => _onManualPlay?.call() ?? _play();

  /// 已经由控制器校验过的起播请求，不再转发为锁屏手动播放。
  Future<void> playPrepared({
    bool Function()? stillAllowed,
    void Function()? onStarted,
  }) => _play(stillAllowed: stillAllowed, onStarted: onStarted);

  Future<void> _play({
    bool Function()? stillAllowed,
    void Function()? onStarted,
    bool restoreDuck = false,
  }) async {
    if (!_sourceReady || stillAllowed?.call() == false) return;
    cancelInterruptionResume();
    final generation = _transportGeneration;
    await _restoreTrackSwitchVolume();
    if (restoreDuck) {
      await _restoreDuckVolume();
    }
    if (!_sourceReady ||
        generation != _transportGeneration ||
        stillAllowed?.call() == false) {
      return;
    }
    if (audioPlayer.processingState == ProcessingState.completed) {
      await audioPlayer.seek(Duration.zero);
    }
    if (generation != _transportGeneration || stillAllowed?.call() == false) {
      return;
    }
    unawaited(
      audioPlayer.play().catchError((Object error) {
        playbackState.add(
          playbackState.value.copyWith(
            playing: false,
            processingState: AudioProcessingState.error,
            errorMessage: error.toString(),
          ),
        );
      }),
    );
    // just_audio 的 play() Future 持续到暂停或播完，playing 则在起播请求时更新。
    if (generation == _transportGeneration && audioPlayer.playing) {
      onStarted?.call();
    }
  }

  @override
  Future<void> pause({bool manual = true}) async {
    if (manual) {
      _onManualPause?.call();
    }
    cancelInterruptionResume();
    await audioPlayer.pause();
    await _restoreTrackSwitchVolume();
    await _restoreDuckVolume();
  }

  @override
  Future<void> seek(Duration position) async {
    await audioPlayer.seek(position);
  }

  @override
  Future<void> rewind() => _seekSeconds(-10);

  @override
  Future<void> fastForward() => _seekSeconds(10);

  Future<void> _seekSeconds(int seconds) async {
    if (!_sourceReady) return;
    final duration = audioPlayer.duration ?? mediaItem.value?.duration;
    if (duration == null || duration <= Duration.zero) return;
    final target = audioPlayer.position + Duration(seconds: seconds);
    final ms = target.inMilliseconds.clamp(0, duration.inMilliseconds);
    await seek(Duration(milliseconds: ms));
  }

  @override
  Future<void> skipToNext() async {
    cancelInterruptionResume();
    await _onNext?.call();
  }

  @override
  Future<void> skipToPrevious() async {
    cancelInterruptionResume();
    await _onPrevious?.call();
  }

  @override
  Future<void> stop() async {
    cancelInterruptionResume();
    await audioPlayer.stop();
    await _restoreTrackSwitchVolume();
    await _restoreDuckVolume();
  }

  /// 地址解析失败可能发生在 loadSong 前，旧音源此时仍可被系统播放键唤起。
  Future<void> invalidateSource() {
    _loadGeneration++;
    _sourceReady = false;
    return stop();
  }

  Future<void> close() async {
    cancelInterruptionResume();
    await _playerSub.cancel();
    await _speedSub.cancel();
    await audioPlayer.dispose();
  }

  MediaItem _mediaItemFor(Song song) {
    return MediaItem(
      id: song.hash.isEmpty ? song.id : song.hash,
      album: song.albumName,
      title: song.title,
      artist: song.artist,
      duration: song.duration,
      artUri: song.coverUrl == null ? null : Uri.tryParse(song.coverUrl!),
      extras: {
        'hash': song.hash,
        'songId': song.id,
        'kaTrackTitle': song.title,
      },
    );
  }

  List<int> get _compactIndices =>
      _fiveButtonControls ? const [1, 2, 3] : const [0, 1, 2];

  List<MediaControl> _controls(bool playing) => [
    if (_fiveButtonControls)
      const MediaControl(
        androidIcon: 'drawable/ic_replay_10',
        label: '后退 10 秒',
        action: MediaAction.rewind,
      ),
    MediaControl.skipToPrevious.copyWith(label: '上一首'),
    // Standard PLAY_PAUSE (85) also works on OEM lock screens which
    // discard audio_service's bypass MUTE/RECORD key codes for play/pause.
    MediaControl(
      androidIcon: _fiveButtonControls
          ? (playing
                ? 'drawable/ic_media_pause_circle'
                : 'drawable/ic_media_play_circle')
          : (playing
                ? MediaControl.pause.androidIcon
                : MediaControl.play.androidIcon),
      label: playing ? '暂停' : '播放',
      action: MediaAction.playPause,
    ),
    MediaControl.skipToNext.copyWith(label: '下一首'),
    if (_fiveButtonControls)
      const MediaControl(
        androidIcon: 'drawable/ic_forward_10',
        label: '前进 10 秒',
        action: MediaAction.fastForward,
      ),
  ];

  PlaybackState _playbackStateForEvent(PlayerEvent event) {
    final playback = event.playbackEvent;
    return PlaybackState(
      controls: _controls(event.playing),
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekBackward,
        MediaAction.seekForward,
        MediaAction.skipToPrevious,
        MediaAction.skipToNext,
      },
      androidCompactActionIndices: _compactIndices,
      processingState: const {
        ProcessingState.idle: AudioProcessingState.idle,
        ProcessingState.loading: AudioProcessingState.loading,
        ProcessingState.buffering: AudioProcessingState.buffering,
        ProcessingState.ready: AudioProcessingState.ready,
        ProcessingState.completed: AudioProcessingState.completed,
      }[playback.processingState]!,
      playing: event.playing,
      updatePosition: playback.updatePosition,
      bufferedPosition: playback.bufferedPosition,
      updateTime: playback.updateTime,
      speed: audioPlayer.speed,
      queueIndex: _queueIndex,
    );
  }
}
