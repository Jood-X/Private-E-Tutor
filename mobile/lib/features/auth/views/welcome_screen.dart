import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/config/branding.dart';
import '../../../design_system/tokens/app_colors.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../app_mode/controllers/app_mode_cubit.dart';

/// Entry point for signed-out users: choose a role or sign in.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;
    // Single-teacher mode (D43) has no role choice; teacher sign-up shows only when the server allows it.
    final mode = context.watch<AppModeCubit>().state;
    final singleTeacher = mode?.isSingleTeacher ?? false;
    final teacherSignupOpen = mode?.teacherSignupOpen ?? false;

    return Scaffold(
      body: SafeArea(
        // Fills the screen at normal text sizes; scrolls when large text needs more room than the screen has.
        // On wide screens (web) it stays a column in the middle.
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: AppBreakpoints.maxFormWidth),
            child: LayoutBuilder(
              builder:
                  (context, constraints) => SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: constraints.maxHeight),
                      child: IntrinsicHeight(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.pageGutter),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: IconButton(
                                  tooltip: l10n.commonSettings,
                                  icon: const Icon(Icons.settings_outlined),
                                  onPressed: () => context.push(AppRoutes.settings),
                                ),
                              ),
                              const Spacer(),
                              // Align keeps the 64x64 tile square; the stretching Column would otherwise widen it.
                              Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: Container(
                                  width: 64,
                                  height: 64,
                                  alignment: Alignment.center,
                                  decoration: const BoxDecoration(
                                    color: AppColors.primary,
                                    borderRadius: BorderRadius.all(AppRadii.card),
                                  ),
                                  child: const Icon(Icons.school_outlined, color: AppColors.onPrimary, size: 34),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.xl),
                              Text(
                                Branding.productName,
                                style: textTheme.labelLarge?.copyWith(color: AppColors.primary),
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Text(l10n.welcomeTitle, style: textTheme.displaySmall),
                              const SizedBox(height: AppSpacing.sm),
                              Text(
                                l10n.welcomeSubtitle,
                                style: textTheme.bodyLarge?.copyWith(color: AppColors.inkMuted),
                              ),
                              const Spacer(flex: 2),
                              FilledButton(
                                onPressed: () => context.push(AppRoutes.studentSignup),
                                child: Text(singleTeacher ? l10n.welcomeCreateStudentAccount : l10n.welcomeStudentCta),
                              ),
                              if (teacherSignupOpen) ...[
                                const SizedBox(height: AppSpacing.sm),
                                OutlinedButton(
                                  onPressed: () => context.push(AppRoutes.teacherSignup),
                                  child: Text(l10n.welcomeTeacherCta),
                                ),
                              ],
                              const SizedBox(height: AppSpacing.xs),
                              TextButton(
                                onPressed: () => context.push(AppRoutes.signIn),
                                child: Text(l10n.welcomeSignInCta),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
            ),
          ),
        ),
      ),
    );
  }
}
