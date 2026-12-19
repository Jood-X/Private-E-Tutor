import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/api/api_failure.dart';
import '../../../design_system/components/app_markdown.dart' show directionOf;
import '../../../design_system/components/app_state_views.dart';
import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../assignments/controllers/assignment_cubits.dart';
import '../../assignments/views/teacher_assignments_section.dart';
import '../../content/models/content_models.dart';
import '../../content/views/content_labels.dart';
import '../../performance/views/performance_widgets.dart';
import '../../quizzes/controllers/teacher_quiz_cubits.dart';
import '../../quizzes/views/teacher_quizzes_section.dart';
import '../controllers/teacher_courses_cubit.dart';
import '../models/teaching_models.dart';

/// Builds a course: units and lessons, each with its own status; publishing the course makes it discoverable.
class CourseEditorScreen extends StatelessWidget {
  const CourseEditorScreen({
    required this.createController,
    this.createQuizzesController,
    this.createAssignmentsController,
    super.key,
  });

  final CourseEditorCubit Function() createController;

  /// The course's quizzes and mock exams.
  final CourseQuizListCubit Function()? createQuizzesController;

  /// The course's assignments.
  final CourseAssignmentListCubit Function()? createAssignmentsController;

  @override
  Widget build(BuildContext context) {
    final quizzes = createQuizzesController;
    final assignments = createAssignmentsController;
    Widget view = BlocProvider(
      create: (_) => createController()..load(),
      child: _CourseEditorView(showQuizzes: quizzes != null, showAssignments: assignments != null),
    );
    if (quizzes != null) view = BlocProvider(create: (_) => quizzes()..load(), child: view);
    if (assignments != null) view = BlocProvider(create: (_) => assignments()..load(), child: view);
    return view;
  }
}

class _CourseEditorView extends StatelessWidget {
  const _CourseEditorView({required this.showQuizzes, required this.showAssignments});

  final bool showQuizzes;
  final bool showAssignments;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<CourseEditorCubit>();
    final course = context.watch<CourseEditorCubit>().state;

    return Scaffold(
      appBar: AppBar(title: Text(course.value?.title ?? '')),
      body: RefreshIndicator(
        onRefresh: () async {
          await Future.wait([
            cubit.load(),
            if (showQuizzes) context.read<CourseQuizListCubit>().load(),
            if (showAssignments) context.read<CourseAssignmentListCubit>().load(),
          ]);
        },
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.pageGutter),
          children: [
            LoadableView(loadable: course, onRetry: cubit.load, builder: (value) => _Outline(course: value)),
            if (showAssignments && course.value != null) ...[
              const SizedBox(height: AppSpacing.xl),
              const TeacherAssignmentsSection(),
            ],
            if (showQuizzes && course.value != null) ...[
              const SizedBox(height: AppSpacing.xl),
              const TeacherQuizzesSection(),
              const SizedBox(height: AppSpacing.md),
              PerformanceEntryCard(
                title: AppLocalizations.of(context).classPerformanceTitle,
                hint: AppLocalizations.of(context).classPerformanceEntryHint,
                onTap: () => context.push(AppRoutes.classPerformance(course.value!.id)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Outline extends StatelessWidget {
  const _Outline({required this.course});

  final TeacherCourse course;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final cubit = context.read<CourseEditorCubit>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text('${course.subjectName} · ${course.gradeLevelName}', style: textTheme.bodyMedium)),
            contentStatusChip(l10n, course.status),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        _DetailsCard(course: course),
        const SizedBox(height: AppSpacing.md),
        if (course.status != ContentStatus.published) ...[
          _Banner(text: l10n.courseDraftHint),
          const SizedBox(height: AppSpacing.sm),
          FilledButton(
            onPressed: () => _run(context, cubit.setCourseStatus(ContentStatus.published)),
            child: Text(l10n.publishCourse),
          ),
        ] else
          OutlinedButton(
            onPressed: () => _run(context, cubit.setCourseStatus(ContentStatus.archived)),
            child: Text(l10n.actionArchive),
          ),
        const SizedBox(height: AppSpacing.xl),
        // Side by side when they fit; "Add unit" moves under the heading with large text.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.xs,
          children: [
            Text(l10n.editorUnits, style: textTheme.titleLarge),
            TextButton.icon(
              onPressed: () async {
                final title = await askForText(
                  context,
                  title: l10n.addUnit,
                  label: l10n.fieldUnitTitle,
                  confirmLabel: l10n.actionAdd,
                );
                if (title != null && context.mounted) await _run(context, cubit.addUnit(title));
              },
              icon: const Icon(Icons.add_rounded),
              label: Text(l10n.addUnit),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        if (course.units.isEmpty) AppEmptyState(message: l10n.editorEmptyUnits, icon: Icons.view_agenda_outlined),
        for (final (index, unit) in course.units.indexed) ...[
          _UnitCard(unit: unit, isFirst: index == 0, isLast: index == course.units.length - 1),
          const SizedBox(height: AppSpacing.sm),
        ],
      ],
    );
  }
}

class _UnitCard extends StatelessWidget {
  const _UnitCard({required this.unit, required this.isFirst, required this.isLast});

  final TeacherUnit unit;
  final bool isFirst;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final cubit = context.read<CourseEditorCubit>();

    return AppCard(
      padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.xs, AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(unit.title, style: textTheme.titleMedium)),
              contentStatusChip(l10n, unit.status),
              _StatusMenu(
                status: unit.status,
                onChange: (status) => _run(context, cubit.setUnitStatus(unit.id, status)),
                onEdit: () async {
                  final edited = await showDialog<({String title, String description})>(
                    context: context,
                    builder: (_) => _UnitDialog(unit: unit),
                  );
                  if (edited != null && context.mounted) {
                    await _run(
                      context,
                      cubit.updateUnit(unit.id, title: edited.title, description: edited.description),
                    );
                  }
                },
                onMoveUp: isFirst ? null : () => _run(context, cubit.shiftUnit(unit.id, -1)),
                onMoveDown: isLast ? null : () => _run(context, cubit.shiftUnit(unit.id, 1)),
                onDelete:
                    unit.status == ContentStatus.draft
                        ? () async {
                          if (await confirm(
                                context,
                                message: l10n.confirmDelete(unit.title),
                                confirmLabel: l10n.actionDelete,
                              ) &&
                              context.mounted) {
                            await _run(context, cubit.deleteUnit(unit.id));
                          }
                        }
                        : null,
              ),
            ],
          ),
          if (unit.description.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: AppSpacing.sm, bottom: AppSpacing.xs),
              child: Text(
                unit.description,
                textDirection: directionOf(unit.description),
                style: textTheme.bodyMedium?.copyWith(color: AppColors.inkMuted),
              ),
            ),
          if (unit.lessons.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Text(l10n.editorNoLessons, style: textTheme.bodyMedium),
            ),
          for (final (index, lesson) in unit.lessons.indexed)
            _LessonRow(lesson: lesson, isFirst: index == 0, isLast: index == unit.lessons.length - 1),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () async {
                final title = await askForText(
                  context,
                  title: l10n.addLesson,
                  label: l10n.fieldLessonTitle,
                  confirmLabel: l10n.actionAdd,
                );
                if (title != null && context.mounted) await _run(context, cubit.addLesson(unit.id, title));
              },
              icon: const Icon(Icons.add_rounded),
              label: Text(l10n.addLesson),
            ),
          ),
        ],
      ),
    );
  }
}

class _LessonRow extends StatelessWidget {
  const _LessonRow({required this.lesson, required this.isFirst, required this.isLast});

  final TeacherLesson lesson;
  final bool isFirst;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cubit = context.read<CourseEditorCubit>();
    return InkWell(
      onTap: () async {
        await context.push(AppRoutes.lessonEditor(lesson.id));
        await cubit.load();
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSizes.minTouchTarget),
        child: Row(
          children: [
            const Icon(Icons.play_lesson_outlined, size: 20, color: AppColors.inkMuted),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: Text(lesson.title, style: Theme.of(context).textTheme.bodyLarge)),
            if (lesson.status != ContentStatus.published) contentStatusChip(l10n, lesson.status),
            _StatusMenu(
              status: lesson.status,
              onChange: (status) => _run(context, cubit.setLessonStatus(lesson.id, status)),
              onMoveUp: isFirst ? null : () => _run(context, cubit.shiftLesson(lesson.id, -1)),
              onMoveDown: isLast ? null : () => _run(context, cubit.shiftLesson(lesson.id, 1)),
              onDelete:
                  lesson.status == ContentStatus.draft
                      ? () async {
                        if (await confirm(
                              context,
                              message: l10n.confirmDelete(lesson.title),
                              confirmLabel: l10n.actionDelete,
                            ) &&
                            context.mounted) {
                          await _run(context, cubit.deleteLesson(lesson.id));
                        }
                      }
                      : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// Overflow menu: edit, move up/down, the status actions that make sense for [status], and delete for drafts.
class _StatusMenu extends StatelessWidget {
  const _StatusMenu({
    required this.status,
    required this.onChange,
    this.onDelete,
    this.onEdit,
    this.onMoveUp,
    this.onMoveDown,
  });

  final ContentStatus status;
  final void Function(ContentStatus) onChange;
  final VoidCallback? onDelete;
  final VoidCallback? onEdit;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PopupMenuButton<VoidCallback>(
      tooltip: MaterialLocalizations.of(context).showMenuTooltip,
      onSelected: (action) => action(),
      itemBuilder:
          (_) => [
            if (onEdit case final edit?) PopupMenuItem(value: edit, child: Text(l10n.actionEdit)),
            if (onMoveUp case final up?) PopupMenuItem(value: up, child: Text(l10n.actionMoveUp)),
            if (onMoveDown case final down?) PopupMenuItem(value: down, child: Text(l10n.actionMoveDown)),
            if (status != ContentStatus.published)
              PopupMenuItem(value: () => onChange(ContentStatus.published), child: Text(l10n.actionPublish)),
            if (status == ContentStatus.published)
              PopupMenuItem(value: () => onChange(ContentStatus.draft), child: Text(l10n.actionUnpublish)),
            if (status == ContentStatus.published)
              PopupMenuItem(value: () => onChange(ContentStatus.archived), child: Text(l10n.actionArchive)),
            if (onDelete != null)
              PopupMenuItem(
                value: onDelete,
                child: Text(l10n.actionDelete, style: const TextStyle(color: AppColors.error)),
              ),
          ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => AppCard(
    child: Row(
      children: [
        const Icon(Icons.visibility_off_outlined, color: AppColors.inkMuted),
        const SizedBox(width: AppSpacing.sm),
        Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium)),
      ],
    ),
  );
}

/// The course's title, description and teaching language, with an edit action.
class _DetailsCard extends StatelessWidget {
  const _DetailsCard({required this.course});

  final TeacherCourse course;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final language = course.contentLanguage == 'en' ? l10n.languageEnglish : l10n.languageArabic;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(l10n.courseDetailsTitle, style: textTheme.titleMedium)),
              TextButton.icon(
                style: TextButton.styleFrom(minimumSize: const Size(88, AppSizes.minTouchTarget)),
                onPressed: () async {
                  final edit = await showDialog<CourseDetailsEdit>(
                    context: context,
                    builder: (_) => _CourseDetailsDialog(course: course),
                  );
                  if (edit != null && context.mounted) {
                    await _run(context, context.read<CourseEditorCubit>().updateDetails(edit));
                  }
                },
                icon: const Icon(Icons.edit_outlined),
                label: Text(l10n.actionEdit),
              ),
            ],
          ),
          Text(
            course.description.isEmpty ? l10n.courseNoDescription : course.description,
            textDirection: course.description.isEmpty ? null : directionOf(course.description),
            style: textTheme.bodyMedium,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(l10n.courseTaughtIn(language), style: textTheme.bodySmall?.copyWith(color: AppColors.inkMuted)),
        ],
      ),
    );
  }
}

class _CourseDetailsDialog extends StatefulWidget {
  const _CourseDetailsDialog({required this.course});

  final TeacherCourse course;

  @override
  State<_CourseDetailsDialog> createState() => _CourseDetailsDialogState();
}

class _CourseDetailsDialogState extends State<_CourseDetailsDialog> {
  late final _title = TextEditingController(text: widget.course.title);
  late final _description = TextEditingController(text: widget.course.description);
  late String _language = widget.course.contentLanguage;

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.courseDetailsTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(controller: _title, decoration: InputDecoration(labelText: l10n.fieldCourseTitle)),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: _description,
              minLines: 3,
              maxLines: 8,
              maxLength: 4000,
              keyboardType: TextInputType.multiline,
              decoration: InputDecoration(labelText: l10n.fieldDescription),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(l10n.fieldContentLanguage, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: AppSpacing.xs),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'ar', label: Text(l10n.languageArabic)),
                ButtonSegment(value: 'en', label: Text(l10n.languageEnglish)),
              ],
              selected: {_language},
              onSelectionChanged: (value) => setState(() => _language = value.first),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.actionCancel)),
        FilledButton(
          style: dialogActionStyle,
          onPressed: () {
            if (_title.text.trim().isEmpty) return;
            Navigator.pop(
              context,
              CourseDetailsEdit(title: _title.text, description: _description.text, contentLanguage: _language),
            );
          },
          child: Text(l10n.actionSave),
        ),
      ],
    );
  }
}

class _UnitDialog extends StatefulWidget {
  const _UnitDialog({required this.unit});

  final TeacherUnit unit;

  @override
  State<_UnitDialog> createState() => _UnitDialogState();
}

class _UnitDialogState extends State<_UnitDialog> {
  late final _title = TextEditingController(text: widget.unit.title);
  late final _description = TextEditingController(text: widget.unit.description);

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.editUnit),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _title, decoration: InputDecoration(labelText: l10n.fieldUnitTitle)),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: _description,
              minLines: 2,
              maxLines: 6,
              maxLength: 2000,
              keyboardType: TextInputType.multiline,
              decoration: InputDecoration(labelText: l10n.fieldDescription),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.actionCancel)),
        FilledButton(
          style: dialogActionStyle,
          onPressed: () {
            if (_title.text.trim().isEmpty) return;
            Navigator.pop(context, (title: _title.text.trim(), description: _description.text.trim()));
          },
          child: Text(l10n.actionSave),
        ),
      ],
    );
  }
}

/// Runs an editor action and shows its failure, if any.
Future<void> _run(BuildContext context, Future<ApiFailure?> action) async {
  final failure = await action;
  if (failure != null && context.mounted) showFailure(context, failure);
}
