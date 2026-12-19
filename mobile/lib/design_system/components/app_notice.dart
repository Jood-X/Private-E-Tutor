import 'package:flutter/material.dart';

import '../tokens/app_colors.dart';
import '../tokens/app_dimensions.dart';

/// A short, non-blocking notice the user should read before going on (amber, with an icon so colour isn't the only
/// signal). For permanent choices and limits, not for errors.
class AppNotice extends StatelessWidget {
  const AppNotice({required this.message, this.icon = Icons.info_outline_rounded, super.key});

  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(color: AppColors.accentSoft, borderRadius: BorderRadius.all(AppRadii.card)),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: AppColors.onAccentSoft, size: 20),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppColors.onAccentSoft),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
