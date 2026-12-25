import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_lyric/render/lyric_painter.dart';
import 'package:kgka_music_hl/controllers/auth_controller.dart';
import 'package:kgka_music_hl/controllers/player_controller.dart';
import 'package:kgka_music_hl/controllers/theme_controller.dart';
import 'package:kgka_music_hl/core/api_client.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/music_api.dart';
import 'package:kgka_music_hl/ui/app_theme.dart';
import 'package:kgka_music_hl/ui/pages/player_page.dart';
import 'package:kgka_music_hl/ui/widgets/lyric_playback_bar.dart';
import 'package:kgka_music_hl/ui/widgets/playback_error_banner.dart';

class PreviewPlayer extends ChangeNotifier implements PlayerController {
  final client = ApiClient();
  @override
  late final api = MusicApi(client);
  @override
  final Song currentSong = const Song(
    id: 'preview',
    hash: 'preview',
    title: '微风经过的地方',
    artist: '界面测试',
    source: SongSource.local,
  );
  @override
  final lyrics = List.generate(
    20,
    (i) => LyricLine(
      time: Duration(seconds: i * 5),
      text: const [
        '清晨的风吹过窗边',
        '阳光落在安静的街',
        '把昨日的心事放远',
        '跟着旋律向前一点',
        '路旁的树轻轻摇曳',
        '云朵写下新的诗篇',
        '每个平凡的小小瞬间',
        '都有值得记住的画面',
      ][i % 8],
    ),
  );
  @override
  bool isPlaying = false;
  @override
  String? errorMessage;
  @override
  bool get keepScreenOnEnabled => false;
  @override
  bool get isPreparing => false;
  @override
  bool get isScrubbing => false;
  @override
  bool get isBuffering => false;
  @override
  bool get lyricBlurEnabled => false;
  @override
  final positionNotifier = ValueNotifier(const Duration(seconds: 30));
  @override
  Duration get smoothPosition => positionNotifier.value;

  @override
  int get lyricOffsetMs => 0;

  @override
  Duration get lyricPosition => smoothPosition;

  @override
  Future<void> seekToLyricTime(Duration lyricTime) => seek(lyricTime);
  @override
  Duration get duration => const Duration(seconds: 100);
  @override
  SongClimax? get climax => null;
  @override
  PlaybackMode get playbackMode => PlaybackMode.playlistLoop;
  @override
  String get playbackModeLabel => '列表循环';
  @override
  Future<void> seek(Duration value) async {
    positionNotifier.value = value;
    notifyListeners();
  }

  @override
  Future<void> togglePlay() async {
    isPlaying = !isPlaying;
    notifyListeners();
  }

  @override
  Future<void> previous() async {}
  @override
  Future<void> next() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  @override
  void dispose() {
    positionNotifier.dispose();
    client.close();
    super.dispose();
  }
}

class PreviewAuth extends ChangeNotifier implements AuthController {
  @override
  bool isLiked(Song song) => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'actual lyric page seeks while paused and exposes playback controls',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(393, 852));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final theme = ThemeController();
      final player = PreviewPlayer();
      final auth = PreviewAuth();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: PlayerPage(player: player, auth: auth, onClose: () {}),
        ),
      );
      await tester.pump();
      await tester.drag(find.byType(PageView), const Offset(-360, 0));
      await tester.pumpAndSettle();
      final paint = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is LyricPainter,
      );
      var painter = tester.widget<CustomPaint>(paint).painter! as LyricPainter;
      expect(painter.playIndex, 6);
      // An external seek (e.g. system controls) must also update paused lyrics.
      await player.seek(const Duration(seconds: 40));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump();
      painter = tester.widget<CustomPaint>(paint).painter! as LyricPainter;
      expect(painter.playIndex, 8);
      expect(painter.style.textStyle.fontSize, 20);
      expect(painter.style.activeStyle.fontSize, 22);
      final bar = find.byType(LyricPlaybackBar);
      await tester.tap(
        find.descendant(of: bar, matching: find.byTooltip('播放')),
      );
      await tester.pump();
      expect(player.isPlaying, isTrue);
      expect(
        find.descendant(of: bar, matching: find.byTooltip('暂停')),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(of: bar, matching: find.byTooltip('暂停')),
      );
      await tester.pump();
      expect(player.isPlaying, isFalse);
      // A failed load may arrive after the song/page is already displayed.
      player.errorMessage = '.mgg2 是 QQ 音乐的加密格式，KA Music 暂不支持。';
      player.notifyListeners();
      await tester.pump();
      expect(find.textContaining('无法播放：.mgg2'), findsOneWidget);
      await tester.tap(find.byType(PlaybackErrorBanner));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.textContaining('暂不支持', findRichText: true), findsWidgets);
      await tester.tap(find.text('知道了'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(PageView), const Offset(360, 0));
      // The artwork background intentionally animates continuously.
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.textContaining('无法播放：.mgg2'), findsOneWidget);
      player.errorMessage = null;
      player.notifyListeners();
      await tester.pump();
      expect(find.textContaining('无法播放：.mgg2'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      player.dispose();
      auth.dispose();
      theme.dispose();
    },
  );
}
