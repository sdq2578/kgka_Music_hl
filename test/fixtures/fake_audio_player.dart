import 'dart:async';
import 'package:just_audio/just_audio.dart';

class FakeAudioPlayer implements AudioPlayer {
  final events = StreamController<PlayerEvent>.broadcast(sync: true);
  final speeds = StreamController<double>.broadcast(sync: true);
  @override
  bool playing = false;
  @override
  ProcessingState processingState = ProcessingState.idle;
  @override
  Duration? duration = const Duration(seconds: 60);
  @override
  Duration position = Duration.zero;
  @override
  double volume = 1;
  @override
  double speed = 1;
  int loads = 0;
  int plays = 0;
  bool failLoad = false;

  @override
  Stream<PlayerEvent> get playerEventStream => events.stream;
  @override
  Stream<double> get speedStream => speeds.stream;
  @override
  Stream<PlaybackEvent> get playbackEventStream =>
      events.stream.map((e) => e.playbackEvent);

  void emit({bool? reportedPlaying}) => events.add(
    PlayerEvent(
      playing: reportedPlaying ?? playing,
      playbackEvent: PlaybackEvent(
        processingState: processingState,
        updatePosition: position,
        duration: duration,
      ),
    ),
  );

  @override
  Future<Duration?> setAudioSource(
    AudioSource source, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    loads++;
    if (failLoad) throw PlayerException(0, 'Unable to read file', 0);
    processingState = ProcessingState.ready;
    emit();
    return duration;
  }

  @override
  Future<void> pause() async {
    playing = false;
    emit();
  }

  @override
  Future<void> stop() async {
    playing = false;
    processingState = ProcessingState.idle;
    emit();
  }

  @override
  Future<void> play() async {
    playing = true;
    plays++;
    emit();
  }

  @override
  Future<void> seek(Duration? value, {int? index}) async {
    position = value ?? Duration.zero;
    emit();
  }

  @override
  Future<void> setVolume(double value) async {
    volume = value;
  }

  @override
  Future<void> dispose() async {
    await events.close();
    await speeds.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
