import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

class AppHeader extends StatelessWidget {
  const AppHeader({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.secondary,
      child: const SafeArea(
        bottom: false,
        child: SizedBox(
          height: 8,
        ),
      ),
    );
  }
}