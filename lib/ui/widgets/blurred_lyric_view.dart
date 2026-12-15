import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart' hide LineMetrics;
import 'package:flutter_lyric/core/lyric_controller.dart';
import 'package:flutter_lyric/core/lyric_model.dart';
import 'package:flutter_lyric/core/lyric_style.dart';
import 'package:flutter_lyric/core/lyric_styles.dart';
import 'package:flutter_lyric/render/lyric_layout.dart';
import 'package:flutter_lyric/render/lyric_painter.dart';
import 'package:flutter_lyric/widgets/mixins/lyric_layout_mixin.dart';
import 'package:flutter_lyric/widgets/mixins/lyric_line_highlight.dart';
import 'package:flutter_lyric/widgets/mixins/lyric_line_switch_mixin.dart';
import 'package:flutter_lyric/widgets/mixins/lyric_mask_mixin.dart';
import 'package:flutter_lyric/widgets/mixins/lyric_scroll_mixin.dart';
import 'package:flutter_lyric/widgets/mixins/lyric_touch_mixin.dart';

/// 在 flutter_lyric 的基础上给非当前行增加随距离递增的高斯模糊。
class BlurredLyricView extends StatefulWidget {
  const BlurredLyricView({
    super.key,
    required this.controller,
    this.width,
    this.height,
    this.style,
    this.maxBlurSigma = 6.0,
    this.blurStep = 1.4,
  });

  final LyricController controller;
  final double? width;
  final double? height;
  final LyricStyle? style;

  /// 距离当前行最远时的最大模糊强度。
  final double maxBlurSigma;

  /// 每远离当前行一行时增加的模糊强度。
  final double blurStep;

  @override
  State<BlurredLyricView> createState() => _BlurredLyricViewState();
}

class _BlurredLyricViewState extends State<BlurredLyricView>
    with
        TickerProviderStateMixin,
        LyricLayoutMixin,
        LyricScrollMixin,
        LyricMaskMixin,
        LyricTouchMixin,
        LyricLineHightlightMixin,
        LyricLineSwitchMixin {
  @override
  LyricController get controller => widget.controller;

  @override
  LyricStyle get style => widget.style ?? LyricStyles.default1;

  @override
  LyricLayout? layout;

  @override
  Size lyricSize = Size.zero;

  @override
  final scrollYNotifier = ValueNotifier<double>(0.0);

  int? _tappedIndex;
  Timer? _tapFeedbackTimer;

  @override
  void initState() {
    super.initState();
    controller.registerEvent(LyricEvent.reset, _clearTapFeedback);
  }

  void _clearTapFeedback(dynamic _) {
    _tapFeedbackTimer?.cancel();
    if (mounted && _tappedIndex != null) {
      setState(() => _tappedIndex = null);
    }
  }

  @override
  void dispose() {
    _tapFeedbackTimer?.cancel();
    controller.unregisterEvent(LyricEvent.reset, _clearTapFeedback);
    super.dispose();
    scrollYNotifier.dispose();
  }

  @override
  Widget wrapTouchWidget(BuildContext context, Widget child) {
    final touch = super.wrapTouchWidget(context, child);
    if (touch is! GestureDetector) return touch;
    // Keep the library's drag/fling behavior, but handle taps independently.
    // Its drag-down callback marks even a tap as dragging before onTapUp runs.
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: _seekToTappedLine,
      onTap: () {},
      onVerticalDragDown: touch.onVerticalDragDown,
      onVerticalDragStart: touch.onVerticalDragStart,
      onVerticalDragUpdate: touch.onVerticalDragUpdate,
      onVerticalDragCancel: touch.onVerticalDragCancel,
      onVerticalDragEnd: touch.onVerticalDragEnd,
      child: child,
    );
  }

  void _seekToTappedLine(TapUpDetails details) {
    final lines = controller.lyricNotifier.value?.lines;
    if (lines == null || showLineRects == null) return;
    for (final entry in showLineRects!.entries) {
      // Include half of the line gap, without overlapping adjacent targets.
      final rect = Rect.fromLTRB(
        entry.value.left,
        entry.value.top - style.lineGap / 2,
        entry.value.right,
        entry.value.bottom + style.lineGap / 2,
      );
      if (!rect.contains(details.localPosition) || entry.key >= lines.length) {
        continue;
      }
      _tapFeedbackTimer?.cancel();
      setState(() => _tappedIndex = entry.key);
      // Update immediately, including while paused or after dragging. Do not
      // wait for the decoder's position stream or the auto-resume delay.
      controller.stopSelection();
      controller.setProgress(lines[entry.key].start);
      updateScrollY(animate: false);
      controller.notifyEvent(LyricEvent.tapLine, entry.key);
      _tapFeedbackTimer = Timer(const Duration(milliseconds: 1100), () {
        _clearTapFeedback(null);
      });
      return;
    }
  }

  @override
  void onLayoutChange(LyricLayout layout) {
    super.onLayoutChange(layout);
    updateHighlightWidth();
    updateScrollY(animate: false);
  }

  @override
  void didUpdateWidget(covariant BlurredLyricView oldWidget) {
    if (widget.style != oldWidget.style ||
        widget.maxBlurSigma != oldWidget.maxBlurSigma ||
        widget.blurStep != oldWidget.blurStep) {
      onStyleChange();
    }
    super.didUpdateWidget(oldWidget);
  }

  @override
  Widget build(BuildContext context) {
    return wrapTouchWidget(
      context,
      SizedBox(
        width: widget.width ?? double.infinity,
        height: widget.height ?? double.infinity,
        child: Padding(
          padding: style.contentPadding.copyWith(top: 0, bottom: 0),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(constraints.maxWidth, constraints.maxHeight);
              if (size.width != lyricSize.width ||
                  size.height != lyricSize.height) {
                lyricSize = size;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) computeLyricLayout();
                });
              }
              if (layout == null) return const SizedBox.shrink();
              Widget result = buildLineSwitch((context, switchState) {
                return buildActiveHighlightWidth((double value) {
                  return ValueListenableBuilder(
                    valueListenable: scrollYNotifier,
                    builder: (context, double scrollY, child) {
                      return CustomPaint(
                        painter: _BlurredLyricPainter(
                          layout: layout!,
                          onShowLineRectsChange: (rects) {
                            showLineRects = rects;
                          },
                          style: style,
                          playIndex: controller.activeIndexNotifiter.value,
                          activeHighlightWidth: value,
                          isSelecting: controller.isSelectingNotifier.value,
                          scrollY: scrollY,
                          onAnchorIndexChange: (index) {
                            scheduleMicrotask(() {
                              if (!mounted) return;
                              controller.selectedIndexNotifier.value = index;
                            });
                          },
                          switchState: switchState,
                          maxBlurSigma: widget.maxBlurSigma,
                          blurStep: widget.blurStep,
                          tappedIndex: _tappedIndex,
                        ),
                        size: lyricSize,
                      );
                    },
                  );
                });
              });
              result = wrapMaskIfNeed(result);
              return result;
            },
          ),
        ),
      ),
    );
  }
}

class _BlurredLyricPainter extends LyricPainter {
  _BlurredLyricPainter({
    required super.layout,
    required super.playIndex,
    required super.scrollY,
    required super.onAnchorIndexChange,
    required super.activeHighlightWidth,
    required super.switchState,
    required super.isSelecting,
    required super.onShowLineRectsChange,
    required super.style,
    required this.maxBlurSigma,
    required this.blurStep,
    required this.tappedIndex,
  });

  final double maxBlurSigma;
  final double blurStep;
  final int? tappedIndex;

  @override
  void drawLine(
    Canvas canvas,
    LineMetrics metric,
    Size size,
    int index,
    bool isInAnchorArea,
  ) {
    if (index == tappedIndex) {
      final height = layout.getLineHeight(index == playIndex, index);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(-10, -7, size.width + 20, height + 14),
          const Radius.circular(12),
        ),
        Paint()..color = Colors.white.withValues(alpha: .14),
      );
    }
    final distance = (index - playIndex).abs();
    final shouldStaySharp =
        distance == 0 ||
        index == tappedIndex ||
        (isSelecting && isInAnchorArea);
    if (shouldStaySharp || maxBlurSigma <= 0) {
      super.drawLine(canvas, metric, size, index, isInAnchorArea);
      return;
    }

    final sigma = math.min(maxBlurSigma, blurStep * distance).toDouble();
    if (sigma <= 0) {
      super.drawLine(canvas, metric, size, index, isInAnchorArea);
      return;
    }

    final blurPaint = Paint()
      ..imageFilter = ImageFilter.blur(sigmaX: sigma, sigmaY: sigma);
    canvas.saveLayer(null, blurPaint);
    super.drawLine(canvas, metric, size, index, isInAnchorArea);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _BlurredLyricPainter oldDelegate) {
    return super.shouldRepaint(oldDelegate) ||
        oldDelegate.maxBlurSigma != maxBlurSigma ||
        oldDelegate.tappedIndex != tappedIndex ||
        oldDelegate.blurStep != blurStep;
  }
}
