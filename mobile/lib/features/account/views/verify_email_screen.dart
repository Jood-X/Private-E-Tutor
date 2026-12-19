import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../design_system/components/app_flow_scaffold.dart';
import '../../../design_system/components/app_text_field.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../auth/controllers/session_cubit.dart';
import '../../auth/views/widgets/form_errors.dart';
import '../../content/views/content_labels.dart';
import '../controllers/account_cubits.dart';
import 'account_widgets.dart';

/// Enter the code emailed at sign-up. The first code was sent at registration, so the countdown only
/// starts once the user asks for a new one.
class VerifyEmailScreen extends StatelessWidget {
  const VerifyEmailScreen({required this.createController, super.key});

  final VerifyEmailCubit Function() createController;

  @override
  Widget build(BuildContext context) =>
      BlocProvider(create: (_) => createController(), child: const _VerifyEmailView());
}

class _VerifyEmailView extends StatefulWidget {
  const _VerifyEmailView();

  @override
  State<_VerifyEmailView> createState() => _VerifyEmailViewState();
}

class _VerifyEmailViewState extends State<_VerifyEmailView> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _verify() {
    FocusScope.of(context).unfocus();
    context.read<VerifyEmailCubit>().verify(_code.text);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final email = context.select((SessionCubit session) => session.state.user?.email) ?? '';
    return BlocConsumer<VerifyEmailCubit, VerifyEmailState>(
      listenWhen: (before, after) => !before.verified && after.verified,
      listener: (context, state) {
        showMessage(context, l10n.accountEmailVerified);
        context.pop();
      },
      builder: (context, state) {
        final form = state.form;
        return AppFlowScaffold(
          title: l10n.accountVerifyTitle,
          subtitle: l10n.accountVerifySentTo(email),
          primaryAction: AppPrimaryButton(label: l10n.accountVerifySubmit, busy: form.isSubmitting, onPressed: _verify),
          children: [
            FormFailureBanner(form: form, fields: const {'code'}),
            AppTextField(
              label: l10n.accountCodeLabel,
              helper: l10n.accountCodeHelper,
              controller: _code,
              error: fieldError(l10n, form, 'code'),
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.oneTimeCode],
              onSubmitted: (_) => _verify(),
            ),
            const SizedBox(height: AppSpacing.md),
            ResendCodeButton(availableAt: state.resendAt, onPressed: context.read<VerifyEmailCubit>().resend),
          ],
        );
      },
    );
  }
}
