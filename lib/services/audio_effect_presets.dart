import 'dart:math' as math;

enum AudioPresetGroup { style, scene }

class AudioEffectPreset {
  const AudioEffectPreset({
    required this.name,
    required this.levels,
    required this.useCase,
    required this.effect,
    this.group = AudioPresetGroup.style,
    this.dynamics = 'none',
  });
  final String name;
  final List<int> levels;
  final String useCase;
  final String effect;
  final AudioPresetGroup group;
  final String dynamics;
}

const equalizerReferenceHz = [
  31,
  62,
  125,
  250,
  500,
  1000,
  2000,
  4000,
  8000,
  16000,
];

/// Gains are millibels. Fit on logarithmic frequency, never by slider index.
List<int> mapEqualizerGains(
  List<int> levels,
  List<int> sourceHz,
  List<int> targetHz, {
  double intensity = 1,
  int min = -1200,
  int max = 1200,
}) {
  if (levels.isEmpty || levels.length != sourceHz.length) {
    return List.filled(targetHz.length, 0);
  }
  final points = [
    for (var i = 0; i < sourceHz.length; i++)
      if (sourceHz[i] > 0) (sourceHz[i], levels[i]),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  if (points.isEmpty) return List.filled(targetHz.length, 0);
  return targetHz.map((hz) {
    double gain = points.last.$2.toDouble();
    if (hz <= points.first.$1) {
      gain = points.first.$2.toDouble();
    } else {
      for (var i = 1; i < points.length; i++) {
        if (hz <= points[i].$1) {
          final lo = points[i - 1];
          final hi = points[i];
          final fraction = math.log(hz / lo.$1) / math.log(hi.$1 / lo.$1);
          gain = lo.$2 + (hi.$2 - lo.$2) * fraction;
          break;
        }
      }
    }
    return (gain * intensity.clamp(0.0, 1.0)).round().clamp(min, max);
  }).toList();
}

const audioEffectPresets = <AudioEffectPreset>[
  AudioEffectPreset(
    name: '平直',
    levels: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    useCase: '原始音色参考',
    effect: '不改变各频段相对增益',
  ),
  AudioEffectPreset(
    name: '流行',
    levels: [0, 250, 450, 350, 100, -100, 50, 300, 450, 500],
    useCase: '流行音乐的明亮听感',
    effect: '突出低频和高频，声音更饱满明亮',
  ),
  AudioEffectPreset(
    name: '摇滚',
    levels: [500, 350, 150, -100, -250, -150, 150, 350, 550, 650],
    useCase: '希望鼓点、吉他更突出',
    effect: '增强低高频，中频略收；可能更刺激',
  ),
  AudioEffectPreset(
    name: '人声',
    levels: [-250, -150, 0, 250, 500, 550, 350, 100, -100, -200],
    useCase: '希望歌声更靠前',
    effect: '突出中频、收敛两端；伴奏厚度会改变',
  ),
  AudioEffectPreset(
    name: '低音',
    levels: [750, 650, 500, 250, 0, -100, -150, -200, -250, -300],
    useCase: '具备低频能力的耳机或音箱',
    effect: '加强低频、减弱高频；不适合轰鸣明显的设备',
  ),
  AudioEffectPreset(
    name: '古典',
    levels: [350, 250, 100, 0, 150, 250, 300, 350, 250, 100],
    useCase: '希望器乐略显饱满、明亮',
    effect: '温和调整频段，不主动压缩音乐动态',
  ),
  AudioEffectPreset(
    name: '电子',
    levels: [650, 450, 120, -120, -180, 100, 350, 550, 650, 700],
    useCase: '电子音乐的低高频对比',
    effect: '强调两端，可能牺牲中频自然度',
  ),
  // Curve references: Huawei OHAudioSuite audio-suite-effects, dB * 100.
  AudioEffectPreset(
    name: '爵士',
    levels: [200, 0, 200, 300, 600, 500, -100, 300, 400, 400],
    useCase: '偏好厚实的中频音色',
    effect: '增强中频主体；部分录音可能显闷，可降低强度',
  ),
  AudioEffectPreset(
    name: 'R&B',
    levels: [100, 400, 500, 300, -200, -200, 200, 300, 500, 500],
    useCase: '希望低频更厚、高频更亮',
    effect: '低高频增强、中频略收；人声位置会后退',
  ),
  AudioEffectPreset(
    name: '抒情',
    levels: [300, 500, 200, -400, 100, 200, -300, 100, 400, 500],
    useCase: '抒情歌曲的另一种音色选择',
    effect: '增厚低频、提亮高频，收敛部分中频；按录音调强度',
  ),
  AudioEffectPreset(
    name: '低频收敛',
    levels: [-200, -350, -300, -150, 0, 0, 0, 0, 0, 0],
    group: AudioPresetGroup.scene,
    useCase: '低音过重、声音轰闷',
    effect: '减弱低频遮盖，鼓点厚度会减少',
  ),
  AudioEffectPreset(
    name: '高频柔和',
    levels: [0, 0, 0, 0, 0, -50, -150, -250, -300, -150],
    group: AudioPresetGroup.scene,
    useCase: '高音或镲片偏刺耳',
    effect: '温和降低中高频；明亮感会减少，不等同去齿音',
  ),
  AudioEffectPreset(
    name: '小音量补偿',
    levels: [250, 200, 150, 50, 0, 0, 25, 80, 120, 100],
    group: AudioPresetGroup.scene,
    useCase: '安静环境、小音量听歌偏薄',
    effect: '轻补低高频；开大音量时建议减弱或关闭',
  ),
  AudioEffectPreset(
    name: '外放清晰',
    levels: [-600, -400, -200, 0, 100, 150, 200, 100, 0, -100],
    group: AudioPresetGroup.scene,
    useCase: '手机外放的人声清晰度',
    effect: '减少超低频、温和突出人声；不能补齐扬声器物理低频',
  ),
  AudioEffectPreset(
    name: '夜间轻听',
    levels: [-100, -100, -50, 0, 0, 0, 0, -50, -100, -100],
    group: AudioPresetGroup.scene,
    dynamics: 'night',
    useCase: '安静段太轻、高潮突然太响',
    effect: '压缩强弱差距并限幅；音乐起伏会减少，需要设备支持',
  ),
  AudioEffectPreset(
    name: '车内清晰（通用）',
    levels: [-100, -100, -200, -150, 0, 100, 150, 100, 0, -100],
    group: AudioPresetGroup.scene,
    dynamics: 'car',
    useCase: '车内希望歌声更清楚',
    effect: '调整人声并轻度压缩；不消除路噪，不代表车型专属校准',
  ),
];
