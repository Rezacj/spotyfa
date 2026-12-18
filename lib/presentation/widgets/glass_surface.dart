import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/presentation/providers/music_providers.dart';

/// Centralized, contrast-safe glassmorphism container synchronized with the
/// user's global Glass Effect toggle (`settingsProvider.glassEffectEnabled`).
class GlassContainer extends ConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final glassEnabled = ref.watch(
      settingsProvider.select((s) => s.glassEffectEnabled),
    );

    if (!glassEnabled) {
      return Container(
        margin: margin,
        padding: padding,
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

    final tintBase = glassTint ?? solidColor;
    final resolvedBorder = borderColor ?? Colors.white.withValues(alpha: 0.14);

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: boxShadow,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: 0.08),
                  tintBase.withValues(alpha: glassOpacity),
                  tintBase.withValues(alpha: (glassOpacity + 0.08).clamp(0, 1)),
                ],
                stops: const [0.0, 0.25, 1.0],
              ),
              borderRadius: borderRadius,
              border: borderWidth > 0
                  ? Border.all(color: resolvedBorder, width: borderWidth)
                  : null,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Dialog container that renders frosted glassmorphism when enabled globally,
/// and solid high-contrast surface when disabled.
class GlassDialog extends ConsumerWidget {
  final Widget? title;
  final Widget? content;
  final List<Widget>? actions;

  const GlassDialog({super.key, this.title, this.content, this.actions});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glassEnabled = ref.watch(
      settingsProvider.select((s) => s.glassEffectEnabled),
    );

    if (!glassEnabled) {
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

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: GlassContainer(
        solidColor: AppColors.surfaceElevated,
        glassOpacity: 0.78,
        blurSigma: 20,
        borderRadius: BorderRadius.circular(22),
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 14),
        boxShadow: const [
          BoxShadow(
            color: Colors.black54,
            blurRadius: 28,
            offset: Offset(0, 10),
          ),
        ],
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null) ...[title!, const SizedBox(height: 14)],
            if (content != null) content!,
            if (actions != null && actions!.isNotEmpty) ...[
              const SizedBox(height: 16),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 8,
                overflowSpacing: 8,
                children: actions!,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Shows a modal bottom sheet that automatically honors the global Glass Effect setting.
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
        glassOpacity: 0.80,
        blurSigma: 20,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        borderColor: Colors.white.withValues(alpha: 0.14),
        child: builder(ctx),
      );
    },
  );
}
