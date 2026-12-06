import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../content/views/content_labels.dart';
import '../../quizzes/models/quiz_models.dart' show formatPoints;
import '../controllers/assignment_cubits.dart';
import '../data/file_gateway.dart';
import '../models/assignment_models.dart';
import 'assignment_widgets.dart';

/// A student's assignment: instructions, their answer (saved as a draft while typing), attached files, handing in, and
/// the grade and feedback once graded.
class AssignmentScreen extends StatelessWidget {
  const AssignmentScreen({required this.createController, this.files = const DeviceFileGateway(), super.key});

  final AssignmentWorkCubit Function() createController;
  final FileGateway files;

  @override
  Widget build(BuildContext context) =>
      BlocProvider(create: (_) => createController()..load(), child: _AssignmentView(files: files));
}

class _AssignmentView extends StatelessWidget {
  const _AssignmentView({required this.files});

  final FileGateway files;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<AssignmentWorkCubit>();
    final loadable = context.select((AssignmentWorkCubit cubit) => cubit.state.assignment);
    final assignment = loadable.value;
    return Scaffold(
      appBar: AppBar(title: Text(assignment?.title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis)),
      body:
          assignment == null
              ? Padding(
                padding: const EdgeInsets.all(AppSpacing.pageGutter),
                child: LoadableView(loadable: loadable, onRetry: cubit.load, builder: (_) => const SizedBox.shrink()),
              )
              // Keyed by assignment so the answer field starts from the saved text once loaded.
              : _Work(key: ValueKey(assignment.id), files: files),
    );
  }
}

class _Work extends StatefulWidget {
  const _Work({required this.files, super.key});

  final FileGateway files;

  @override
  State<_Work> createState() => _WorkState();
}

class _WorkState extends State<_Work> {
  static const _saveDelay = Duration(seconds: 2);

  late final AssignmentWorkCubit _cubit = context.read<AssignmentWorkCubit>();
  late final TextEditingController _answer = TextEditingController(
    text: _cubit.state.assignment.value?.submission?.bodyText ?? '',
  );
  Timer? _saveTimer;

  @override
  void dispose() {
    _saveTimer?.cancel();
    // Leaving with unsaved typing still saves it (the request outlives the screen).
    unawaited(_cubit.saveText(_answer.text));
    _answer.dispose();
    super.dispose();
  }

  void _onChanged(String _) {
    _saveTimer?.cancel();
    _saveTimer = Timer(_saveDelay, _saveNow);
  }

  Future<void> _saveNow() async {
    _saveTimer?.cancel();
    final failure = await _cubit.saveText(_answer.text);
    if (failure != null && mounted) showFailure(context, failure);
  }

  Future<void> _addFile() async {
    final picked = await widget.files.pick();
    if (picked == null || !mounted) return;
    final failure = await _cubit.addFile(picked);
    if (!mounted) return;
    if (failure != null) {
      showFailure(context, failure);
    } else {
      // The new row is the visible confirmation; a snackbar would cover the Hand in button.
      unawaited(
        SemanticsService.announce(AppLocalizations.of(context).fileAdded(picked.name), Directionality.of(context)),
      );
    }
  }

  Future<void> _removeFile(SubmissionFile file) async {
    final l10n = AppLocalizations.of(context);
    if (!await confirm(context, message: l10n.confirmRemoveFile(file.fileName), confirmLabel: l10n.actionRemove)) {
      return;
    }

    final failure = await _cubit.removeFile(file.id);
    if (failure != null && mounted) showFailure(context, failure);
  }

  Future<void> _handIn() async {
    _saveTimer?.cancel();
    final l10n = AppLocalizations.of(context);
    final saveFailure = await _cubit.saveText(_answer.text);
    if (!mounted) return;
    if (saveFailure != null) {
      showFailure(context, saveFailure);
      return;
    }

    final failure = await _cubit.submit();
    if (!mounted) return;
    if (failure != null) {
      showFailure(context, failure);
    } else {
      showMessage(context, l10n.handedInMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final state = context.watch<AssignmentWorkCubit>().state;
    final assignment = state.assignment.value!;
    final submission = assignment.submission;
    final editable = assignment.editable;
    final fileCount = submission?.files.length ?? 0;
    final handedIn = submission?.status == SubmissionStatus.submitted;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.pageGutter),
            children: [
              Text(
                assignment.dueAt == null
                    ? l10n.assignmentNoDueDate
                    : l10n.assignmentDue(formatDateTime(context, assignment.dueAt!)),
                style: textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xxs,
                children: [
                  submissionChip(l10n, submission?.status, isLate: submission?.isLate ?? false),
                  AppStatusChip(label: l10n.assignmentPoints(formatPoints(assignment.maxPoints))),
                  if (!assignment.acceptsWork && !(submission?.isGraded ?? false))
                    AppStatusChip(label: l10n.assignmentClosed),
                ],
              ),
              if (submission != null && submission.isGraded) ...[
                const SizedBox(height: AppSpacing.md),
                _GradeCard(submission: submission),
              ],
              if (submission?.submittedAt case final at? when handedIn) ...[
                const SizedBox(height: AppSpacing.md),
                Text(l10n.handedInOn(formatDateTime(context, at)), style: textTheme.bodyMedium),
                if (editable) Text(l10n.handedInEditHint, style: textTheme.bodySmall),
              ],
              if (assignment.instructions.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.lg),
                Semantics(header: true, child: Text(l10n.assignmentInstructions, style: textTheme.titleMedium)),
                const SizedBox(height: AppSpacing.xs),
                Text(assignment.instructions, style: textTheme.bodyLarge),
              ],
              const SizedBox(height: AppSpacing.lg),
              Semantics(header: true, child: Text(l10n.yourAnswer, style: textTheme.titleMedium)),
              const SizedBox(height: AppSpacing.xs),
              if (editable)
                Focus(
                  onFocusChange: (focused) {
                    if (!focused) unawaited(_saveNow());
                  },
                  child: TextField(
                    controller: _answer,
                    onChanged: _onChanged,
                    minLines: 6,
                    maxLines: 16,
                    maxLength: AssignmentLimits.bodyMax,
                    keyboardType: TextInputType.multiline,
                    decoration: InputDecoration(hintText: l10n.yourAnswerHint, counterText: ''),
                  ),
                )
              else
                Text(
                  (submission?.bodyText?.isNotEmpty ?? false) ? submission!.bodyText! : l10n.noAnswerText,
                  style: textTheme.bodyLarge,
                ),
              if (editable)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    state.savingText
                        ? l10n.savingAnswer
                        : (submission?.status == SubmissionStatus.draft ? l10n.draftSaved : ''),
                    style: textTheme.bodySmall?.copyWith(color: AppColors.inkMuted),
                  ),
                ),
              const SizedBox(height: AppSpacing.lg),
              Semantics(header: true, child: Text(l10n.attachedFiles, style: textTheme.titleMedium)),
              if (editable) Text(l10n.fileRules(AssignmentLimits.maxFiles), style: textTheme.bodySmall),
              const SizedBox(height: AppSpacing.xs),
              if (fileCount == 0 && state.uploadName == null) Text(l10n.noFilesYet, style: textTheme.bodyMedium),
              for (final file in submission?.files ?? const <SubmissionFile>[]) ...[
                SubmissionFileTile(
                  file: file,
                  onOpen: () => openSubmissionFile(context, files: widget.files, file: file, download: _cubit.download),
                  onRemove: editable ? () => _removeFile(file) : null,
                ),
                const SizedBox(height: AppSpacing.xs),
              ],
              if (state.uploadName case final name?) _UploadRow(name: name, progress: state.uploadProgress),
              if (editable && fileCount < AssignmentLimits.maxFiles && state.uploadName == null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: _addFile,
                    icon: const Icon(Icons.attach_file_rounded),
                    label: Text(l10n.addFile),
                  ),
                ),
            ],
          ),
        ),
        if (editable && !handedIn)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.pageGutter,
                AppSpacing.xs,
                AppSpacing.pageGutter,
                AppSpacing.sm,
              ),
              child: SizedBox(
                width: double.infinity,
                child: ValueListenableBuilder(
                  valueListenable: _answer,
                  builder: (context, value, _) {
                    final hasContent = value.text.trim().isNotEmpty || fileCount > 0;
                    return FilledButton(
                      onPressed: hasContent && !state.submitting && state.uploadName == null ? _handIn : null,
                      child: Text(hasContent ? l10n.actionHandIn : l10n.handInNeedsContent),
                    );
                  },
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _UploadRow extends StatelessWidget {
  const _UploadRow({required this.name, required this.progress});

  final String name;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Semantics(
      liveRegion: true,
      label: l10n.fileUploading(name),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.fileUploading(name), maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: AppSpacing.xxs),
            ClipRRect(
              borderRadius: const BorderRadius.all(AppRadii.pill),
              child: LinearProgressIndicator(
                value: progress > 0 ? progress : null,
                minHeight: 6,
                backgroundColor: AppColors.primarySoft,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GradeCard extends StatelessWidget {
  const _GradeCard({required this.submission});

  final Submission submission;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    return AppCard(
      child: Semantics(
        container: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.yourGrade, style: textTheme.titleSmall),
            Text(
              gradeLabel(l10n, submission.grade ?? 0, submission.maxPoints),
              style: textTheme.headlineSmall,
              textDirection: TextDirection.ltr,
            ),
            if (submission.feedback case final feedback? when feedback.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(l10n.teacherFeedback, style: textTheme.titleSmall),
              const SizedBox(height: AppSpacing.xxs),
              Text(feedback, style: textTheme.bodyLarge),
            ],
          ],
        ),
      ),
    );
  }
}
