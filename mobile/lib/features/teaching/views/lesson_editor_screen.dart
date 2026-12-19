import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/api/api_failure.dart';
import '../../../core/errors/failure_messages.dart';
import '../../../design_system/components/app_flow_scaffold.dart';
import '../../../design_system/components/app_markdown.dart';
import '../../../design_system/components/app_state_views.dart';
import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/components/app_text_field.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../assignments/data/file_gateway.dart';
import '../../assignments/views/assignment_widgets.dart' show openDownloadedFile;
import '../../content/models/content_models.dart';
import '../../content/views/content_labels.dart';
import '../controllers/teacher_courses_cubit.dart';
import '../models/teaching_models.dart';

class LessonEditorScreen extends StatelessWidget {
  const LessonEditorScreen({required this.createController, required this.files, super.key});

  final LessonEditorCubit Function() createController;

  /// Picks PDFs to upload and opens uploaded ones.
  final FileGateway files;

  @override
  Widget build(BuildContext context) => RepositoryProvider.value(
    value: files,
    child: BlocProvider(create: (_) => createController()..load(), child: const _LessonEditorView()),
  );
}

class _LessonEditorView extends StatelessWidget {
  const _LessonEditorView();

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<LessonEditorCubit>();
    final lesson = context.select((LessonEditorCubit cubit) => cubit.state);
    final value = lesson.value;
    if (value == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Padding(
          padding: const EdgeInsets.all(AppSpacing.pageGutter),
          child: LoadableView(loadable: lesson, onRetry: cubit.load, builder: (_) => const SizedBox.shrink()),
        ),
      );
    }
    // Keyed by lesson ID so the form fields initialize once with the loaded values.
    return _LessonForm(key: ValueKey(value.id), lesson: value);
  }
}

class _LessonForm extends StatefulWidget {
  const _LessonForm({required this.lesson, super.key});

  final LessonDetail lesson;

  @override
  State<_LessonForm> createState() => _LessonFormState();
}

class _LessonFormState extends State<_LessonForm> {
  late final _title = TextEditingController(text: widget.lesson.title);
  late final _summary = TextEditingController(text: widget.lesson.summary);
  late final _notes = TextEditingController(text: widget.lesson.notes);
  late final _minutes = TextEditingController(text: widget.lesson.estimatedMinutes?.toString() ?? '');
  bool _saving = false;
  bool _previewNotes = false;

  @override
  void dispose() {
    for (final controller in [_title, _summary, _notes, _minutes]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context);
    setState(() => _saving = true);
    final failure = await context.read<LessonEditorCubit>().save(
      LessonEdit(
        title: _title.text,
        summary: _summary.text,
        notes: _notes.text,
        estimatedMinutes: int.tryParse(_minutes.text.trim()),
      ),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    failure == null ? showMessage(context, l10n.savedMessage) : showFailure(context, failure);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final resources = context.select(
      (LessonEditorCubit cubit) => cubit.state.value?.resources ?? const <LessonResource>[],
    );

    return AppFlowScaffold(
      title: l10n.lessonEditorTitle,
      primaryAction: AppPrimaryButton(label: l10n.actionSave, busy: _saving, onPressed: _save),
      children: [
        AppTextField(label: l10n.fieldLessonTitle, controller: _title, textInputAction: TextInputAction.next),
        const SizedBox(height: AppSpacing.lg),
        AppTextField(label: l10n.fieldSummary, controller: _summary, textInputAction: TextInputAction.next),
        const SizedBox(height: AppSpacing.lg),
        AppTextField(label: l10n.fieldMinutes, controller: _minutes, keyboardType: TextInputType.number),
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            Expanded(child: Text(l10n.fieldNotes, style: textTheme.titleSmall)),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: false, label: Text(l10n.notesWrite)),
                ButtonSegment(value: true, label: Text(l10n.notesPreview)),
              ],
              selected: {_previewNotes},
              onSelectionChanged: (value) => setState(() => _previewNotes = value.first),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        if (_previewNotes)
          AppCard(
            child:
                _notes.text.trim().isEmpty
                    ? Text(l10n.notesPreviewEmpty, style: textTheme.bodyMedium)
                    : AppMarkdown(data: _notes.text, onTapLink: (_) {}),
          )
        else ...[
          // The field follows the direction of what is typed (English notes in the Arabic app and vice versa).
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _notes,
            builder:
                (_, value, _) => TextField(
                  controller: _notes,
                  minLines: 6,
                  maxLines: null,
                  keyboardType: TextInputType.multiline,
                  textDirection: directionOf(value.text),
                ),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(l10n.notesFormattingHelp, style: textTheme.bodySmall?.copyWith(color: AppColors.inkMuted)),
        ],
        const SizedBox(height: AppSpacing.xl),
        Semantics(header: true, child: Text(l10n.resourcesTitle, style: textTheme.titleLarge)),
        // Two actions wrap onto a second line on narrow screens or with longer Arabic labels.
        Wrap(
          spacing: AppSpacing.xs,
          children: [
            TextButton.icon(
              onPressed: _addVideo,
              icon: const Icon(Icons.smart_display_outlined),
              label: Text(l10n.addVideo),
            ),
            TextButton.icon(onPressed: _addLink, icon: const Icon(Icons.add_link_rounded), label: Text(l10n.addLink)),
            TextButton.icon(
              onPressed: _addPdf,
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: Text(l10n.addPdf),
            ),
          ],
        ),
        if (resources.isEmpty) AppEmptyState(message: l10n.resourcesEmpty, icon: Icons.attach_file_rounded),
        for (final (index, resource) in resources.indexed)
          _ResourceRow(resource: resource, isFirst: index == 0, isLast: index == resources.length - 1),
      ],
    );
  }

  /// Picks a PDF, asks for its title, then uploads it with visible progress.
  Future<void> _addPdf() async {
    final cubit = context.read<LessonEditorCubit>();
    final file = await context.read<FileGateway>().pick(extensions: const ['pdf']);
    if (file == null || !mounted) return;
    final details = await showDialog<({String title, bool isRequired})>(
      context: context,
      builder: (_) => _PdfDialog(fileName: file.name),
    );
    if (details == null || !mounted) return;
    final progress = ValueNotifier<double>(0);
    unawaited(
      showDialog<void>(context: context, barrierDismissible: false, builder: (_) => _UploadDialog(progress: progress)),
    );
    final failure = await cubit.addDocument(
      title: details.title,
      isRequired: details.isRequired,
      file: file,
      onProgress: (value) => progress.value = value,
    );
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    progress.dispose();
    if (failure != null) showFailure(context, failure);
  }

  Future<void> _addVideo() async {
    final cubit = context.read<LessonEditorCubit>();
    await showDialog<void>(
      context: context,
      builder: (_) => _VideoDialog(submit: (url, title) => cubit.addVideo(url: url, title: title)),
    );
  }

  Future<void> _addLink() async {
    final link = await showDialog<({String title, String url})>(context: context, builder: (_) => const _LinkDialog());
    if (link == null || !mounted) return;
    final failure = await context.read<LessonEditorCubit>().addLink(title: link.title, url: link.url);
    if (failure != null && mounted) showFailure(context, failure);
  }
}

/// Adds a YouTube video. The dialog sends the request itself and stays open while the server checks the video, so
/// the provider's answer (not found, embedding off, offline) appears right under the link field.
class _VideoDialog extends StatefulWidget {
  const _VideoDialog({required this.submit});

  final Future<ApiFailure?> Function(String url, String? title) submit;

  @override
  State<_VideoDialog> createState() => _VideoDialogState();
}

class _VideoDialogState extends State<_VideoDialog> {
  final _url = TextEditingController();
  final _title = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    _title.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (_url.text.trim().isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final failure = await widget.submit(_url.text, _title.text);
    if (!mounted) return;
    if (failure == null) {
      Navigator.pop(context);
      return;
    }
    final message = failure.localizedMessage(AppLocalizations.of(context));
    setState(() {
      _busy = false;
      _error = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.addVideo),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _url,
              autofocus: true,
              enabled: !_busy,
              keyboardType: TextInputType.url,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(
                labelText: l10n.fieldVideoLink,
                hintText: 'https://youtu.be/…',
                hintTextDirection: TextDirection.ltr,
                helperText: _error == null ? l10n.videoLinkHelp : null,
                helperMaxLines: 3,
                errorText: _error,
                errorMaxLines: 4,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: _title,
              enabled: !_busy,
              decoration: InputDecoration(labelText: l10n.fieldVideoTitleOptional),
            ),
            if (_busy) ...[
              const SizedBox(height: AppSpacing.md),
              Semantics(
                liveRegion: true,
                child: Row(
                  children: [
                    const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: Text(l10n.checkingVideo)),
                  ],
                ),
              ),
            ],
            // Announce provider errors to screen readers as they appear.
            if (_error case final error?) Semantics(liveRegion: true, label: error, child: const SizedBox.shrink()),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(l10n.actionCancel)),
        FilledButton(style: dialogActionStyle, onPressed: _busy ? null : _add, child: Text(l10n.actionAdd)),
      ],
    );
  }
}

/// Title (prefilled from the file name) and whether students must open the PDF to finish the lesson.
class _PdfDialog extends StatefulWidget {
  const _PdfDialog({required this.fileName});

  final String fileName;

  @override
  State<_PdfDialog> createState() => _PdfDialogState();
}

class _PdfDialogState extends State<_PdfDialog> {
  late final _title = TextEditingController(
    text: widget.fileName.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), ''),
  );
  bool _required = true;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.addPdf),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _title,
            autofocus: true,
            decoration: InputDecoration(labelText: l10n.fieldDocumentTitle),
          ),
          const SizedBox(height: AppSpacing.sm),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _required,
            onChanged: (value) => setState(() => _required = value ?? false),
            title: Text(l10n.documentRequired),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.actionCancel)),
        FilledButton(
          style: dialogActionStyle,
          onPressed: () {
            if (_title.text.trim().isEmpty) return;
            Navigator.pop(context, (title: _title.text.trim(), isRequired: _required));
          },
          child: Text(l10n.actionUpload),
        ),
      ],
    );
  }
}

/// Upload progress (and the server's malware check, which follows the last byte).
class _UploadDialog extends StatelessWidget {
  const _UploadDialog({required this.progress});

  final ValueNotifier<double> progress;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PopScope(
      canPop: false,
      child: AlertDialog(
        content: ValueListenableBuilder<double>(
          valueListenable: progress,
          builder: (context, value, _) {
            final percent = (value * 100).round();
            final label = value >= 1 ? l10n.uploadChecking : l10n.uploadProgress(percent);
            return Semantics(
              liveRegion: true,
              label: label,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ExcludeSemantics(child: Text(label)),
                  const SizedBox(height: AppSpacing.sm),
                  LinearProgressIndicator(value: value >= 1 ? null : value),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Asks for a link's title and https address in one dialog.
class _LinkDialog extends StatefulWidget {
  const _LinkDialog();

  @override
  State<_LinkDialog> createState() => _LinkDialogState();
}

class _LinkDialogState extends State<_LinkDialog> {
  final _title = TextEditingController();
  final _url = TextEditingController(text: 'https://');

  @override
  void dispose() {
    _title.dispose();
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.addLink),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(controller: _title, autofocus: true, decoration: InputDecoration(labelText: l10n.fieldLinkTitle)),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: l10n.fieldUrl),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.actionCancel)),
        FilledButton(
          style: dialogActionStyle,
          onPressed: () {
            if (_title.text.trim().isEmpty) return;
            Navigator.pop(context, (title: _title.text.trim(), url: _url.text.trim()));
          },
          child: Text(l10n.actionAdd),
        ),
      ],
    );
  }
}

class _ResourceRow extends StatelessWidget {
  const _ResourceRow({required this.resource, required this.isFirst, required this.isLast});

  final LessonResource resource;
  final bool isFirst;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final (icon, subtitle) = switch (resource.type) {
      ResourceType.link => (Icons.link_rounded, resource.url ?? ''),
      ResourceType.document => (Icons.picture_as_pdf_outlined, resource.fileName ?? l10n.resourceDocument),
      ResourceType.video => (
        Icons.smart_display_outlined,
        switch (resource.video) {
          VideoInfo(isAvailable: false) => l10n.videoUnavailableTile,
          VideoInfo(:final durationSeconds?) => formatDuration(durationSeconds),
          _ => 'YouTube',
        },
      ),
    };
    final cubit = context.read<LessonEditorCubit>();
    Future<void> run(Future<ApiFailure?> action) async {
      final failure = await action;
      if (failure != null && context.mounted) showFailure(context, failure);
    }

    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap:
          resource.type == ResourceType.document
              ? () => openDownloadedFile(
                context,
                files: context.read<FileGateway>(),
                fileName: resource.fileName ?? '${resource.title}.pdf',
                download: () => cubit.download(resource.id),
              )
              : null,
      leading: Icon(icon, color: AppColors.primary),
      title: Text(resource.title),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textDirection: resource.type == ResourceType.link ? TextDirection.ltr : null,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (resource.isRequired) AppStatusChip(label: l10n.resourceRequired, tone: StatusTone.info),
          PopupMenuButton<VoidCallback>(
            tooltip: MaterialLocalizations.of(context).showMenuTooltip,
            onSelected: (action) => action(),
            itemBuilder:
                (_) => [
                  if (!isFirst)
                    PopupMenuItem(
                      value: () => run(cubit.shiftResource(resource.id, -1)),
                      child: Text(l10n.actionMoveUp),
                    ),
                  if (!isLast)
                    PopupMenuItem(
                      value: () => run(cubit.shiftResource(resource.id, 1)),
                      child: Text(l10n.actionMoveDown),
                    ),
                  PopupMenuItem(
                    value: () async {
                      if (!await confirm(
                            context,
                            message: l10n.confirmDelete(resource.title),
                            confirmLabel: l10n.actionDelete,
                          ) ||
                          !context.mounted) {
                        return;
                      }
                      await run(cubit.deleteResource(resource.id));
                    },
                    child: Text(l10n.actionDelete, style: const TextStyle(color: AppColors.error)),
                  ),
                ],
          ),
        ],
      ),
    );
  }
}
