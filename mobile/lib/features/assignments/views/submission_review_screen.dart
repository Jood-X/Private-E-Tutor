import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/components/app_text_field.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../content/views/content_labels.dart';
import '../../quizzes/models/quiz_models.dart' show formatPoints;
import '../controllers/assignment_cubits.dart';
import '../data/file_gateway.dart';
import '../models/assignment_models.dart';
import 'assignment_widgets.dart';

/// One student's handed-in work: the answer and files, and the grade with feedback.
class SubmissionReviewScreen extends StatelessWidget {
  const SubmissionReviewScreen({required this.createController, this.files = const DeviceFileGateway(), super.key});

  final SubmissionReviewCubit Function() createController;
  final FileGateway files;

  @override
  Widget build(BuildContext context) =>
      BlocProvider(create: (_) => createController()..load(), child: _ReviewView(files: files));
}

class _ReviewView extends StatelessWidget {
  const _ReviewView({required this.files});

  final FileGateway files;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<SubmissionReviewCubit>();
    final loadable = context.select((SubmissionReviewCubit cubit) => cubit.state.submission);
    final submission = loadable.value;
    return Scaffold(
      appBar: AppBar(title: Text(submission?.studentName ?? '', maxLines: 1, overflow: TextOverflow.ellipsis)),
      body:
          submission == null
              ? Padding(
                padding: const EdgeInsets.all(AppSpacing.pageGutter),
                child: LoadableView(loadable: loadable, onRetry: cubit.load, builder: (_) => const SizedBox.shrink()),
              )
              : _Review(key: ValueKey(submission.id), files: files),
    );
  }
}

class _Review extends StatefulWidget {
  const _Review({required this.files, super.key});

  final FileGateway files;

  @override
  State<_Review> createState() => _ReviewState();
}

class _ReviewState extends State<_Review> {
  late final SubmissionReviewCubit _cubit = context.read<SubmissionReviewCubit>();
  late final Submission _initial = _cubit.state.submission.value!;
  late final _grade = TextEditingController(text: _initial.grade == null ? '' : formatPoints(_initial.grade!));
  late final _feedback = TextEditingController(text: _initial.feedback ?? '');
  String? _gradeError;

  @override
  void dispose() {
    _grade.dispose();
    _feedback.dispose();
    super.dispose();
  }

  Future<void> _save(Submission submission) async {
    final l10n = AppLocalizations.of(context);
    final grade = double.tryParse(_grade.text.trim().replaceAll(',', '.'));
    final invalid = grade == null || grade < 0 || grade > submission.maxPoints;
    setState(() => _gradeError = invalid ? l10n.validationGrade(formatPoints(submission.maxPoints)) : null);
    if (invalid) return;

    FocusScope.of(context).unfocus();
    final failure = await _cubit.grade(grade, _feedback.text);
    if (!mounted) return;
    if (failure != null) {
      showFailure(context, failure);
    } else {
      showMessage(context, l10n.gradeSaved);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final state = context.watch<SubmissionReviewCubit>().state;
    final submission = state.submission.value!;

    return ListView(
      padding: const EdgeInsets.all(AppSpacing.pageGutter),
      children: [
        Text(submission.assignmentTitle, style: textTheme.titleMedium),
        if (submission.submittedAt case final at?)
          Text(l10n.handedInOn(formatDateTime(context, at)), style: textTheme.bodyMedium),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          children: [
            if (submission.isGraded)
              AppStatusChip(
                label: gradeLabel(l10n, submission.grade ?? 0, submission.maxPoints),
                tone: StatusTone.success,
              )
            else
              AppStatusChip(label: l10n.toGrade, tone: StatusTone.info),
            if (submission.isLate) AppStatusChip(label: l10n.lateChip, tone: StatusTone.warning),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        Semantics(header: true, child: Text(l10n.studentAnswer, style: textTheme.titleMedium)),
        const SizedBox(height: AppSpacing.xs),
        SelectableText(
          (submission.bodyText?.isNotEmpty ?? false) ? submission.bodyText! : l10n.noAnswerText,
          style: textTheme.bodyLarge,
        ),
        const SizedBox(height: AppSpacing.lg),
        Semantics(header: true, child: Text(l10n.attachedFiles, style: textTheme.titleMedium)),
        const SizedBox(height: AppSpacing.xs),
        if (submission.files.isEmpty) Text(l10n.noFilesAttached, style: textTheme.bodyMedium),
        for (final file in submission.files) ...[
          SubmissionFileTile(
            file: file,
            onOpen: () => openSubmissionFile(context, files: widget.files, file: file, download: _cubit.download),
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
        const SizedBox(height: AppSpacing.lg),
        Semantics(header: true, child: Text(l10n.gradeTitle, style: textTheme.titleMedium)),
        const SizedBox(height: AppSpacing.xs),
        AppTextField(
          label: l10n.fieldGrade(formatPoints(submission.maxPoints)),
          controller: _grade,
          error: _gradeError,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.next,
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(l10n.fieldFeedback, style: textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs - 2),
        TextField(
          controller: _feedback,
          minLines: 3,
          maxLines: 8,
          maxLength: AssignmentLimits.feedbackMax,
          keyboardType: TextInputType.multiline,
          decoration: InputDecoration(hintText: l10n.feedbackHint, counterText: ''),
        ),
        const SizedBox(height: AppSpacing.md),
        FilledButton(
          onPressed: state.saving ? null : () => _save(submission),
          child: Text(submission.isGraded ? l10n.actionUpdateGrade : l10n.actionSaveGrade),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(l10n.gradeFinalHint, style: textTheme.bodySmall),
      ],
    );
  }
}
