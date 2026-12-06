import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/api/api_failure.dart';
import '../../../design_system/components/app_state_views.dart';
import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../content/models/content_models.dart';
import '../../content/views/content_labels.dart';
import '../../quizzes/models/quiz_models.dart' show formatPoints;
import '../controllers/assignment_cubits.dart';
import '../data/file_gateway.dart';
import '../models/assignment_models.dart';
import 'assignment_settings_screen.dart';
import 'assignment_widgets.dart';
import 'submission_review_screen.dart';

/// One assignment for its teacher: settings and status, and the work students handed in (ungraded first).
class AssignmentEditorScreen extends StatelessWidget {
  const AssignmentEditorScreen({
    required this.createController,
    required this.createReviewController,
    this.files = const DeviceFileGateway(),
    super.key,
  });

  final AssignmentEditorCubit Function() createController;
  final SubmissionReviewCubit Function(String submissionId) createReviewController;
  final FileGateway files;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) => createController()..load(),
    child: _EditorView(createReviewController: createReviewController, files: files),
  );
}

class _EditorView extends StatelessWidget {
  const _EditorView({required this.createReviewController, required this.files});

  final SubmissionReviewCubit Function(String submissionId) createReviewController;
  final FileGateway files;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<AssignmentEditorCubit>();
    final state = context.watch<AssignmentEditorCubit>().state;
    final assignment = state.assignment.value;
    return Scaffold(
      appBar: AppBar(
        title: Text(assignment?.settings.title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [if (assignment != null) _Menu(assignment: assignment)],
      ),
      body: RefreshIndicator(
        onRefresh: cubit.load,
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.pageGutter),
          children: [
            LoadableView(
              loadable: state.assignment,
              onRetry: cubit.load,
              builder: (value) => _Overview(assignment: value),
            ),
            if (assignment != null) ...[
              const SizedBox(height: AppSpacing.xl),
              Semantics(
                header: true,
                child: Text(AppLocalizations.of(context).handedInWork, style: Theme.of(context).textTheme.titleLarge),
              ),
              const SizedBox(height: AppSpacing.xs),
              LoadableView(
                loadable: state.submissions,
                onRetry: cubit.load,
                builder:
                    (submissions) =>
                        submissions.isEmpty
                            ? AppEmptyState(
                              message: AppLocalizations.of(context).noWorkHandedIn,
                              icon: Icons.inbox_outlined,
                            )
                            : Column(
                              children: [
                                for (final submission in submissions) ...[
                                  _SubmissionRow(
                                    submission: submission,
                                    maxPoints: assignment.settings.maxPoints,
                                    onTap: () async {
                                      await Navigator.of(context).push<void>(
                                        MaterialPageRoute(
                                          builder:
                                              (_) => SubmissionReviewScreen(
                                                createController: () => createReviewController(submission.id),
                                                files: files,
                                              ),
                                        ),
                                      );
                                      await cubit.load();
                                    },
                                  ),
                                  const SizedBox(height: AppSpacing.sm),
                                ],
                              ],
                            ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview({required this.assignment});

  final TeacherAssignment assignment;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final cubit = context.read<AssignmentEditorCubit>();
    final settings = assignment.settings;
    final details = [
      l10n.quizPoints(formatPoints(settings.maxPoints)),
      if (settings.dueAt case final due?)
        l10n.assignmentDue(formatDateTime(context, due))
      else
        l10n.assignmentNoDueDate,
      l10n.gradedOf(assignment.gradedCount, assignment.submittedCount),
    ].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(details, style: textTheme.bodyMedium)),
            const SizedBox(width: AppSpacing.xs),
            contentStatusChip(l10n, assignment.status),
          ],
        ),
        if (settings.instructions.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Text(settings.instructions, style: textTheme.bodyLarge),
        ],
        const SizedBox(height: AppSpacing.md),
        if (assignment.status == ContentStatus.published)
          AppCard(child: Text(l10n.assignmentPublishedHint, style: textTheme.bodyMedium))
        else ...[
          AppCard(
            child: Text(
              assignment.status == ContentStatus.draft ? l10n.assignmentDraftHint : l10n.assignmentArchivedHint,
              style: textTheme.bodyMedium,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          FilledButton(
            onPressed: () => _run(context, cubit.setStatus(ContentStatus.published)),
            child: Text(l10n.publishAssignment),
          ),
        ],
      ],
    );
  }
}

class _SubmissionRow extends StatelessWidget {
  const _SubmissionRow({required this.submission, required this.maxPoints, required this.onTap});

  final SubmissionSummary submission;
  final double maxPoints;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final graded = submission.status == SubmissionStatus.graded;
    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(submission.studentName, style: textTheme.titleMedium),
                Text(
                  [
                    if (submission.submittedAt case final at?) l10n.handedInOn(formatDateTime(context, at)),
                    l10n.fileCount(submission.fileCount),
                  ].join(' · '),
                  style: textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xxs,
                  children: [
                    if (graded)
                      AppStatusChip(label: gradeLabel(l10n, submission.grade ?? 0, maxPoints), tone: StatusTone.success)
                    else
                      AppStatusChip(label: l10n.toGrade, tone: StatusTone.info),
                    if (submission.isLate) AppStatusChip(label: l10n.lateChip, tone: StatusTone.warning),
                  ],
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded),
        ],
      ),
    );
  }
}

/// Settings, unpublish, archive and delete, as the server allows them.
class _Menu extends StatelessWidget {
  const _Menu({required this.assignment});

  final TeacherAssignment assignment;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cubit = context.read<AssignmentEditorCubit>();
    return PopupMenuButton<VoidCallback>(
      tooltip: MaterialLocalizations.of(context).showMenuTooltip,
      onSelected: (action) => action(),
      itemBuilder:
          (_) => [
            PopupMenuItem(
              value: () async {
                final settings = await Navigator.of(context).push<AssignmentSettings>(
                  MaterialPageRoute(builder: (_) => AssignmentSettingsScreen(initial: assignment.settings)),
                );
                if (settings != null && context.mounted) await _run(context, cubit.saveSettings(settings));
              },
              child: Text(l10n.assignmentSettings),
            ),
            if (assignment.status == ContentStatus.published && !assignment.hasSubmissions)
              PopupMenuItem(
                value: () => _run(context, cubit.setStatus(ContentStatus.draft)),
                child: Text(l10n.actionUnpublish),
              ),
            if (assignment.status == ContentStatus.published)
              PopupMenuItem(
                value: () => _run(context, cubit.setStatus(ContentStatus.archived)),
                child: Text(l10n.actionArchive),
              ),
            if (assignment.status == ContentStatus.draft && !assignment.hasSubmissions)
              PopupMenuItem(
                value: () async {
                  if (!await confirm(
                    context,
                    message: l10n.confirmDelete(assignment.settings.title),
                    confirmLabel: l10n.actionDelete,
                  )) {
                    return;
                  }
                  final failure = await cubit.delete();
                  if (!context.mounted) return;
                  if (failure != null) {
                    showFailure(context, failure);
                  } else {
                    Navigator.of(context).pop();
                  }
                },
                child: Text(l10n.actionDelete, style: const TextStyle(color: AppColors.error)),
              ),
          ],
    );
  }
}

Future<void> _run(BuildContext context, Future<ApiFailure?> action) async {
  final failure = await action;
  if (failure != null && context.mounted) showFailure(context, failure);
}
