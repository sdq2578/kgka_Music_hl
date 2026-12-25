import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_lyric/flutter_lyric.dart';
import 'package:flutter_lyric/render/lyric_painter.dart';
import 'package:kgka_music_hl/controllers/player_controller.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/controllers/theme_controller.dart';
import 'package:kgka_music_hl/ui/app_theme.dart';
import 'package:kgka_music_hl/ui/widgets/app_background.dart';
import 'package:kgka_music_hl/ui/widgets/blurred_lyric_view.dart';
import 'package:kgka_music_hl/ui/widgets/liquid_glass_ui.dart';
import 'package:kgka_music_hl/ui/widgets/lyric_playback_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Player extends ChangeNotifier implements PlayerController {
  @override
  Song? get currentSong => null;

  @override
  int get lyricOffsetMs => 0;

  @override
  Duration get lyricPosition => smoothPosition;

  @override
  Future<void> seekToLyricTime(Duration lyricTime) => seek(lyricTime);
  @override
  bool isPlaying = true;
  int toggles = 0;
  int skips = 0;

  @override
  Future<void> togglePlay() async {
    isPlaying = !isPlaying;
    toggles++;
    notifyListeners();
  }

  @override
  Future<void> next() async {
    skips++;
  }

  @override
  Future<void> previous() async {
    skips--;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Finder lyricPaint() => find.byWidgetPredicate(
  (widget) => widget is CustomPaint && widget.painter is LyricPainter,
);

Offset lineCenter(WidgetTester tester, int index) {
  final paint =
      tester.widget<CustomPaint>(lyricPaint()).painter! as LyricPainter;
  var y = -paint.scrollY;
  for (var i = 0; i < index; i++) {
    y +=
        paint.layout.getLineHeight(i == paint.playIndex, i) +
        paint.style.lineGap;
  }
  y += paint.layout.getLineHeight(index == paint.playIndex, index) / 2;
  return tester.getTopLeft(lyricPaint()) + Offset(30, y);
}

Future<LyricController> mountLyrics(
  WidgetTester tester,
  List<Duration> seeks,
) async {
  final controller = LyricController();
  controller.loadLyric(
    List.generate(
      20,
      (i) => '[00:${(i * 2).toString().padLeft(2, '0')}.00]测试歌词第$i句',
    ).join('\n'),
  );
  controller.setOnTapLineCallback(seeks.add);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 360,
            height: 550,
            child: BlurredLyricView(
              controller: controller,
              maxBlurSigma: 0,
              style: LyricStyles.default1.copyWith(
                textStyle: const TextStyle(fontSize: 20, color: Colors.white54),
                activeStyle: const TextStyle(fontSize: 22, color: Colors.white),
                lineGap: 20,
                anchorPosition: 0.43,
                activeAnchorPosition: 0.43,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                enableSwitchAnimation: false,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return controller;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'replacing a background persists a new file and enables it after restart',
    () async {
      SharedPreferences.setMockInitialValues({});
      final temp = await Directory.systemTemp.createTemp('ka_background_test_');
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => temp.path);
      final theme = ThemeController();
      final reloaded = ThemeController();
      try {
        final input = File('${temp.path}/selected.png');
        await input.writeAsBytes([1, 2, 3]);
        expect(await theme.importBackgroundImage(input.path), isTrue);
        final first = theme.backgroundImagePath!;
        await input.writeAsBytes([4, 5, 6]);
        expect(await theme.importBackgroundImage(input.path), isTrue);
        expect(theme.backgroundImagePath, isNot(first));
        expect(await File(theme.backgroundImagePath!).readAsBytes(), [4, 5, 6]);
        await reloaded.load();
        expect(reloaded.hasBackgroundImage, isTrue);
        expect(reloaded.backgroundImagePath, theme.backgroundImagePath);
        await theme.clearBackgroundImage();
        await reloaded.load();
        expect(reloaded.hasBackgroundImage, isFalse);
        expect(reloaded.backgroundImagePath, isNull);
      } finally {
        theme.dispose();
        reloaded.dispose();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        // Only the freshly-created test directory is removed.
        await temp.delete(recursive: true);
      }
    },
  );

  testWidgets('one tap seeks on pointer-up, even without a playback ticker', (
    tester,
  ) async {
    final seeks = <Duration>[];
    final controller = await mountLyrics(tester, seeks);
    await tester.tapAt(lineCenter(tester, 8));
    expect(seeks, [const Duration(seconds: 16)]);
    expect(controller.activeIndexNotifiter.value, 8);
    expect(controller.isSelectingNotifier.value, isFalse);
    await tester.pump(const Duration(milliseconds: 16));
    final painter =
        tester.widget<CustomPaint>(lyricPaint()).painter! as LyricPainter;
    expect(painter.playIndex, 8);
    // Target is centered immediately, rather than waiting for a scroll animation.
    expect(
      lineCenter(tester, 8).dy,
      closeTo(
        tester.getTopLeft(lyricPaint()).dy +
            painter.layout.activeAnchorPosition,
        25,
      ),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    controller.dispose();
  });

  testWidgets(
    'scrolling does not seek; a tap after scrolling resumes following immediately',
    (tester) async {
      final seeks = <Duration>[];
      final controller = await mountLyrics(tester, seeks);
      await tester.drag(find.byType(BlurredLyricView), const Offset(0, -100));
      await tester.pump(const Duration(milliseconds: 30));
      expect(seeks, isEmpty);
      expect(controller.isSelectingNotifier.value, isTrue);
      final target = controller.selectedIndexNotifier.value;
      await tester.tapAt(lineCenter(tester, target));
      expect(seeks, [Duration(seconds: target * 2)]);
      expect(controller.isSelectingNotifier.value, isFalse);
      expect(controller.activeIndexNotifiter.value, target);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      controller.dispose();
    },
  );

  testWidgets(
    'lyric controls remain usable at 320px and reflect pause/resume',
    (tester) async {
      final player = _Player();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                child: LyricPlaybackBar(
                  player: player,
                  leading: const Icon(Icons.translate),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('暂停'));
      await tester.pump();
      expect(player.isPlaying, isFalse);
      expect(find.byTooltip('播放'), findsOneWidget);
      await tester.tap(find.byTooltip('播放'));
      await tester.pump();
      expect(player.isPlaying, isTrue);
      expect(player.toggles, 2);
      await tester.tap(find.byTooltip('下一首'));
      expect(player.skips, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      player.dispose();
    },
  );

  testWidgets(
    'custom background replaces the opaque page layer and clears live',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final theme = ThemeController();
      Widget page() => const Scaffold(
        body: LiquidGlassBackground(child: Center(child: Text('页面内容'))),
      );
      await tester.pumpWidget(
        AnimatedBuilder(
          animation: theme,
          builder: (_, _) => MaterialApp(
            theme: AppTheme.light(
              transparentBackground: theme.hasBackgroundImage,
            ),
            builder: (_, child) =>
                AppBackground(themeController: theme, child: child!),
            home: page(),
          ),
        ),
      );
      Finder opaqueLayer() => find.descendant(
        of: find.byType(LiquidGlassBackground),
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).color != null,
        ),
      );
      expect(opaqueLayer(), findsOneWidget);
      await theme.setBackgroundImagePath('missing-test-background.png');
      await theme.setBackgroundEnabled(true);
      await tester.pump();
      expect(find.byType(Image), findsOneWidget);
      expect(opaqueLayer(), findsNothing);
      expect(find.text('页面内容'), findsOneWidget);
      await theme.setBackgroundImagePath(null);
      await theme.setBackgroundEnabled(false);
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsNothing);
      expect(opaqueLayer(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      theme.dispose();
    },
  );
}
