import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/routes.dart';
import '../../../core/api/api_failure.dart';
import '../../../design_system/components/app_markdown.dart';
import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../assignments/data/file_gateway.dart';
import '../../assignments/views/assignment_widgets.dart' show openDownloadedFile;
import '../../content/models/content_models.dart';
import '../../content/views/content_labels.dart';
import '../controllers/learning_cubits.dart';
import 'video_player_screen.dart';

/// Opens a link outside the app. Injected so widget tests don't launch anything.
typedef LinkOpener = Future<bool> Function(Uri uri);

Future<bool> openExternally(Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication);

/// A lesson: summary, the teacher's notes and its resources, with the student's progress. Opening the lesson records
/// it as started; documents, links and notes-only lessons are marked done here; videos complete by watching.
class StudentLessonScreen extends StatelessWidget {
  const StudentLessonScreen({
    required this.createController,
    required this.createProgressController,
    required this.files,
    this.openLink = openExternally,
    super.key,
  });

  final StudentLessonCubit Function() createController;
  final LessonProgressCubit Function() createProgressController;
  final LinkOpener openLink;

  /// Opens downloaded PDFs with the device's viewer.
  final FileGateway files;

  @override
  Widget build(BuildContext context) => MultiBlocProvider(
    providers: [
      BlocProvider(create: (_) => createController()..load()),
      BlocProvider(create: (_) => createProgressController()..open()),
    ],
    child: RepositoryProvider.value(value: files, child: _LessonView(openLink: openLink)),
  );
}

class _LessonView extends StatelessWidget {
  const _LessonView({required this.openLink});

  final LinkOpener openLink;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<StudentLessonCubit>();
    final lesson = context.watch<StudentLessonCubit>().state;
    return Scaffold(
      appBar: AppBar(title: Text(lesson.value?.title ?? '')),
      body: RefreshIndicator(
        onRefresh: () => Future.wait([cubit.load(), context.read<LessonProgressCubit>().open()]),
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.pageGutter),
          children: [
            LoadableView(
              loadable: lesson,
              onRetry: cubit.load,
              builder: (value) => _Lesson(lesson: value, openLink: openLink),
            ),
          ],
        ),
      ),
    );
  }
}

class _Lesson extends StatelessWidget {
  const _Lesson({required this.lesson, required this.openLink});

  final LessonDetail lesson;
  final LinkOpener openLink;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final progress = context.watch<LessonProgressCubit>().state.value;
    final quizzes = progress?.quizzes ?? const <LessonQuiz>[];
    final notesOnly = !lesson.resources.any((resource) => resource.isRequired) && quizzes.isEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            if (progress?.status case final status?) _LessonStatusChip(status: status),
            if (lesson.estimatedMinutes case final minutes?) AppStatusChip(label: l10n.lessonMinutes(minutes)),
          ],
        ),
        if (lesson.summary.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(lesson.summary, style: textTheme.titleMedium),
        ],
        if (lesson.notes.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          SelectionArea(
            child: AppMarkdown(
              data: lesson.notes,
              onTapLink: (href) async {
                // Only https links leave the app; anything else in the notes is ignored.
                final uri = Uri.tryParse(href);
                if (uri == null || uri.scheme != 'https' || !await openLink(uri)) {
                  if (context.mounted) showMessage(context, l10n.errorLinkOpen);
                }
              },
            ),
          ),
        ],
        if (lesson.resources.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xl),
          Text(l10n.resourcesTitle, style: textTheme.titleLarge),
          const SizedBox(height: AppSpacing.xs),
          for (final resource in lesson.resources) ...[
            if (resource.type == ResourceType.video)
              VideoTile(
                resource: resource,
                progress: progress?.forResource(resource.id),
                onPlay: () => _play(context, resource, progress?.forResource(resource.id)),
              )
            else
              _ResourceTile(resource: resource, progress: progress?.forResource(resource.id), openLink: openLink),
            const SizedBox(height: AppSpacing.xs),
          ],
        ],
        if (quizzes.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xl),
          Text(l10n.lessonQuizzesTitle, style: textTheme.titleLarge),
          const SizedBox(height: AppSpacing.xxs),
          Text(l10n.lessonQuizzesHint, style: textTheme.bodyMedium),
          const SizedBox(height: AppSpacing.xs),
          for (final quiz in quizzes) ...[_LessonQuizTile(quiz: quiz), const SizedBox(height: AppSpacing.xs)],
        ],
        if (notesOnly && progress != null) ...[
          const SizedBox(height: AppSpacing.xl),
          if (progress.isCompleted)
            _DoneBanner(text: l10n.lessonCompletedMessage)
          else
            FilledButton.icon(
              onPressed: () => _markDone(context, (cubit) => cubit.completeLesson(), l10n.lessonCompletedMessage),
              icon: const Icon(Icons.check_rounded),
              label: Text(l10n.actionMarkLessonDone),
            ),
        ],
      ],
    );
  }

  /// Resumes where the student stopped (unless the video was finished), then refreshes progress on return.
  Future<void> _play(BuildContext context, LessonResource resource, ResourceProgress? watched) async {
    final progress = context.read<LessonProgressCubit>();
    final resume = watched == null || watched.isCompleted || watched.positionSeconds < 5 ? 0 : watched.positionSeconds;
    await context.push(AppRoutes.studentVideo(resource.id, startSeconds: resume));
    await progress.open();
  }
}

/// Marks something done, with haptic and spoken confirmation, or shows why it failed.
Future<void> _markDone(
  BuildContext context,
  Future<ApiFailure?> Function(LessonProgressCubit cubit) action,
  String confirmation,
) async {
  final failure = await action(context.read<LessonProgressCubit>());
  if (!context.mounted) return;
  if (failure != null) {
    showFailure(context, failure);
    return;
  }

  // Confirmation never waits on the haptic (some devices have none).
  unawaited(HapticFeedback.lightImpact());
  final completed = context.read<LessonProgressCubit>().state.value?.isCompleted ?? false;
  showMessage(context, completed ? AppLocalizations.of(context).lessonCompletedMessage : confirmation);
}

class _LessonStatusChip extends StatelessWidget {
  const _LessonStatusChip({required this.status});

  final LessonProgressStatus status;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return switch (status) {
      LessonProgressStatus.completed => AppStatusChip(label: l10n.progressCompleted, tone: StatusTone.success),
      LessonProgressStatus.inProgress => AppStatusChip(label: l10n.progressInProgress, tone: StatusTone.info),
    };
  }
}

class _DoneBanner extends StatelessWidget {
  const _DoneBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppSpacing.md),
    decoration: const BoxDecoration(color: AppColors.successSoft, borderRadius: BorderRadius.all(AppRadii.card)),
    child: Row(
      children: [
        const Icon(Icons.check_circle_rounded, color: AppColors.onSuccessSoft),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: AppColors.onSuccessSoft)),
        ),
      ],
    ),
  );
}

/// A quiz attached to the lesson: open it to take it; done once submitted (and passed, with a pass mark).
class _LessonQuizTile extends StatelessWidget {
  const _LessonQuizTile({required this.quiz});

  final LessonQuiz quiz;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final pass = quiz.passingPercent;
    return AppCard(
      onTap: () async {
        final progress = context.read<LessonProgressCubit>();
        await context.push(AppRoutes.studentQuiz(quiz.id));
        await progress.open();
      },
      child: Row(
        children: [
          Icon(quiz.isExam ? Icons.assignment_outlined : Icons.quiz_outlined, color: AppColors.primary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(quiz.title, style: textTheme.titleSmall),
                if (pass != null)
                  Text(
                    l10n.lessonQuizPassMark(pass.round()),
                    style: textTheme.bodySmall?.copyWith(color: AppColors.inkMuted),
                  ),
              ],
            ),
          ),
          quiz.isDone
              ? AppStatusChip(label: l10n.progressDone, tone: StatusTone.success)
              : AppStatusChip(label: l10n.lessonQuizToDo, tone: StatusTone.warning),
          const SizedBox(width: AppSpacing.xs),
          const Icon(Icons.chevron_right_rounded, color: AppColors.inkMuted, size: 20),
        ],
      ),
    );
  }
}

class _ResourceTile extends StatelessWidget {
  const _ResourceTile({required this.resource, required this.progress, required this.openLink});

  final LessonResource resource;
  final ResourceProgress? progress;
  final LinkOpener openLink;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final isLink = resource.type == ResourceType.link;
    final uri = isLink ? Uri.tryParse(resource.url ?? '') : null;
    final done = progress?.isCompleted ?? false;

    Future<void> open() async {
      if (!isLink) {
        await openDownloadedFile(
          context,
          files: context.read<FileGateway>(),
          fileName: resource.fileName ?? '${resource.title}.pdf',
          download: () => context.read<StudentLessonCubit>().download(resource.id),
        );
        return;
      }
      // Only https links are accepted by the API; anything else is ignored defensively.
      if (uri == null || uri.scheme != 'https' || !await openLink(uri)) {
        if (context.mounted) showMessage(context, l10n.errorLinkOpen);
      }
    }

    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: open,
            borderRadius: const BorderRadius.vertical(top: AppRadii.card),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
              child: Row(
                children: [
                  Icon(isLink ? Icons.link_rounded : Icons.picture_as_pdf_outlined, color: AppColors.primary),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(resource.title, style: textTheme.titleSmall),
                        if (uri != null)
                          Text(
                            uri.host,
                            style: textTheme.bodySmall?.copyWith(color: AppColors.inkMuted),
                            textDirection: TextDirection.ltr,
                          ),
                        // Under the title rather than beside it, so large text still fits the row.
                        if (resource.isRequired) ...[
                          const SizedBox(height: AppSpacing.xxs),
                          AppStatusChip(label: l10n.resourceRequired, tone: StatusTone.info),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Icon(
                    isLink ? Icons.open_in_new_rounded : Icons.chevron_right_rounded,
                    color: AppColors.inkMuted,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(AppSpacing.md, AppSpacing.xxs, AppSpacing.xs, AppSpacing.xxs),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child:
                  done
                      ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm, horizontal: AppSpacing.xs),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.check_circle_rounded, color: AppColors.success, size: 20),
                            const SizedBox(width: AppSpacing.xxs),
                            Text(l10n.progressDone, style: textTheme.labelLarge?.copyWith(color: AppColors.success)),
                          ],
                        ),
                      )
                      : TextButton.icon(
                        onPressed:
                            () => _markDone(context, (cubit) => cubit.completeResource(resource.id), l10n.progressDone),
                        icon: const Icon(Icons.check_rounded),
                        label: Text(l10n.actionMarkDone),
                      ),
            ),
          ),
        ],
      ),
    );
  }
}
