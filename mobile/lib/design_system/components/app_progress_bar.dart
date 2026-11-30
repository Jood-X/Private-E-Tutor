import 'package:flutter/material.dart';

import '../tokens/app_colors.dart';
import '../tokens/app_dimensions.dart';

/// A labelled progress bar ("3 of 5 lessons"). The text always accompanies the bar, so progress never relies on
/// colour alone, and screen readers hear the label once (the bar itself is excluded from semantics).
class AppProgressBar extends StatelessWidget {
  const AppProgressBar({required this.completed, required this.total, required this.label, super.key});

  final int completed;
  final int total;

  /// Already-localized description, e.g. "3 of 5 lessons".
  final String label;

  @override
  Widget build(BuildContext context) {
    final value = total == 0 ? 0.0 : (completed / total).clamp(0.0, 1.0);
    final done = total > 0 && completed >= total;
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.all(AppRadii.pill),
            child: LinearProgressIndicator(
              value: value,
              minHeight: 8,
              backgroundColor: AppColors.primarySoft,
              color: done ? AppColors.success : AppColors.primary,
            ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(label, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.inkMuted)),
        ],
      ),
    );
  }
}
