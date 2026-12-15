import 'dart:io';

import 'package:flutter/material.dart';

import '../../controllers/theme_controller.dart';

/// Shared background beneath routes, including the player's dark presentation.
class AppBackground extends StatelessWidget {
  const AppBackground({
    super.key,
    required this.themeController,
    required this.child,
    this.brightness,
  });

  final ThemeController themeController;
  final Widget child;
  final Brightness? brightness;

  static bool isActiveOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_BackgroundScope>()?.enabled ??
      false;

  static ThemeController? controllerOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_BackgroundScope>()
      ?.controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: themeController,
      child: child,
      builder: (context, child) {
        final enabled = themeController.hasBackgroundImage;
        final dark =
            (brightness ?? Theme.of(context).brightness) == Brightness.dark;
        final base = dark ? const Color(0xFF06070A) : Colors.white;
        return _BackgroundScope(
          enabled: enabled,
          controller: themeController,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Keep the page at the same tree position when enabling/disabling.
              // Changing backgrounds must not recreate the current route.
              Positioned.fill(
                child: IgnorePointer(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: base),
                      if (enabled) ...[
                        Image.file(
                          File(themeController.backgroundImagePath!),
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                          excludeFromSemantics: true,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                        ColoredBox(
                          color: base.withValues(
                            alpha: 1 - themeController.backgroundOpacity,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              child!,
            ],
          ),
        );
      },
    );
  }
}

class _BackgroundScope extends InheritedWidget {
  const _BackgroundScope({
    required this.enabled,
    required this.controller,
    required super.child,
  });

  final bool enabled;
  final ThemeController controller;

  @override
  bool updateShouldNotify(_BackgroundScope oldWidget) =>
      enabled != oldWidget.enabled || controller != oldWidget.controller;
}
