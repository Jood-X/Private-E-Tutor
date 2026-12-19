import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../design_system/components/app_flow_scaffold.dart';
import '../../../design_system/components/app_text_field.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../auth/controllers/form_submission.dart';
import '../../auth/views/widgets/form_errors.dart';
import '../../content/views/content_labels.dart';
import '../controllers/account_cubits.dart';
import 'account_widgets.dart';

/// "Forgot password": enter the email, then the emailed code and a new password (decision D21).
class ForgotPasswordScreen extends StatelessWidget {
  const ForgotPasswordScreen({required this.createController, super.key});

  final ForgotPasswordCubit Function() createController;

  @override
  Widget build(BuildContext context) =>
      BlocProvider(create: (_) => createController(), child: const _ForgotPasswordView());
}

class _ForgotPasswordView extends StatefulWidget {
  const _ForgotPasswordView();

  @override
  State<_ForgotPasswordView> createState() => _ForgotPasswordViewState();
}

class _ForgotPasswordViewState extends State<_ForgotPasswordView> {
  late final _email = TextEditingController(text: context.read<ForgotPasswordCubit>().state.email);
  final _code = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final cubit = context.read<ForgotPasswordCubit>();
    return BlocConsumer<ForgotPasswordCubit, ForgotPasswordState>(
      listenWhen: (before, after) => before.step != after.step,
      listener: (context, state) {
        if (state.step == ForgotStep.done) {
          showMessage(context, l10n.accountPasswordChanged);
          context.go(AppRoutes.signIn);
        }
      },
      builder: (context, state) {
        final form = state.form;
        if (state.step == ForgotStep.email) {
          return AppFlowScaffold(
            title: l10n.accountForgotTitle,
            subtitle: l10n.accountForgotSubtitle,
            primaryAction: AppPrimaryButton(
              label: l10n.accountSendCode,
              busy: form.isSubmitting,
              onPressed: () {
                FocusScope.of(context).unfocus();
                cubit.requestCode(_email.text);
              },
            ),
            children: [
              FormFailureBanner(form: form, fields: const {'email'}),
              AppTextField(
                label: l10n.fieldEmail,
                controller: _email,
                error: fieldError(l10n, form, 'email'),
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.email, AutofillHints.username],
                onSubmitted: (_) => cubit.requestCode(_email.text),
              ),
            ],
          );
        }

        return AppFlowScaffold(
          title: l10n.accountResetTitle,
          subtitle: l10n.accountCodeSentTo(state.email),
          primaryAction: AppPrimaryButton(
            label: l10n.accountSetPassword,
            busy: form.isSubmitting,
            onPressed: () => _reset(context),
          ),
          children: [
            FormFailureBanner(form: form, fields: const {'code', 'newPassword', 'password'}),
            AutofillGroup(
              child: Column(
                children: [
                  AppTextField(
                    label: l10n.accountCodeLabel,
                    helper: l10n.accountCodeHelper,
                    controller: _code,
                    error: _codeError(l10n, form),
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.oneTimeCode],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  AppTextField(
                    label: l10n.accountNewPassword,
                    helper: l10n.fieldNewPasswordHelper,
                    controller: _password,
                    // Identity's password rules report on `password`; the request validator on `newPassword`.
                    error: fieldError(l10n, form, 'newPassword') ?? fieldError(l10n, form, 'password'),
                    obscure: true,
                    showPasswordLabel: l10n.showPassword,
                    hidePasswordLabel: l10n.hidePassword,
                    textInputAction: TextInputAction.done,
                    autofillHints: const [AutofillHints.newPassword],
                    onSubmitted: (_) => _reset(context),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            ResendCodeButton(availableAt: state.resendAt, onPressed: cubit.resend),
            Center(
              child: TextButton(
                onPressed: cubit.changeEmail,
                style: TextButton.styleFrom(foregroundColor: AppColors.inkMuted),
                child: Text(l10n.accountUseAnotherEmail),
              ),
            ),
          ],
        );
      },
    );
  }

  void _reset(BuildContext context) {
    FocusScope.of(context).unfocus();
    context.read<ForgotPasswordCubit>().reset(code: _code.text, newPassword: _password.text);
  }

  /// A wrong or expired code comes back from the server as `auth.invalid_code` on the `code` field.
  String? _codeError(AppLocalizations l10n, FormSubmission form) => fieldError(l10n, form, 'code');
}
