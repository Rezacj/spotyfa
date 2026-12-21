import 'package:flutter/material.dart';
import 'package:spotyfa/core/theme/app_colors.dart';
import 'package:spotyfa/core/theme/app_text_styles.dart';
import 'package:spotyfa/presentation/widgets/glass_surface.dart';

const List<int> kSleepTimerPresetMinutes = [15, 30, 45, 60];

const int _minCustomSleepTimerMinutes = 1;
const int _maxCustomSleepTimerMinutes = 1440;

/// Shows a validated custom Sleep Timer duration dialog and returns the
/// selected number of minutes, or null when the user cancels.
Future<int?> showCustomSleepTimerDialog(
  BuildContext context, {
  required bool isEn,
  int? initialMinutes,
}) {
  return showDialog<int>(
    context: context,
    builder: (_) => _CustomSleepTimerDialog(
      isEn: isEn,
      initialMinutes: initialMinutes,
    ),
  );
}

String _normalizeDigits(String input) {
  final buffer = StringBuffer();
  for (final rune in input.runes) {
    if (rune >= 0x06F0 && rune <= 0x06F9) {
      buffer.writeCharCode(0x30 + rune - 0x06F0);
    } else if (rune >= 0x0660 && rune <= 0x0669) {
      buffer.writeCharCode(0x30 + rune - 0x0660);
    } else {
      buffer.writeCharCode(rune);
    }
  }
  return buffer.toString();
}

class _CustomSleepTimerDialog extends StatefulWidget {
  final bool isEn;
  final int? initialMinutes;

  const _CustomSleepTimerDialog({
    required this.isEn,
    required this.initialMinutes,
  });

  @override
  State<_CustomSleepTimerDialog> createState() =>
      _CustomSleepTimerDialogState();
}

class _CustomSleepTimerDialogState extends State<_CustomSleepTimerDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.initialMinutes?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final raw = _normalizeDigits(_controller.text.trim());
    if (raw.isEmpty) {
      setState(() {
        _errorText = widget.isEn
            ? 'Please enter a duration in minutes.'
            : 'لطفاً مدت زمان را بر حسب دقیقه وارد کنید.';
      });
      return;
    }

    final minutes = RegExp(r'^[0-9]+$').hasMatch(raw)
        ? int.tryParse(raw)
        : null;
    if (minutes == null || minutes < _minCustomSleepTimerMinutes) {
      setState(() {
        _errorText = widget.isEn
            ? 'Enter a valid positive whole number of minutes.'
            : 'یک عدد صحیح مثبت معتبر وارد کنید.';
      });
      return;
    }

    if (minutes > _maxCustomSleepTimerMinutes) {
      setState(() {
        _errorText = widget.isEn
            ? 'Maximum duration is $_maxCustomSleepTimerMinutes minutes (24 hours).'
            : 'حداکثر مدت زمان مجاز $_maxCustomSleepTimerMinutes دقیقه (۲۴ ساعت) است.';
      });
      return;
    }

    Navigator.of(context).pop(minutes);
  }

  @override
  Widget build(BuildContext context) {
    final isEn = widget.isEn;
    return GlassDialog(
      title: Text(
        isEn ? 'Custom Sleep Timer' : 'تایمر خواب دلخواه',
        style: AppTextStyles.titleLarge,
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isEn
                  ? 'Enter a duration from $_minCustomSleepTimerMinutes to $_maxCustomSleepTimerMinutes minutes.'
                  : 'مدت زمان را از $_minCustomSleepTimerMinutes تا $_maxCustomSleepTimerMinutes دقیقه وارد کنید.',
              style: AppTextStyles.caption.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('sleep_timer_custom_input'),
              controller: _controller,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                signed: false,
                decimal: false,
              ),
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              onChanged: (_) {
                if (_errorText != null) {
                  setState(() => _errorText = null);
                }
              },
              style: const TextStyle(color: Colors.white, fontSize: 16),
              decoration: InputDecoration(
                hintText: isEn ? 'Minutes' : 'دقیقه',
                hintStyle: const TextStyle(color: AppColors.textMuted),
                suffixText: isEn ? 'min' : 'دقیقه',
                suffixStyle: const TextStyle(color: AppColors.textSecondary),
                errorText: _errorText,
                errorStyle: const TextStyle(color: AppColors.error),
                filled: true,
                fillColor: AppColors.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: AppColors.primary),
                ),
                errorBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: AppColors.error),
                ),
                focusedErrorBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: AppColors.error),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            isEn ? 'Cancel' : 'لغو',
            style: const TextStyle(color: AppColors.textSecondary),
          ),
        ),
        ElevatedButton(
          key: const ValueKey('sleep_timer_custom_start'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.black,
          ),
          onPressed: _submit,
          child: Text(isEn ? 'Start' : 'شروع'),
        ),
      ],
    );
  }
}
