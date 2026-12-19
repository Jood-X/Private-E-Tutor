import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/api/api_result.dart';
import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../content/views/content_labels.dart';
import '../../quizzes/models/quiz_models.dart' show formatPoints;
import '../data/file_gateway.dart';
import '../models/assignment_models.dart';

/// "12 Dec 2026, 18:00" in the device's time zone and the app's language.
String formatDateTime(BuildContext context, DateTime utc) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  // Western digits in every language (decision D15).
  return (DateFormat.yMMMd(locale).add_Hm()..useNativeDigits = false).format(utc.toLocal());
}

/// "850 KB", "2.4 MB".
String formatFileSize(AppLocalizations l10n, int bytes) =>
    bytes < 1024 * 1024
        ? l10n.fileSizeKb((bytes / 1024).ceil())
        : l10n.fileSizeMb(((bytes / (1024 * 1024)) * 10).round() / 10);

String gradeLabel(AppLocalizations l10n, double grade, double maxPoints) =>
    l10n.assignmentGrade(formatPoints(grade), formatPoints(maxPoints));

/// Downloads a file and opens it with the device's viewer, reporting failures.
Future<void> openSubmissionFile(
  BuildContext context, {
  required FileGateway files,
  required SubmissionFile file,
  required Future<ApiResult<Uint8List>> Function(String fileId) download,
}) => openDownloadedFile(context, files: files, fileName: file.fileName, download: () => download(file.id));

/// Downloads any file (submission, lesson PDF) and opens it with the device's viewer, reporting failures.
Future<void> openDownloadedFile(
  BuildContext context, {
  required FileGateway files,
  required String fileName,
  required Future<ApiResult<Uint8List>> Function() download,
}) async {
  final l10n = AppLocalizations.of(context);
  showMessage(context, l10n.fileOpening(fileName));
  switch (await download()) {
    case ApiError(:final failure):
      if (context.mounted) showFailure(context, failure);
    case ApiSuccess(:final value):
      final opened = await files.open(fileName, value);
      if (!opened && context.mounted) showMessage(context, l10n.fileOpenFailed);
  }
}

/// One attached file: type icon, name and size; tap to open, optional remove button.
class SubmissionFileTile extends StatelessWidget {
  const SubmissionFileTile({required this.file, required this.onOpen, this.onRemove, super.key});

  final SubmissionFile file;
  final VoidCallback onOpen;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      padding: const EdgeInsetsDirectional.fromSTEB(AppSpacing.md, AppSpacing.xs, AppSpacing.xxs, AppSpacing.xs),
      onTap: onOpen,
      child: Row(
        children: [
          Icon(
            file.isImage ? Icons.image_outlined : Icons.picture_as_pdf_outlined,
            color: AppColors.primary,
            semanticLabel: file.isImage ? l10n.fileTypeImage : l10n.fileTypePdf,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(file.fileName, style: textTheme.bodyLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(formatFileSize(l10n, file.sizeBytes), style: textTheme.bodySmall),
              ],
            ),
          ),
          if (onRemove != null)
            IconButton(
              tooltip: l10n.fileRemove(file.fileName),
              onPressed: onRemove,
              icon: const Icon(Icons.close_rounded),
            )
          else
            const SizedBox(width: AppSpacing.sm),
        ],
      ),
    );
  }
}

/// A status chip for a student's work: not started, draft, handed in (late), graded.
AppStatusChip submissionChip(
  AppLocalizations l10n,
  SubmissionStatus? status, {
  required bool isLate,
  String? grade,
}) => switch (status) {
  null => AppStatusChip(label: l10n.submissionNotStarted),
  SubmissionStatus.draft => AppStatusChip(label: l10n.submissionDraft, tone: StatusTone.info),
  SubmissionStatus.submitted when isLate => AppStatusChip(label: l10n.submissionHandedInLate, tone: StatusTone.warning),
  SubmissionStatus.submitted => AppStatusChip(label: l10n.submissionHandedIn, tone: StatusTone.success),
  SubmissionStatus.graded => AppStatusChip(label: grade ?? l10n.submissionGraded, tone: StatusTone.success),
};
