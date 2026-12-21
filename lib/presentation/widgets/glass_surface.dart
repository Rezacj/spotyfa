import 'package:flutter/material.dart';
import 'package:spotyfa/core/theme/app_colors.dart';

/// Shared visual tokens for the only two surfaces that may use blur:
/// the bottom navigation bar and the mini player.
///
/// Keeping the palette, radius, border, shadow, and blur in one place makes
/// the two floating surfaces read as a single connected glass system while
/// keeping blur radius small and tightly clipped.
class SpotyGlassStyle {
  const SpotyGlassStyle._();

  static const double blurSigma = 12.0;
  static const BorderRadius floatingRadius = BorderRadius.all(
    Radius.circular(22),
  );
  static const Color borderColor = Color(0x26FFFFFF);
  static const Color solidSurface = AppColors.graphiteSurface;

  /// Solid deep-graphite gradient used by the bottom navigation bar and mini
  /// player when the glass effect is disabled.
  static const LinearGradient solidGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [AppColors.graphiteSurface, AppColors.graphiteSurfaceDeep],
  );

  static const LinearGradient gradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color(0xD12A2F2D),
      Color(0xD91B1F1D),
      Color(0xE0121514),
    ],
    stops: [0.0, 0.45, 1.0],
  );

  static const List<BoxShadow> shadows = [
    BoxShadow(
      color: Color(0x66000000),
      blurRadius: 22,
      offset: Offset(0, 10),
    ),
    BoxShadow(
      color: Color(0x1F000000),
      blurRadius: 6,
      offset: Offset(0, 2),
    ),
  ];
}

/// Solid surface container used across SpotyFa cards, panels, and sheets.
///
/// The global glass effect is intentionally limited to the bottom navigation
/// bar and mini player. Keeping all other surfaces solid avoids attaching
/// expensive BackdropFilter layers to scrolling content, dialogs, headers, and
/// large panels while preserving the existing solid appearance.
class GlassContainer extends StatelessWidget {
  final Widget child;
  final BorderRadiusGeometry borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color solidColor;
  final Color? glassTint;
  final double glassOpacity;
  final double blurSigma;
  final Color? borderColor;
  final double borderWidth;
  final List<BoxShadow>? boxShadow;
  final Gradient? solidGradient;

  const GlassContainer({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(18)),
    this.padding,
    this.margin,
    this.solidColor = AppColors.surface,
    this.glassTint,
    this.glassOpacity = 0.68,
    this.blurSigma = 14.0,
    this.borderColor,
    this.borderWidth = 1.0,
    this.boxShadow,
    this.solidGradient,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: padding,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: solidGradient == null ? solidColor : null,
        gradient: solidGradient,
        borderRadius: borderRadius,
        border: borderWidth > 0
            ? Border.all(
                color: borderColor ?? AppColors.border,
                width: borderWidth,
              )
            : null,
        boxShadow: boxShadow,
      ),
      child: child,
    );
  }
}

/// High-contrast dialog surface. Dialogs intentionally do not use blur.
class GlassDialog extends StatelessWidget {
  final Widget? title;
  final Widget? content;
  final List<Widget>? actions;

  const GlassDialog({super.key, this.title, this.content, this.actions});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: AppColors.border),
      ),
      title: title,
      content: content,
      actions: actions,
    );
  }
}

/// Shows a modal bottom sheet with the standard solid SpotyFa surface.
Future<T?> showGlassModalBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
}) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    elevation: 0,
    isScrollControlled: isScrollControlled,
    builder: (ctx) {
      return GlassContainer(
        solidColor: AppColors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        borderColor: AppColors.border,
        child: builder(ctx),
      );
    },
  );
}
