import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class HapticSplashFactory extends InteractiveInkFeatureFactory {
  final InteractiveInkFeatureFactory delegate;
  final String hapticLevel;

  const HapticSplashFactory(this.delegate, this.hapticLevel);

  @override
  InteractiveInkFeature create({
    required MaterialInkController controller,
    required RenderBox referenceBox,
    required Offset position,
    required Color color,
    required TextDirection textDirection,
    bool containedInkWell = false,
    RectCallback? rectCallback,
    BorderRadius? borderRadius,
    ShapeBorder? customBorder,
    double? radius,
    VoidCallback? onRemoved,
  }) {
    if (hapticLevel == 'light') {
      HapticFeedback.selectionClick();
    } else if (hapticLevel == 'heavy') {
      HapticFeedback.heavyImpact();
    }
    // If 'off', do nothing

    return delegate.create(
      controller: controller,
      referenceBox: referenceBox,
      position: position,
      color: color,
      textDirection: textDirection,
      containedInkWell: containedInkWell,
      rectCallback: rectCallback,
      borderRadius: borderRadius,
      customBorder: customBorder,
      radius: radius,
      onRemoved: onRemoved,
    );
  }
}
