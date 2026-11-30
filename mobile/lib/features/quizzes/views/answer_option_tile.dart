import 'package:flutter/material.dart';

import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';

/// How an option looks in review (after submitting, when the review policy allows).
enum OptionReview { none, correct, wrongChoice }

/// An answer option: a radio (one answer) or checkbox (several), at least 64 dp tall. In review it says in words
/// whether it is the correct answer and/or the student's answer, so meaning never relies on colour alone.
class AnswerOptionTile extends StatelessWidget {
  const AnswerOptionTile({
    required this.text,
    required this.selected,
    required this.multiple,
    this.onTap,
    this.review = OptionReview.none,
    super.key,
  });

  final String text;
  final bool selected;
  final bool multiple;
  final VoidCallback? onTap;
  final OptionReview review;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final (border, background) = switch (review) {
      OptionReview.correct => (AppColors.success, AppColors.successSoft),
      OptionReview.wrongChoice => (AppColors.error, AppColors.errorSoft),
      OptionReview.none when selected => (AppColors.primary, AppColors.primarySoft),
      OptionReview.none => (AppColors.border, AppColors.surface),
    };
    final notes = [
      if (review == OptionReview.correct) l10n.correctAnswer,
      if (review != OptionReview.none && selected) l10n.yourAnswer,
    ];
    final icon =
        multiple
            ? (selected ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded)
            : (selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded);

    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: !multiple,
      button: onTap != null,
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(AppRadii.card),
          side: BorderSide(color: border, width: selected || review != OptionReview.none ? 2 : 1.5),
        ),
        child: InkWell(
          borderRadius: const BorderRadius.all(AppRadii.card),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
              child: Row(
                children: [
                  Icon(icon, color: selected ? AppColors.primary : AppColors.inkMuted),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(text, style: textTheme.bodyLarge),
                        if (notes.isNotEmpty)
                          Text(
                            notes.join(' · '),
                            style: textTheme.labelMedium?.copyWith(
                              color: review == OptionReview.correct ? AppColors.success : AppColors.error,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (review == OptionReview.correct) const Icon(Icons.check_circle_rounded, color: AppColors.success),
                  if (review == OptionReview.wrongChoice) const Icon(Icons.cancel_rounded, color: AppColors.error),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
