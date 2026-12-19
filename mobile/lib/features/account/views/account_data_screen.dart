import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/api/api_result.dart';
import '../../../design_system/components/app_status_chip.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../assignments/data/file_gateway.dart';
import '../../auth/controllers/session_cubit.dart';
import '../../auth/models/app_user.dart';
import '../../content/views/content_labels.dart';
import '../controllers/account_cubits.dart';

/// "Your data and account": the guardian's consent (under 18), download my data, and delete my account (D38).
class AccountDataScreen extends StatelessWidget {
  const AccountDataScreen({required this.createController, required this.files, super.key});

  final AccountDataCubit Function() createController;
  final FileGateway files;

  @override
  Widget build(BuildContext context) =>
      BlocProvider(create: (_) => createController(), child: _AccountDataView(files: files));
}

class _AccountDataView extends StatelessWidget {
  const _AccountDataView({required this.files});

  final FileGateway files;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final user = context.select((SessionCubit session) => session.state.user);
    final busy = context.select((AccountDataCubit cubit) => cubit.state.busy);
    if (user == null) return const SizedBox.shrink();
    return Scaffold(
      appBar: AppBar(title: Text(l10n.accountDataTitle)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.pageGutter),
        children: [
          if (user.guardianConsent != GuardianConsent.notRequired) ...[
            _GuardianCard(user: user),
            const SizedBox(height: AppSpacing.lg),
          ],
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.accountExportTitle, style: textTheme.titleMedium),
                const SizedBox(height: AppSpacing.xxs),
                Text(l10n.accountExportHint, style: textTheme.bodyMedium),
                const SizedBox(height: AppSpacing.sm),
                OutlinedButton.icon(
                  onPressed: busy ? null : () => _export(context),
                  icon: const Icon(Icons.download_rounded),
                  label: Text(l10n.accountExportAction),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.accountDeleteTitle, style: textTheme.titleMedium),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  user.role == UserRole.teacher ? l10n.accountDeleteHintTeacher : l10n.accountDeleteHintStudent,
                  style: textTheme.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.sm),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.error,
                    side: const BorderSide(color: AppColors.error, width: 1.5),
                  ),
                  onPressed: busy ? null : () => _delete(context),
                  icon: const Icon(Icons.delete_forever_outlined),
                  label: Text(l10n.accountDeleteAction),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _export(BuildContext context) async {
    final result = await context.read<AccountDataCubit>().export();
    if (!context.mounted) return;
    switch (result) {
      case ApiSuccess(:final value):
        final saved = await files.save('etutor-my-data.json', utf8.encode(value));
        if (saved && context.mounted) showMessage(context, AppLocalizations.of(context).accountExportSaved);
      case ApiError(:final failure):
        showFailure(context, failure);
    }
  }

  Future<void> _delete(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final cubit = context.read<AccountDataCubit>();
    final password = await showDialog<String>(context: context, builder: (_) => const _DeleteDialog());
    if (password == null || !context.mounted) return;
    final failure = await cubit.delete(password);
    if (!context.mounted) return;
    if (failure != null) {
      showFailure(context, failure);
    } else {
      showMessage(context, l10n.accountDeleted);
    }
  }
}

class _GuardianCard extends StatefulWidget {
  const _GuardianCard({required this.user});

  final AppUser user;

  @override
  State<_GuardianCard> createState() => _GuardianCardState();
}

class _GuardianCardState extends State<_GuardianCard> {
  late final _email = TextEditingController(text: widget.user.guardianEmail);

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    final cubit = context.read<AccountDataCubit>();
    final given = widget.user.guardianConsent == GuardianConsent.given;
    final sent = context.select((AccountDataCubit cubit) => cubit.state.consentSent);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(l10n.guardianTitle, style: textTheme.titleMedium)),
              given
                  ? AppStatusChip(label: l10n.guardianGiven, tone: StatusTone.success)
                  : AppStatusChip(label: l10n.guardianPending, tone: StatusTone.warning),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(given ? l10n.guardianGivenHint : l10n.guardianPendingHint, style: textTheme.bodyMedium),
          if (!given) ...[
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: l10n.guardianEmail),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (sent > 0)
              Semantics(
                liveRegion: true,
                child: Text(l10n.guardianSent, style: textTheme.bodyMedium?.copyWith(color: AppColors.onSuccessSoft)),
              ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton.tonal(
                onPressed: () async {
                  final failure = await cubit.requestConsent(_email.text);
                  if (failure != null && context.mounted) showFailure(context, failure);
                },
                child: Text(l10n.guardianSend),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _DeleteDialog extends StatefulWidget {
  const _DeleteDialog();

  @override
  State<_DeleteDialog> createState() => _DeleteDialogState();
}

class _DeleteDialogState extends State<_DeleteDialog> {
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.accountDeleteConfirmTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l10n.accountDeleteConfirmBody),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _password,
            obscureText: true,
            autofillHints: const [AutofillHints.password],
            decoration: InputDecoration(labelText: l10n.fieldPassword),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l10n.actionCancel)),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.error,
            minimumSize: const Size(88, AppSizes.minTouchTarget),
          ),
          onPressed: () {
            if (_password.text.isEmpty) return;
            Navigator.pop(context, _password.text);
          },
          child: Text(l10n.accountDeleteAction),
        ),
      ],
    );
  }
}
