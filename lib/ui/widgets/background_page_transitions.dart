import 'package:flutter/material.dart';

import 'app_background.dart';

/// Material's zoom/fade transition paints a surface-colored scrim that hides
/// the shared wallpaper. Open wallpaper routes on a complete background layer
/// from the first frame, without a scrim or a transparent outgoing-page snapshot.
class BackgroundPageTransitionsBuilder extends PageTransitionsBuilder {
  const BackgroundPageTransitionsBuilder();

  @override
  Duration get transitionDuration => Duration.zero;
  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final controller = AppBackground.controllerOf(context);
    return controller == null
        ? child
        : AppBackground(themeController: controller, child: child);
  }
}
