import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/api/api_failure.dart';
import '../../../design_system/components/app_state_views.dart';
import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../content/views/content_labels.dart';
import '../controllers/teacher_quiz_cubits.dart';
import '../models/quiz_models.dart';

/// The course's question topics: add, rename and delete (deleting keeps the questions, without a topic).
class TopicsScreen extends StatelessWidget {
  const TopicsScreen({required this.createController, super.key});

  final TopicsCubit Function() createController;

  @override
  Widget build(BuildContext context) =>
      BlocProvider(create: (_) => createController()..load(), child: const _TopicsView());
}

class _TopicsView extends StatelessWidget {
  const _TopicsView();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cubit = context.read<TopicsCubit>();
    final topics = context.watch<TopicsCubit>().state;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.topicsTitle)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final name = await askForText(
            context,
            title: l10n.topicNew,
            label: l10n.fieldTopicName,
            confirmLabel: l10n.actionAdd,
          );
          if (name != null && context.mounted) await _run(context, cubit.create(name));
        },
        icon: const Icon(Icons.add_rounded),
        label: Text(l10n.topicNew),
      ),
      body: RefreshIndicator(
        onRefresh: cubit.load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSpacing.pageGutter, AppSpacing.md, AppSpacing.pageGutter, 96),
          children: [
            Text(l10n.topicsHint, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: AppSpacing.md),
            LoadableView(
              loadable: topics,
              onRetry: cubit.load,
              builder:
                  (items) =>
                      items.isEmpty
                          ? AppEmptyState(message: l10n.topicsEmpty, icon: Icons.sell_outlined)
                          : Column(
                            children: [
                              for (final topic in items) ...[
                                _TopicRow(topic: topic),
                                const SizedBox(height: AppSpacing.xs),
                              ],
                            ],
                          ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopicRow extends StatelessWidget {
  const _TopicRow({required this.topic});

  final Topic topic;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cubit = context.read<TopicsCubit>();
    return AppCard(
      padding: const EdgeInsetsDirectional.fromSTEB(AppSpacing.md, AppSpacing.xs, AppSpacing.xs, AppSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(topic.name, style: Theme.of(context).textTheme.titleMedium),
                Text(l10n.topicQuestionCount(topic.questionCount), style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          PopupMenuButton<VoidCallback>(
            tooltip: MaterialLocalizations.of(context).showMenuTooltip,
            onSelected: (action) => action(),
            itemBuilder:
                (_) => [
                  PopupMenuItem(
                    value: () async {
                      final name = await askForText(
                        context,
                        title: l10n.topicRename,
                        label: l10n.fieldTopicName,
                        confirmLabel: l10n.actionSave,
                        initial: topic.name,
                      );
                      if (name != null && name.trim() != topic.name && context.mounted) {
                        await _run(context, cubit.rename(topic.id, name));
                      }
                    },
                    child: Text(l10n.topicRename),
                  ),
                  PopupMenuItem(
                    value: () async {
                      if (await confirm(
                            context,
                            message: l10n.topicDeleteConfirm(topic.name),
                            confirmLabel: l10n.actionDelete,
                          ) &&
                          context.mounted) {
                        await _run(context, cubit.delete(topic.id));
                      }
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

Future<void> _run(BuildContext context, Future<ApiFailure?> action) async {
  final failure = await action;
  if (failure != null && context.mounted) showFailure(context, failure);
}
