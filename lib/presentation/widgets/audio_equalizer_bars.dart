import 'package:flutter/material.dart';
import 'package:spotyfa/core/theme/app_colors.dart';

class AudioEqualizerBars extends StatefulWidget {
  final bool isPlaying;
  final Color color;
  final double height;

  const AudioEqualizerBars({
    super.key,
    required this.isPlaying,
    this.color = AppColors.primary,
    this.height = 16,
  });

  @override
  State<AudioEqualizerBars> createState() => _AudioEqualizerBarsState();
}

class _AudioEqualizerBarsState extends State<AudioEqualizerBars>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  bool _tickerEnabled = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    if (enabled != _tickerEnabled) {
      _tickerEnabled = enabled;
      _syncController();
    }
  }

  @override
  void initState() {
    super.initState();
    _syncController();
  }

  @override
  void didUpdateWidget(covariant AudioEqualizerBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying != oldWidget.isPlaying) {
      _syncController();
    }
  }

  void _syncController() {
    final shouldAnimate = widget.isPlaying && _tickerEnabled;
    if (shouldAnimate) {
      final controller = _controller ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 700),
      );
      if (!controller.isAnimating) {
        controller.repeat(reverse: true);
      }
    } else {
      _controller?.stop();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    _controller = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (!widget.isPlaying || controller == null) {
      return Icon(
        Icons.equalizer_rounded,
        color: widget.color,
        size: widget.height + 2,
      );
    }

    return SizedBox(
      width: 18,
      height: widget.height,
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final v = controller.value;
          final h1 = 0.35 + 0.65 * v;
          final h2 = 0.95 - 0.55 * v;
          final h3 = 0.45 + 0.55 * ((v + 0.5) % 1.0);
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _bar(widget.height * h1),
              _bar(widget.height * h2),
              _bar(widget.height * h3),
            ],
          );
        },
      ),
    );
  }

  Widget _bar(double h) {
    return Container(
      width: 3.5,
      height: h.clamp(4.0, widget.height),
      decoration: BoxDecoration(
        color: widget.color,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}
