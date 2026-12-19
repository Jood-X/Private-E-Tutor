import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../design_system/components/app_state_views.dart';
import '../../../design_system/tokens/app_dimensions.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../auth/controllers/student_signup_cubit.dart';
import '../../onboarding/models/catalog_models.dart';
import '../models/app_mode.dart';

/// Single-teacher mode, before the operator has created the teacher's account: nothing to show yet (D43).
class CoursesComingSoonScreen extends StatelessWidget {
  const CoursesComingSoonScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.navCourses)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.pageGutter),
        children: [AppEmptyState(message: l10n.coursesComingSoon, icon: Icons.menu_book_outlined)],
      ),
    );
  }
}

/// Single-teacher mode starts student sign-up at the grade step: the country and curriculum are already set (D43).
class SingleTeacherSignupStart extends StatefulWidget {
  const SingleTeacherSignupStart({required this.plan, required this.child, super.key});

  final SingleTeacherPlan plan;
  final Widget child;

  @override
  State<SingleTeacherSignupStart> createState() => _SingleTeacherSignupStartState();
}

class _SingleTeacherSignupStartState extends State<SingleTeacherSignupStart> {
  @override
  void initState() {
    super.initState();
    final plan = widget.plan;
    context.read<StudentSignupCubit>().chooseCurriculum(
      Country(isoCode: plan.countryCode, name: plan.countryName, defaultTimeZoneId: plan.timeZoneId),
      Curriculum(id: plan.curriculumId, code: '', name: plan.curriculumName, hasStreams: false),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
